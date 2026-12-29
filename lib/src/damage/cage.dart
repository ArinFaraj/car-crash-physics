import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'mesh.dart';
import 'solver.dart';

class CarInfo {
  final String name;
  final double mass;
  final List<double> boxMin;
  final List<double> boxMax;
  final double groundZ;
  final double damageMapScale;
  final double damageOffsetScale;
  final List<GlassInfo> windows;
  final List<double>? engineBone;

  CarInfo(this.name, this.mass, this.boxMin, this.boxMax, this.groundZ, this.damageMapScale, this.damageOffsetScale,
      this.windows,
      [this.engineBone]);
}

class GlassInfo {
  final String name;
  final int cols;
  final int rows;
  final double paneMass;
  final List<NodeBlend> points;
  GlassInfo(this.name, this.cols, this.rows, this.paneMass, [this.points = const []]);

  bool get bound => points.isNotEmpty;
}

class NodeBlend {
  final Int32List nodes;
  final Float64List weights;
  NodeBlend(Map<int, double> mix)
      : nodes = Int32List.fromList(mix.keys.toList()),
        weights = Float64List.fromList(mix.values.toList());

  List<double> at(Float64List x) {
    var a = 0.0, b = 0.0, c = 0.0;
    for (var i = 0; i < nodes.length; i++) {
      final n = nodes[i] * 3, w = weights[i];
      a += w * x[n];
      b += w * x[n + 1];
      c += w * x[n + 2];
    }
    return [a, b, c];
  }

  void addTo(Float64List out, int i, Float64List x, double by) {
    for (var k = 0; k < nodes.length; k++) {
      final n = nodes[k] * 3, w = weights[k] * by;
      out[i] += w * x[n];
      out[i + 1] += w * x[n + 1];
      out[i + 2] += w * x[n + 2];
    }
  }
}

List<Map<String, String>> parseTsv(String text) {
  final lines = const LineSplitter().convert(text).where((l) => l.trim().isNotEmpty).toList();
  return _rows(lines.first.split('\t'), lines.skip(1));
}

List<Map<String, String>> _rows(List<String> head, Iterable<String> lines) => [
      for (final l in lines.map((l) => l.split('\t')))
        {for (var i = 0; i < head.length; i++) head[i]: i < l.length ? l[i] : ''}
    ];

class DamageData {
  static const files = [
    'lattice_body_cage.tsv',
    'hex_cells.tsv',
    'body_folds.tsv',
    'vehicle_geometry.tsv',
    'glass_windows.tsv',
    'window_lattice.tsv',
    'collision_mesh.tsv',
    'small_parts.tsv',
    'cage_cars.tsv',
    'engine_bones.tsv',
    'part_lattices.tsv',
    'hinged_masses.tsv',
  ];

  final Map<String, (List<String>, Map<String, List<String>>)> _tables;

  DamageData(Map<String, String> src) : _tables = {for (final f in files) f: _group(src[f] ?? '')};

  static (List<String>, Map<String, List<String>>) _group(String text) {
    final lines = const LineSplitter().convert(text);
    final by = <String, List<String>>{};
    for (final l in lines.skip(1)) {
      final cut = l.indexOf('\t');
      if (cut > 0) by.putIfAbsent(l.substring(0, cut), () => []).add(l);
    }
    return (lines.isEmpty ? const [] : lines.first.split('\t'), by);
  }

  List<Map<String, String>> rows(String file, String car) {
    final (head, by) = _tables[file]!;
    return _rows(head, by[car] ?? const []);
  }

  Iterable<(String, String, List<String>)> partRows(String car) sync* {
    for (final l in _tables['part_lattices.tsv']!.$2[car] ?? const <String>[]) {
      final f = l.split('\t');
      yield (f[1], f[2], f.sublist(3));
    }
  }

  bool hasCage(String car) => _tables['lattice_body_cage.tsv']!.$2.containsKey(car);

  Iterable<String> get cagedCars => _tables['lattice_body_cage.tsv']!.$2.keys;

  double? hingedMass(String car, String part, double carMass) {
    final own = double.tryParse(rows('hinged_masses.tsv', car).firstOrNull?[part] ?? '');
    final whole = double.tryParse(rows('cage_cars.tsv', car).firstOrNull?['lattice_mass_kg'] ?? '');
    return own == null || whole == null ? null : own * carMass / whole;
  }

  List<double>? engineBone(String car) {
    final row = rows('engine_bones.tsv', car).firstOrNull;
    return row == null
        ? null
        : [
            for (final k in ['x', 'y', 'z']) double.parse(row[k]!)
          ];
  }

  CarInfo car(String car, {double? mass}) {
    final geo = rows('vehicle_geometry.tsv', car).firstOrNull ?? const {};
    double g(String k, [double? otherwise]) =>
        double.tryParse(geo[k] ?? '') ?? otherwise ?? (throw ArgumentError('no $k for $car'));
    final hull = geo['chassis_box_min_x']?.isNotEmpty ?? false ? null : cage(car).bounds;
    final own = rows('cage_cars.tsv', car).firstOrNull;
    final panes = _panes(car);
    return CarInfo(
        car,
        mass ?? g('perf_mass_kg'),
        hull?.$1 ?? [g('chassis_box_min_x'), g('chassis_box_min_y'), g('chassis_box_min_z')],
        hull?.$2 ?? [g('chassis_box_max_x'), g('chassis_box_max_y'), g('chassis_box_max_z')],
        g('ground_z_m', hull?.$1[2]),
        double.parse(own?['damage_map_scale'] ?? '0.6'),
        double.parse(own?['damage_offset_scale'] ?? '1'),
        [
          for (final r in rows('glass_windows.tsv', car))
            GlassInfo(r['window']!, int.parse(r['cols']!), int.parse(r['rows']!), double.parse(r['pane_mass']!),
                panes[r['window']] ?? const [])
        ],
        engineBone(car));
  }

  // A window vertex sits in a cell of its part's cage and that cage's vertices sit in body cells:
  // position = trilinear blend of the 8 corners at u16 / 65535.
  Map<String, List<NodeBlend>> _panes(String car) {
    final corners = <int, List<int>>{
      for (final r in rows('lattice_body_cage.tsv', car))
        if (r['kind'] == 'c') int.parse(r['index']!): [for (var i = 0; i < 8; i++) int.parse(r['f$i']!)]
    };
    final parent = <int, List<int>>{};
    final points = <(String, List<int>)>[];
    for (final r in rows('window_lattice.tsv', car)) {
      List<int> f(int n) => [for (var i = 0; i < n; i++) int.parse(r['f$i']!)];
      switch (r['kind']) {
        case 'n':
          parent[int.parse(r['name']!)] = f(4);
        case 'c':
          corners[int.parse(r['name']!)] = f(8);
        default:
          points.add((r['name']!, f(4)));
      }
    }
    final known = <int, Map<int, double>>{};
    late final Map<int, double> Function(List<int>) blend;
    Map<int, double> node(int n) => known[n] ??= parent.containsKey(n) ? blend(parent[n]!) : {n: 1.0};
    blend = (at) {
      final out = <int, double>{};
      final cell = corners[at[0]]!;
      for (var k = 0; k < 8; k++) {
        var w = 1.0;
        for (var axis = 0; axis < 3; axis++) {
          final u = at[1 + axis] / 65535;
          w *= (k >> (2 - axis) & 1) == 1 ? u : 1 - u;
        }
        if (w == 0) continue;
        node(cell[k]).forEach((n, v) => out.update(n, (o) => o + v * w, ifAbsent: () => v * w));
      }
      return out;
    };
    final out = <String, List<NodeBlend>>{};
    for (final (name, at) in points) {
      out.putIfAbsent(name, () => []).add(NodeBlend(blend(at)));
    }
    return out;
  }

  Cage cage(String car) {
    final own = rows('cage_cars.tsv', car).firstOrNull;
    final out = Cage.fromRows(rows('lattice_body_cage.tsv', car), rows('hex_cells.tsv', car), car,
        folds: rows('body_folds.tsv', car))
      ..latticeMassKg = own == null ? null : double.parse(own['lattice_mass_kg']!);
    final shell = rows('collision_mesh.tsv', car);
    if (shell.isEmpty) return out;
    final bound = _panes(car);
    final mesh = CollisionMesh(out, shell, still: {
      for (final r in rows('glass_windows.tsv', car))
        if (!bound.containsKey(r['window'])) r['window']!
    });
    return out
      ..mesh = mesh
      ..skin = mesh.skin;
  }
}

class HexRecord {
  final double volume, young, nu, zeta, yieldMin, yieldMax, creep, density;
  const HexRecord(this.volume, this.young, this.nu, this.zeta, this.yieldMin, this.yieldMax, this.creep,
      [this.density = 1]);
}

// A point on the collision shape of [part]: a body cell and where in it, 0 to 255 along each side.
class SkinPoint {
  final String part;
  final List<int> at;
  const SkinPoint(this.part, this.at);

  // Weights of a byte each, 255 in all.
  (List<int>, List<int>) tie(List<List<int>> cells) {
    final nodes = <int>[], weights = <int>[], share = <double>[];
    for (final (k, n) in cells[at[0]].indexed) {
      var w = 255.0;
      for (var axis = 0; axis < 3; axis++) {
        final u = at[1 + axis] / 255;
        w *= (k >> (2 - axis) & 1) == 1 ? u : 1 - u;
      }
      if (w < 0.5) continue;
      nodes.add(n);
      weights.add(w.floor());
      share.add(w - w.floor());
    }
    for (var left = 255 - weights.fold(0, (a, b) => a + b); left > 0; left--) {
      final k = share.indexOf(share.reduce(math.max));
      weights[k]++;
      share[k] -= 1;
    }
    return (nodes, weights);
  }
}

class FoldRecord {
  final List<int> nodes;
  final double length, rest, compliance, yieldMin, yieldMax, creep;
  const FoldRecord(this.nodes, this.length, this.rest, this.compliance, this.yieldMin, this.yieldMax, this.creep);
}

class Cage {
  final String origin;
  final int na, nb, nc;
  final Float64List rest;
  final List<List<int>> nodeGrid;
  final List<List<int>> cells;
  final List<List<int>> cellGrid;
  final List<List<int>> rawCells;
  final List<HexRecord?> records;
  final List<FoldRecord> folds;
  late final Map<int, int> _byGrid;
  late final Float64List nodeMass;
  double? latticeMassKg;
  CollisionMesh? mesh;
  List<SkinPoint> skin = const [];

  Cage(this.origin, this.na, this.nb, this.nc, this.rest, this.nodeGrid, this.cells, this.cellGrid,
      {List<List<int>>? rawCells, List<HexRecord?>? records, this.folds = const []})
      : rawCells = rawCells ?? cells,
        records = records ?? List<HexRecord?>.filled(cells.length, null) {
    _byGrid = {for (var i = 0; i < nodeGrid.length; i++) _key(nodeGrid[i]): i};
  }

  bool get real => latticeMassKg != null;
  int get nodeCount => nodeGrid.length;
  int get cellCount => cells.length;

  static int _key(List<int> g) => (g[0] * 64 + g[1]) * 64 + g[2];

  int? nodeAt(int a, int b, int c) => _byGrid[_key([a, b, c])];

  factory Cage.box(List<double> lo, List<double> hi, int na, int nb, int nc) {
    final grid = <List<int>>[];
    final pos = <double>[];
    for (var a = 0; a <= na; a++) {
      for (var b = 0; b <= nb; b++) {
        for (var c = 0; c <= nc; c++) {
          grid.add([a, b, c]);
          pos.addAll([
            lo[0] + (hi[0] - lo[0]) * b / nb,
            lo[1] + (hi[1] - lo[1]) * a / na,
            lo[2] + (hi[2] - lo[2]) * c / nc,
          ]);
        }
      }
    }
    int idx(int a, int b, int c) => (a * (nb + 1) + b) * (nc + 1) + c;
    final cells = <List<int>>[];
    final cg = <List<int>>[];
    for (var a = 0; a < na; a++) {
      for (var b = 0; b < nb; b++) {
        for (var c = 0; c < nc; c++) {
          cells.add([for (var k = 0; k < 8; k++) idx(a + (k & 1), b + (k >> 1 & 1), c + (k >> 2 & 1))]);
          cg.add([a, b, c]);
        }
      }
    }
    return Cage('box ${na}x${nb}x$nc over the chassis box', na, nb, nc, Float64List.fromList(pos), grid, cells, cg);
  }

  factory Cage.fromRows(List<Map<String, String>> lattice, List<Map<String, String>> hexCells, String car,
      {List<Map<String, String>> folds = const []}) {
    if (lattice.isEmpty) throw ArgumentError('no body cage rows for $car');
    final verts = <int, List<double>>{};
    final rawCells = <List<int>>[];
    final rawNb = <List<int>>[];
    for (final r in lattice) {
      final f = [for (var i = 0; i < 14; i++) r['f$i'] ?? ''];
      if (r['kind'] == 'v') {
        verts[int.parse(r['index']!)] = [for (var i = 0; i < 3; i++) double.parse(f[i])];
      } else {
        rawCells.add([for (var i = 0; i < 8; i++) int.parse(f[i])]);
        rawNb.add([for (var i = 8; i < 14; i++) int.parse(f[i])]);
      }
    }
    final lc = List<List<int>?>.filled(rawCells.length, null);
    lc[0] = [0, 0, 0];
    final queue = [0];
    while (queue.isNotEmpty) {
      final c = queue.removeAt(0);
      for (var f = 0; f < 6; f++) {
        final n = rawNb[c][f];
        if (n < 0 || lc[n] != null) continue;
        final g = List<int>.from(lc[c]!);
        g[f ~/ 2] += f.isOdd ? 1 : -1;
        lc[n] = g;
        queue.add(n);
      }
    }
    final lmin = [for (var a = 0; a < 3; a++) lc.map((g) => g![a]).reduce(math.min)];
    final nodeL = <int, List<int>>{};
    for (var c = 0; c < rawCells.length; c++) {
      for (var k = 0; k < 8; k++) {
        nodeL[rawCells[c][k]] = [
          lc[c]![0] - lmin[0] + (k >> 2 & 1),
          lc[c]![1] - lmin[1] + (k >> 1 & 1),
          lc[c]![2] - lmin[2] + (k & 1),
        ];
      }
    }
    final ids = nodeL.keys.toList()..sort();
    final lmax = [for (var a = 0; a < 3; a++) ids.map((i) => nodeL[i]![a]).reduce(math.max)];
    final worldOf = List<int>.filled(3, 0);
    final signOf = List<int>.filled(3, 1);
    for (var l = 0; l < 3; l++) {
      var best = 0.0;
      for (var w = 0; w < 3; w++) {
        final ml = ids.map((i) => nodeL[i]![l]).reduce((a, b) => a + b) / ids.length;
        final mw = ids.map((i) => verts[i]![w]).reduce((a, b) => a + b) / ids.length;
        var cov = 0.0;
        for (final i in ids) {
          cov += (nodeL[i]![l] - ml) * (verts[i]![w] - mw);
        }
        if (cov.abs() > best.abs()) {
          best = cov;
          worldOf[l] = w;
        }
      }
      signOf[l] = best >= 0 ? 1 : -1;
    }
    const canonOfWorld = [1, 0, 2];
    final dims = List<int>.filled(3, 0);
    List<int> canon(List<int> g) {
      final out = List<int>.filled(3, 0);
      for (var l = 0; l < 3; l++) {
        final ax = canonOfWorld[worldOf[l]];
        out[ax] = signOf[l] > 0 ? g[l] : lmax[l] - g[l];
      }
      return out;
    }

    for (var l = 0; l < 3; l++) {
      dims[canonOfWorld[worldOf[l]]] = lmax[l];
    }
    final remap = {for (var i = 0; i < ids.length; i++) ids[i]: i};
    final grid = [for (final i in ids) canon(nodeL[i]!)];
    final pos = Float64List(ids.length * 3);
    for (var n = 0; n < ids.length; n++) {
      for (var a = 0; a < 3; a++) {
        pos[n * 3 + a] = verts[ids[n]]![a];
      }
    }
    final cells = <List<int>>[];
    final cg = <List<int>>[];
    for (final corners in rawCells) {
      final gs = [for (final v in corners) grid[remap[v]!]];
      final base = [for (var a = 0; a < 3; a++) gs.map((g) => g[a]).reduce(math.min)];
      final out = List<int>.filled(8, 0);
      for (var k = 0; k < 8; k++) {
        out[gs[k][0] - base[0] | gs[k][1] - base[1] << 1 | gs[k][2] - base[2] << 2] = remap[corners[k]]!;
      }
      cells.add(out);
      cg.add(base);
    }
    final raw = [
      for (var c = 0; c < rawCells.length; c++) [for (final v in rawCells[c]) remap[v]!]
    ];
    final recs = List<HexRecord?>.filled(rawCells.length, null);
    for (final r in hexCells) {
      double d(String k) => double.parse(r[k]!);
      recs[int.parse(r['cell']!)] = HexRecord(d('volume'), d('young'), d('nu'), d('zeta'), d('yield'), d('yield_max'),
          d('creep'), double.tryParse(r['density'] ?? '') ?? 1);
    }
    final bends = [
      for (final r in folds)
        () {
          double d(String k) => double.parse(r[k]!);
          return FoldRecord([for (var i = 0; i < 6; i++) remap[int.parse(r['n$i']!)]!], d('length'), d('rest'),
              d('compliance'), d('yield'), d('yield_max'), d('creep'));
        }()
    ];
    return Cage('lattice body cage of $car (${cells.length} cells)', dims[0], dims[1], dims[2], pos, grid, cells, cg,
        rawCells: raw, records: recs, folds: bends);
  }

  (List<double>, List<double>) get bounds {
    double pick(int axis, double Function(double, double) f) =>
        [for (var i = axis; i < rest.length; i += 3) rest[i]].reduce(f);
    return ([for (var a = 0; a < 3; a++) pick(a, math.min)], [for (var a = 0; a < 3; a++) pick(a, math.max)]);
  }

  // Where contacts meet the lattice: its own nodes, or the layers around a shell.
  List<List<Reach>?> get skins => const [null];

  List<List<int>> outerFaces() {
    final faces = <List<int>>[];
    final uses = <String, int>{};
    String key(List<int> f) => (List.of(f)..sort()).join(' ');
    for (final cell in cells) {
      for (var axis = 0; axis < 3; axis++) {
        for (var side = 0; side < 2; side++) {
          final f = [
            for (var k = 0; k < 8; k++)
              if ((k >> axis & 1) == side) cell[k]
          ];
          faces.add(f);
          uses.update(key(f), (n) => n + 1, ifAbsent: () => 1);
        }
      }
    }
    return [
      for (final f in faces)
        if (uses[key(f)] == 1) f
    ];
  }

  Map<int, double> blendAt(List<int> at) {
    final out = <int, double>{};
    for (var k = 0; k < 8; k++) {
      var w = 1.0;
      for (var axis = 0; axis < 3; axis++) {
        final u = at[1 + axis] / 65535;
        w *= (k >> (2 - axis) & 1) == 1 ? u : 1 - u;
      }
      if (w != 0) out.update(rawCells[at[0]][k], (v) => v + w, ifAbsent: () => w);
    }
    return out;
  }

  double cellVolume(int c, Float64List x) {
    var v = 0.0;
    for (final t in tetSplit(c)) {
      v += tetVolume(x, cells[c][t[0]], cells[c][t[1]], cells[c][t[2]], cells[c][t[3]]).abs();
    }
    return v;
  }

  List<List<int>> tetSplit(int c) {
    final g = cellGrid[c];
    final even = (g[0] + g[1] + g[2]).isEven;
    return even
        ? const [
            [0, 3, 5, 6],
            [1, 0, 3, 5],
            [2, 0, 3, 6],
            [4, 0, 5, 6],
            [7, 3, 5, 6],
          ]
        : const [
            [1, 2, 4, 7],
            [0, 1, 2, 4],
            [3, 1, 2, 7],
            [5, 1, 4, 7],
            [6, 2, 4, 7],
          ];
  }

  // Half of the mass is shared evenly: a contact would throw a corner that weighs next to nothing.
  static const _even = 0.5;

  /// Shares [total] kg among the nodes by the volume and density around them, with the middle of it all [at] a place.
  void lumpMass(double total, {List<double>? at}) {
    final m = Float64List(nodeCount);
    var sum = 0.0;
    for (var c = 0; c < cellCount; c++) {
      final v = cellVolume(c, rest) * (records[c]?.density ?? 1);
      for (final n in cells[c]) {
        m[n] += v / 8;
      }
      sum += v;
    }
    for (var n = 0; n < nodeCount; n++) {
      m[n] = (1 - _even) * m[n] * total / sum + _even * total / nodeCount;
    }
    if (at != null) _balance(m, total, at);
    nodeMass = m;
  }

  // Tilts the masses along each axis until their middle is [at].
  void _balance(Float64List m, double total, List<double> at) {
    for (var round = 0; round < 30; round++) {
      for (var a = 0; a < 3; a++) {
        var first = 0.0, second = 0.0;
        for (var n = 0; n < nodeCount; n++) {
          final d = rest[n * 3 + a] - at[a];
          first += m[n] * d;
          second += m[n] * d * d;
        }
        var sum = 0.0;
        for (var n = 0; n < nodeCount; n++) {
          m[n] *= math.max(0.3, 1 - first / second * (rest[n * 3 + a] - at[a]));
          sum += m[n];
        }
        for (var n = 0; n < nodeCount; n++) {
          m[n] *= total / sum;
        }
      }
    }
  }

  String cellName(int c) {
    final g = cellGrid[c];
    final along = g[0] == na - 1
        ? 'front'
        : g[0] == 0
            ? 'rear'
            : 'mid${g[0]}';
    final side = g[1] == 0
        ? 'left'
        : g[1] == nb - 1
            ? 'right'
            : 'centre';
    final h = g[2] == 0 ? 'low' : (g[2] == nc - 1 ? 'high' : 'mid');
    return '$along-$side-$h';
  }
}

double tetVolume(Float64List x, int a, int b, int c, int d) {
  final ax = x[a * 3], ay = x[a * 3 + 1], az = x[a * 3 + 2];
  final bx = x[b * 3] - ax, by = x[b * 3 + 1] - ay, bz = x[b * 3 + 2] - az;
  final cx = x[c * 3] - ax, cy = x[c * 3 + 1] - ay, cz = x[c * 3 + 2] - az;
  final dx = x[d * 3] - ax, dy = x[d * 3 + 1] - ay, dz = x[d * 3 + 2] - az;
  return (bx * (cy * dz - cz * dy) - by * (cx * dz - cz * dx) + bz * (cx * dy - cy * dx)) / 6;
}

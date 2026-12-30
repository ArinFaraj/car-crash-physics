import 'dart:math' as math;
import 'dart:typed_data';

import 'analysis.dart';
import 'mount.dart';
import 'panel.dart';

/// The sheet metal of a car model: points spread evenly over its outside, tied to their neighbours.
class SkinMesh {
  static const maxLinks = 8;

  // Each point carries a small flat facet. The higher this is, the sharper the creases where two of them meet.
  static const _facet = 4;

  final double spacing;
  final int count;
  final Float64List rest, normal;
  final Uint8List part;

  /// Pairs of neighbours, and pairs of points that face each other across a third one.
  final Uint32List edges, spans;

  /// Up to [maxLinks] neighbours of each point with the two weights that turn their offsets into its side vectors.
  final Int32List links;
  final Float64List _along, _across, _height, _side, _keep;
  final _Grid _grid;
  (Int32List, Float64List)? _cellTie;
  final Map<int, (Int32List, Float64List)> _sheetTies = {};

  SkinMesh._(this.spacing, this.count, this.rest, this.normal, this.part, this.edges, this.spans, this.links,
      this._along, this._across, this._height, this._side, this._keep, this._grid);

  /// Covers triangles with points about [spacing] apart. Points of different parts never touch.
  factory SkinMesh.cover(Float64List at, Float64List normals, List<int> triangles, List<int> partOf, double spacing) {
    final dice = math.Random(5), grid = _Grid(spacing * 0.8), x = <double>[], n = <double>[], part = <int>[];
    final order = [for (var t = 0; t < triangles.length; t += 3) t]..shuffle(dice);
    void offer(int a, int b, int c, double u, double v) {
      final w = 1 - u - v, p = partOf[a];
      final q = [for (var k = 0; k < 3; k++) at[a * 3 + k] * w + at[b * 3 + k] * u + at[c * 3 + k] * v];
      if (grid.any(q[0], q[1], q[2], (i) => part[i] == p && _gap2(x, i, q) < 0.64 * spacing * spacing)) return;
      final m = [for (var k = 0; k < 3; k++) normals[a * 3 + k] * w + normals[b * 3 + k] * u + normals[c * 3 + k] * v];
      final l = math.max(math.sqrt(m[0] * m[0] + m[1] * m[1] + m[2] * m[2]), 1e-9);
      grid.add(part.length, q[0], q[1], q[2]);
      x.addAll(q);
      n.addAll([for (final e in m) e / l]);
      part.add(p);
    }

    var owed = 0.0;
    for (var round = 0; round < 3; round++) {
      for (final t in order) {
        final a = triangles[t], b = triangles[t + 1], c = triangles[t + 2];
        owed += _area(at, a, b, c) / (spacing * spacing) * 4;
        for (; owed > 0; owed--) {
          var u = dice.nextDouble(), v = dice.nextDouble();
          if (u + v > 1) {
            u = 1 - u;
            v = 1 - v;
          }
          offer(a, b, c, u, v);
        }
      }
    }
    return SkinMesh._tie(spacing, Float64List.fromList(x), Float64List.fromList(n), Uint8List.fromList(part));
  }

  factory SkinMesh._tie(double spacing, Float64List x, Float64List n, Uint8List part) {
    final count = part.length, reach = 1.75 * spacing, grid = _Grid(reach);
    for (var i = 0; i < count; i++) {
      grid.add(i, x[i * 3], x[i * 3 + 1], x[i * 3 + 2]);
    }
    final links = Int32List(count * maxLinks)..fillRange(0, count * maxLinks, -1);
    final edges = <int>[], spans = <int>[], seen = <int>{};
    bool fresh(int a, int b) => seen.add(math.min(a, b) * count + math.max(a, b));
    final near = [
      for (var i = 0; i < count; i++)
        () {
          final at = [x[i * 3], x[i * 3 + 1], x[i * 3 + 2]], found = <(double, int)>[];
          grid.each(at[0], at[1], at[2], (j) {
            if (j == i || part[j] != part[i]) return;
            final d2 = _gap2(x, j, at);
            if (d2 < reach * reach) found.add((d2, j));
          });
          found.sort((a, b) => a.$1.compareTo(b.$1));
          return [for (final f in found.take(maxLinks)) f.$2];
        }()
    ];
    for (var i = 0; i < count; i++) {
      for (final (k, j) in near[i].indexed) {
        links[i * maxLinks + k] = j;
        if (fresh(i, j)) edges.addAll([i, j]);
      }
    }
    for (var i = 0; i < count; i++) {
      for (final j in near[i]) {
        var best = -1, flat = -0.85;
        for (final k in near[i]) {
          var dot = 0.0, a = 0.0, b = 0.0;
          for (var q = 0; q < 3; q++) {
            final u = x[j * 3 + q] - x[i * 3 + q], v = x[k * 3 + q] - x[i * 3 + q];
            dot += u * v;
            a += u * u;
            b += v * v;
          }
          final cos = dot / math.sqrt(a * b);
          if (cos < flat) {
            flat = cos;
            best = k;
          }
        }
        if (best >= 0 && fresh(j, best)) spans.addAll([j, best]);
      }
    }
    final along = Float64List(count * maxLinks), across = Float64List(count * maxLinks);
    final height = Float64List(count * maxLinks), side = Float64List(count * 6), keep = Float64List(count * 3);
    final hold = 0.2 * spacing * spacing;
    for (var i = 0; i < count; i++) {
      final nx = n[i * 3], ny = n[i * 3 + 1], nz = n[i * 3 + 2];
      final pick = nx.abs() < 0.6 ? [1.0, 0.0, 0.0] : [0.0, 1.0, 0.0], d = pick[0] * nx + pick[1] * ny;
      final u = [pick[0] - d * nx, pick[1] - d * ny, -d * nz], l = math.sqrt(u[0] * u[0] + u[1] * u[1] + u[2] * u[2]);
      for (var q = 0; q < 3; q++) {
        u[q] /= l;
      }
      final v = [ny * u[2] - nz * u[1], nz * u[0] - nx * u[2], nx * u[1] - ny * u[0]];
      side.setAll(i * 6, [...u, ...v]);
      var uu = hold, uv = 0.0, vv = hold;
      final offs = [
        for (final j in near[i])
          () {
            final e = [for (var q = 0; q < 3; q++) x[j * 3 + q] - x[i * 3 + q]];
            double on(List<double> a) => e[0] * a[0] + e[1] * a[1] + e[2] * a[2];
            return (on(u), on(v), on([nx, ny, nz]));
          }()
      ];
      for (final (a, b, _) in offs) {
        uu += a * a;
        uv += a * b;
        vv += b * b;
      }
      final det = uu * vv - uv * uv;
      keep.setAll(i * 3, [hold * vv / det, -hold * uv / det, hold * uu / det]);
      for (final (k, (a, b, h)) in offs.indexed) {
        along[i * maxLinks + k] = (vv * a - uv * b) / det;
        across[i * maxLinks + k] = (uu * b - uv * a) / det;
        height[i * maxLinks + k] = h;
      }
    }
    return SkinMesh._(spacing, count, x, n, part, Uint32List.fromList(edges), Uint32List.fromList(spans), links, along,
        across, height, side, keep, grid);
  }

  // Eight nodes per point, their weights and what is left when the point lies outside every cell.
  (Int32List, Float64List) _tieTo(List<List<int>> cells, Float64List cage) => _cellTie ??= () {
        final nodes = Int32List(count * 8), weights = Float64List(count * 11);
        final corners = [for (final c in cells) cellCorners(c, cage)];
        final boxes = [
          for (final c in corners)
            [
              for (var a = 0; a < 3; a++) ...[
                [for (final p in c) p[a]].reduce(math.min),
                [for (final p in c) p[a]].reduce(math.max)
              ]
            ]
        ];
        for (var i = 0; i < count; i++) {
          final p = rest.sublist(i * 3, i * 3 + 3);
          var cell = 0;
          CellSolve? best;
          for (final pad in [0.0, 0.3, 9.0]) {
            for (final (c, b) in boxes.indexed) {
              if ([0, 1, 2].any((a) => p[a] < b[a * 2] - pad || p[a] > b[a * 2 + 1] + pad)) continue;
              final s = inverseTrilinear(corners[c], p);
              if (best != null && s.residual >= best.residual) continue;
              best = s;
              cell = c;
              if (s.residual < 1e-6) break;
            }
            if (best != null) break;
          }
          final at = best!, held = trilinearPoint(corners[cell], at.u, at.v, at.w), u = [at.u, at.v, at.w];
          for (var k = 0; k < 8; k++) {
            var w = 1.0;
            for (var a = 0; a < 3; a++) {
              w *= (k >> (2 - a)) & 1 == 1 ? u[a] : 1 - u[a];
            }
            nodes[i * 8 + k] = cells[cell][k];
            weights[i * 11 + k] = w;
          }
          for (var a = 0; a < 3; a++) {
            weights[i * 11 + 8 + a] = p[a] - held[a];
          }
        }
        return (nodes, weights);
      }();

  /// For every vertex four points and their weights. The weights add up to less than one far from the sheet, down to
  /// zero at [far]; parts in [whole] have no such limit.
  Float32List bind(Float64List at, List<int> partOf, double far, Set<int> whole) {
    final out = Float32List(partOf.length * 8), best = List.filled(4, -1), gap = Float64List(5);
    for (var i = 0; i < partOf.length; i++) {
      final q = [at[i * 3], at[i * 3 + 1], at[i * 3 + 2]], p = partOf[i], all = whole.contains(p);
      var found = 0;
      void offer(int j) {
        if (part[j] != p) return;
        final d = _gap2(rest, j, q);
        if (found == 5 && d >= gap[4]) return;
        var k = found < 5 ? found++ : 4;
        for (; k > 0 && gap[k - 1] > d; k--) {
          gap[k] = gap[k - 1];
          if (k < 4) best[k] = best[k - 1];
        }
        gap[k] = d;
        if (k < 4) best[k] = j;
      }

      _grid.each(q[0], q[1], q[2], offer);
      if (found < 5 && all) {
        found = 0;
        for (var j = 0; j < count; j++) {
          offer(j);
        }
      }
      if (found == 0) continue;
      final reach = found == 5 ? math.sqrt(gap[4]) * 1.05 : 1e9, w = Float64List(4);
      var sum = 0.0;
      for (var k = 0; k < math.min(found, 4); k++) {
        w[k] = found == 5 ? math.pow(1 - math.sqrt(gap[k]) / reach, _facet).toDouble() : 1 / (gap[k] + 1e-6);
        sum += w[k];
      }
      final hold = all ? 1.0 : ((far - math.sqrt(gap[0])) / (far * 0.5)).clamp(0.0, 1.0);
      for (var k = 0; k < math.min(found, 4); k++) {
        out[i * 8 + k] = best[k].toDouble();
        out[i * 8 + 4 + k] = w[k] / sum * hold;
      }
    }
    return out;
  }

  static double _gap2(List<double> x, int i, List<double> q) {
    final a = x[i * 3] - q[0], b = x[i * 3 + 1] - q[1], c = x[i * 3 + 2] - q[2];
    return a * a + b * b + c * c;
  }

  static double _area(Float64List x, int a, int b, int c) {
    final ux = x[b * 3] - x[a * 3], uy = x[b * 3 + 1] - x[a * 3 + 1], uz = x[b * 3 + 2] - x[a * 3 + 2];
    final vx = x[c * 3] - x[a * 3], vy = x[c * 3 + 1] - x[a * 3 + 1], vz = x[c * 3 + 2] - x[a * 3 + 2];
    final p = uy * vz - uz * vy, q = uz * vx - ux * vz, r = ux * vy - uy * vx;
    return math.sqrt(p * p + q * q + r * r) / 2;
  }
}

class _Grid {
  final double size;
  final Map<int, List<int>> _at = {};
  _Grid(this.size);

  int _key(int a, int b, int c) => ((a + 1024) * 2048 + b + 1024) * 2048 + c + 1024;
  int _of(double v) => (v / size).floor();

  void add(int i, double x, double y, double z) => (_at[_key(_of(x), _of(y), _of(z))] ??= []).add(i);

  void each(double x, double y, double z, void Function(int) f) => any(x, y, z, (i) {
        f(i);
        return false;
      });

  bool any(double x, double y, double z, bool Function(int) f) {
    final a = _of(x), b = _of(y), c = _of(z);
    for (var i = a - 1; i <= a + 1; i++) {
      for (var j = b - 1; j <= b + 1; j++) {
        for (var k = c - 1; k <= c + 1; k++) {
          final list = _at[_key(i, j, k)];
          if (list == null) continue;
          for (final e in list) {
            if (f(e)) return true;
          }
        }
      }
    }
    return false;
  }
}

/// Something hard near the car, in the frame of the car: a box, a round post, the ground, or a [SkinShape].
class SkinBlock {
  /// Rows of the turn into the block's own axes, its middle, and half its size. A post stands along its third axis and
  /// has its radius in the first size, a tyre is a short one; the ground has no size and pushes along its third axis.
  final List<double> axes, middle, half;
  final bool round;
  const SkinBlock(this.axes, this.middle, this.half, {this.round = false});

  double get _reach =>
      half.isEmpty ? 1e9 : math.sqrt(half[0] * half[0] + (round ? 0 : half[1] * half[1]) + half[2] * half[2]);

  List<int> _near(Float64List x, Uint32List points, double margin) {
    final r = _reach + margin, h = half.isEmpty ? 0.0 : half[2] + margin, a = axes[6], b = axes[7], c = axes[8];
    final out = <int>[];
    for (var k = 0; k < points.length; k++) {
      final i = points[k] * 3, dx = x[i] - middle[0], dy = x[i + 1] - middle[1], dz = x[i + 2] - middle[2];
      final up = a * dx + b * dy + c * dz;
      if (half.isEmpty ? up < margin : up < h && up > -h && dx * dx + dy * dy + dz * dz < r * r) out.add(points[k]);
    }
    return out;
  }

  bool _press(Float64List x, int i) {
    final m = axes, dx = x[i] - middle[0], dy = x[i + 1] - middle[1], dz = x[i + 2] - middle[2];
    final c = m[6] * dx + m[7] * dy + m[8] * dz;
    if (half.isEmpty) {
      if (c >= 0) return false;
      x[i] -= c * m[6];
      x[i + 1] -= c * m[7];
      x[i + 2] -= c * m[8];
      return true;
    }
    final a = m[0] * dx + m[1] * dy + m[2] * dz, b = m[3] * dx + m[4] * dy + m[5] * dz;
    if (round) {
      final r = math.sqrt(a * a + b * b), out = half[2] - c.abs();
      if (r >= half[0] || r < 1e-6 || out <= 0) return false;
      if (out < half[0] - r) {
        _shift(x, i, 0, 0, c < 0 ? -out : out);
      } else {
        final k = half[0] / r - 1;
        _shift(x, i, a * k, b * k, 0);
      }
      return true;
    }
    final ga = half[0] - a.abs(), gb = half[1] - b.abs(), gc = half[2] - c.abs();
    if (ga <= 0 || gb <= 0 || gc <= 0) return false;
    if (ga < gb && ga < gc) {
      _shift(x, i, a < 0 ? -ga : ga, 0, 0);
    } else if (gb < gc) {
      _shift(x, i, 0, b < 0 ? -gb : gb, 0);
    } else {
      _shift(x, i, 0, 0, c < 0 ? -gc : gc);
    }
    return true;
  }

  void _shift(Float64List x, int i, double a, double b, double c) {
    final m = axes;
    x[i] += a * m[0] + b * m[3] + c * m[6];
    x[i + 1] += a * m[1] + b * m[4] + c * m[7];
    x[i + 2] += a * m[2] + b * m[5] + c * m[8];
  }
}

/// Something hard of any shape. [face] gives the way out at a point and how far off the surface is, below 0 inside.
class SkinShape extends SkinBlock {
  static const _deepest = 0.5;
  final (double, double, double, double) Function(double x, double y, double z) face;
  const SkinShape(this.face) : super(const [], const [], const []);

  @override
  List<int> _near(Float64List x, Uint32List points, double margin) => [
        for (final p in points)
          if (face(x[p * 3], x[p * 3 + 1], x[p * 3 + 2]).$4 < margin) p
      ];

  @override
  bool _press(Float64List x, int i) {
    final (a, b, c, gap) = face(x[i], x[i + 1], x[i + 2]);
    if (gap >= 0 || gap < -_deepest) return false;
    x[i] -= gap * a;
    x[i + 1] -= gap * b;
    x[i + 2] -= gap * c;
    return true;
  }
}

// Pairs of points and the length each wants to have. The first [live] of them take part.
class _Pairs {
  final Int32List a, b;
  final Float64List want, rest;
  int live = 0;
  late int count = a.length;

  _Pairs(Float64List x, Uint32List pairs)
      : a = Int32List(pairs.length ~/ 2),
        b = Int32List(pairs.length ~/ 2),
        want = Float64List(pairs.length ~/ 2),
        rest = Float64List(pairs.length ~/ 2) {
    for (var k = 0; k < a.length; k++) {
      a[k] = pairs[k * 2] * 3;
      b[k] = pairs[k * 2 + 1] * 3;
      want[k] = rest[k] = length(x, k);
    }
  }

  double length(Float64List x, int k) {
    final i = a[k], j = b[k], dx = x[i] - x[j], dy = x[i + 1] - x[j + 1], dz = x[i + 2] - x[j + 2];
    return math.sqrt(dx * dx + dy * dy + dz * dz);
  }

  void gather(Uint8List awake) {
    for (var k = live; k < count; k++) {
      if (awake[a[k] ~/ 3] + awake[b[k] ~/ 3] > 0) _swap(k, live++);
    }
  }

  void _swap(int k, int l) {
    final i = a[k], j = b[k], w = want[k], r = rest[k];
    a[k] = a[l];
    b[k] = b[l];
    want[k] = want[l];
    rest[k] = rest[l];
    a[l] = i;
    b[l] = j;
    want[l] = w;
    rest[l] = r;
  }

  void drop(int k) {
    _swap(k, --live);
    _swap(live, --count);
  }

  void pull(Float64List x, double long, double short) {
    for (var k = 0; k < live; k++) {
      final i = a[k], j = b[k];
      final dx = x[i] - x[j], dy = x[i + 1] - x[j + 1], dz = x[i + 2] - x[j + 2];
      final l = math.sqrt(dx * dx + dy * dy + dz * dz) + 1e-9, off = want[k] - l;
      final f = 0.5 * (off < 0 ? long : short) * off / l;
      x[i] += f * dx;
      x[i + 1] += f * dy;
      x[i + 2] += f * dz;
      x[j] -= f * dx;
      x[j + 1] -= f * dy;
      x[j + 2] -= f * dz;
    }
  }
}

/// The sheet metal of one car. The lattice says where the metal goes; the sheet keeps its own length on the way, so it
/// has to buckle, and it keeps the folds.
class Skin {
  static const _passes = 8, _budget = 16, _still = 2e-4;
  static const _step = 0.035;
  static const _awake = 0.015;
  static const _stretchYield = 0.02, _mostStretch = 1.35, _tears = 1.55;
  static const _crushYield = 0.05, _mostCrush = 0.6;
  static const _creaseYield = 0.03;

  final SkinMesh mesh;
  final Float64List x, _goal, _next, _from;
  final _Pairs _edges, _spans;

  /// How much each point was squeezed, stretched and folded, 0 to 1 or more. Stretch is 1 only where the metal tore.
  final Float32List squeeze, stretch, crease;
  final Uint8List _live;
  final Float64List _sides;
  final Float32List _held, _folded;
  final Float64List _normal;
  late final Float64List _seed = _noise();
  final Int32List _cellNodes;
  final Float64List _cellWeights;
  final List<_SheetTie> _sheets;
  Uint32List _points = Uint32List(0);
  int _settle = 0;
  int revision = 0;

  /// Which way is out at each point of [x].
  Float64List get facing => _normal;

  /// Links between neighbours that broke.
  int torn = 0;

  Skin(this.mesh, List<List<int>> cells, Float64List cage, List<(Panel, int)> panels)
      : x = Float64List.fromList(mesh.rest),
        _goal = Float64List.fromList(mesh.rest),
        _next = Float64List.fromList(mesh.rest),
        _from = Float64List.fromList(mesh.rest),
        _normal = Float64List.fromList(mesh.normal),
        _edges = _Pairs(mesh.rest, mesh.edges),
        _spans = _Pairs(mesh.rest, mesh.spans),
        squeeze = Float32List(mesh.count),
        stretch = Float32List(mesh.count),
        crease = Float32List(mesh.count),
        _live = Uint8List(mesh.count),
        _sides = Float64List.fromList(mesh._side),
        _held = Float32List(mesh.count),
        _folded = Float32List(mesh.count),
        _cellNodes = mesh._tieTo(cells, cage).$1,
        _cellWeights = mesh._tieTo(cells, cage).$2,
        _sheets = [for (final (p, id) in panels) _SheetTie(p, id, mesh)];

  // Real sheets are never perfectly flat. The waves are longer than the points are apart and lean outward.
  Float64List _noise() {
    final out = Float64List(mesh.count), r = mesh.rest;
    for (var i = 0; i < mesh.count; i++) {
      final a = r[i * 3], b = r[i * 3 + 1], c = r[i * 3 + 2];
      out[i] = 0.25 +
          math.sin(a * 17.3 + 2.1 * math.sin(b * 6.1)) * math.sin(b * 21.7 + c * 9.2 + 1.7 * math.sin(a * 5.3)) +
          0.6 * math.sin(c * 26.1 + a * 11.9 + b * 7.7);
    }
    return out;
  }

  void _aim(Float64List body) {
    final n = _cellNodes, w = _cellWeights;
    for (var i = 0; i < mesh.count; i++) {
      final from = i * 11;
      var a = w[from + 8], b = w[from + 9], c = w[from + 10];
      for (var k = 0; k < 8; k++) {
        final o = n[i * 8 + k] * 3, f = w[from + k];
        a += f * body[o];
        b += f * body[o + 1];
        c += f * body[o + 2];
      }
      _next[i * 3] = a;
      _next[i * 3 + 1] = b;
      _next[i * 3 + 2] = c;
    }
    for (final s in _sheets) {
      s.aim(_next);
    }
  }

  /// Follows the lattice nodes [body]. Returns whether anything moved.
  bool update(Float64List body, List<SkinBlock> blocks) {
    var swung = false;
    for (final s in _sheets) {
      if (s.carry(x, _goal, _normal, _sides)) swung = true;
    }
    _aim(body);
    var most = 0.0;
    for (var i = 0; i < _next.length; i++) {
      final d = (_next[i] - _goal[i]).abs();
      if (d > most) most = d;
    }
    if (most < _still) {
      if (_settle == 0) {
        if (swung) {
          _frames();
          revision++;
        }
        return swung;
      }
      _settle--;
    } else {
      _settle = 4;
    }
    _wake();
    final steps = (most / _step).ceil().clamp(1, 4), passes = math.min(_passes, _budget ~/ steps);
    _from.setAll(0, _goal);
    for (var s = 1; s <= steps; s++) {
      final t = s / steps;
      for (var i = 0; i < x.length; i++) {
        final g = _from[i] + (_next[i] - _from[i]) * t;
        x[i] += g - _goal[i];
        _goal[i] = g;
      }
      _solve(blocks, passes);
    }
    _yield();
    _frames();
    revision++;
    return true;
  }

  // A point joins once the lattice squeezes or stretches the metal around it.
  void _wake() {
    final e = _edges;
    var woke = false;
    for (var k = 0; k < e.count; k++) {
      final s = e.length(_next, k) / e.rest[k] - 1;
      if (s > -_awake && s < _awake) continue;
      final i = e.a[k] ~/ 3, j = e.b[k] ~/ 3;
      if (-s - _awake > squeeze[i]) squeeze[i] = -s - _awake;
      if (-s - _awake > squeeze[j]) squeeze[j] = -s - _awake;
      if (_live[i] + _live[j] == 2) continue;
      _live[i] = _live[j] = 1;
      woke = true;
    }
    if (!woke) return;
    final near = Uint8List(mesh.count);
    for (final pairs in [_edges, _spans]) {
      pairs.gather(_live);
      for (var k = 0; k < pairs.live; k++) {
        near[pairs.a[k] ~/ 3] = near[pairs.b[k] ~/ 3] = 1;
      }
    }
    _points = Uint32List.fromList([
      for (var i = 0; i < mesh.count; i++)
        if (near[i] == 1) i
    ]);
  }

  void _solve(List<SkinBlock> blocks, int passes) {
    final n = _normal;
    for (final i in _points) {
      final fresh = squeeze[i] - _folded[i];
      if (fresh <= 0) continue;
      _folded[i] = squeeze[i];
      final k = _seed[i] * 1.2 * math.min(fresh, 0.1) * mesh.spacing;
      x[i * 3] += k * n[i * 3];
      x[i * 3 + 1] += k * n[i * 3 + 1];
      x[i * 3 + 2] += k * n[i * 3 + 2];
    }
    final near = [for (final b in blocks) (b, b._near(x, _points, 0.06))];
    for (var pass = 0; pass < passes; pass++) {
      _spans.pull(x, 0.6, 0.6);
      _edges.pull(x, 0.9, 0.7);
      _leash();
      if (pass.isEven && pass < passes - 1) continue;
      for (final (b, points) in near) {
        for (final i in points) {
          if (b._press(x, i * 3) && pass == passes - 1) _dent(i);
        }
      }
    }
  }

  static double _room(double squeeze, bool outward) =>
      0.001 + (outward ? 0.17 : 0.09) * math.sqrt(math.min(squeeze, _mostRoom));
  static const _mostRoom = 0.6, _deepest = 0.3;

  // Metal that something hard holds away from its frame stays there.
  void _dent(int p) {
    final i = p * 3, dx = x[i] - _goal[i], dy = x[i + 1] - _goal[i + 1], dz = x[i + 2] - _goal[i + 2];
    final d = math.min(math.sqrt(dx * dx + dy * dy + dz * dz), _deepest);
    if (d > _held[p]) _held[p] = d;
  }

  // The frame under the metal lets it off by so much. What lies behind it leaves less room inward.
  void _leash() {
    final n = _normal;
    for (var q = 0; q < _points.length; q++) {
      final p = _points[q], i = p * 3;
      final dx = x[i] - _goal[i], dy = x[i + 1] - _goal[i + 1], dz = x[i + 2] - _goal[i + 2];
      final out = dx * n[i] + dy * n[i + 1] + dz * n[i + 2];
      final room = math.max(_held[p], _room(squeeze[p], out > 0));
      final d = math.sqrt(dx * dx + dy * dy + dz * dz);
      if (d <= room) continue;
      final f = 0.6 * (room / d - 1);
      x[i] += f * dx;
      x[i + 1] += f * dy;
      x[i + 2] += f * dz;
    }
  }

  void _yield() {
    final e = _edges, s = _spans;
    for (var k = e.live - 1; k >= 0; k--) {
      final l = e.length(x, k), r = e.rest[k], w = e.want[k];
      if (l > r * _tears) {
        stretch[e.a[k] ~/ 3] = stretch[e.b[k] ~/ 3] = 1;
        e.drop(k);
        torn++;
        continue;
      }
      if (l > w * (1 + _stretchYield)) e.want[k] = math.min(l / (1 + _stretchYield), r * _mostStretch);
      if (l < w * (1 - _crushYield)) e.want[k] = math.max(l / (1 - _crushYield), r * _mostCrush);
      final grown = math.min(l / r, _mostStretch) - 1, i = e.a[k] ~/ 3, j = e.b[k] ~/ 3;
      if (grown > stretch[i]) stretch[i] = grown;
      if (grown > stretch[j]) stretch[j] = grown;
    }
    for (var k = s.live - 1; k >= 0; k--) {
      final l = s.length(x, k), w = s.want[k];
      if (l > s.rest[k] * _tears) {
        s.drop(k);
        continue;
      }
      if (l < w * (1 - _creaseYield)) s.want[k] = l / (1 - _creaseYield);
      if (l > w * (1 + _creaseYield)) s.want[k] = l / (1 + _creaseYield);
      final bent = 1 - l / s.rest[k], i = s.a[k] ~/ 3, j = s.b[k] ~/ 3;
      if (bent > crease[i]) crease[i] += 0.5 * (bent - crease[i]);
      if (bent > crease[j]) crease[j] += 0.5 * (bent - crease[j]);
    }
  }

  late final Float32List _table = Float32List(mesh.count * 16);
  bool _tabled = false;

  /// Sixteen numbers per point: three rows that take a rest position to where it is now, then squeeze, stretch and
  /// crease.
  Float32List get table {
    if (!_tabled) {
      for (var i = 0; i < mesh.count; i++) {
        _frame(i);
      }
    }
    _tabled = true;
    return _table;
  }

  // Whole metal keeps its last turn and only moves along.
  void _frames() {
    final t = table, r = mesh.rest;
    final turning = Uint8List(mesh.count);
    for (final i in _points) {
      turning[i] = 1;
    }
    for (final s in _sheets) {
      if (!s.hangs) continue;
      for (final i in s.points) {
        turning[i] = 1;
      }
    }
    for (var i = 0; i < mesh.count; i++) {
      if (turning[i] == 1) {
        _frame(i);
        continue;
      }
      final o = i * 3, at = i * 16;
      for (var q = 0; q < 3; q++) {
        final k = at + q * 4;
        t[k + 3] = x[o + q] - t[k] * r[o] - t[k + 1] * r[o + 1] - t[k + 2] * r[o + 2];
      }
    }
  }

  static final Float64List _m = Float64List(9);

  void _frame(int i) {
    const most = SkinMesh.maxLinks;
    final links = mesh.links, side = mesh._side, r = mesh.rest, rn = mesh.normal, t = _table, m = _m;
    final o = i * 3, px = x[o], py = x[o + 1], pz = x[o + 2];
    final nx = _normal[o], ny = _normal[o + 1], nz = _normal[o + 2];
    // At a thin tip the neighbours say nothing about one direction. The last known one stands in for it.
    final g = i * 6, old = _sides, k0 = mesh._keep[o], k1 = mesh._keep[o + 1], k2 = mesh._keep[o + 2];
    var ax = k0 * old[g] + k1 * old[g + 3],
        ay = k0 * old[g + 1] + k1 * old[g + 4],
        az = k0 * old[g + 2] + k1 * old[g + 5];
    var bx = k1 * old[g] + k2 * old[g + 3],
        by = k1 * old[g + 1] + k2 * old[g + 4],
        bz = k1 * old[g + 2] + k2 * old[g + 5];
    for (var k = i * most; k < i * most + most; k++) {
      final j = links[k] * 3;
      if (j < 0) break;
      final h = mesh._height[k];
      final dx = x[j] - px - h * nx, dy = x[j + 1] - py - h * ny, dz = x[j + 2] - pz - h * nz;
      final u = mesh._along[k], v = mesh._across[k];
      ax += u * dx;
      ay += u * dy;
      az += u * dz;
      bx += v * dx;
      by += v * dy;
      bz += v * dz;
    }
    old[g] = ax;
    old[g + 1] = ay;
    old[g + 2] = az;
    old[g + 3] = bx;
    old[g + 4] = by;
    old[g + 5] = bz;
    var cx = ay * bz - az * by, cy = az * bx - ax * bz, cz = ax * by - ay * bx;
    final l = math.sqrt(cx * cx + cy * cy + cz * cz);
    if (l < 1e-4) {
      cx = nx;
      cy = ny;
      cz = nz;
    } else {
      cx /= l;
      cy /= l;
      cz /= l;
    }
    _normal[o] = cx;
    _normal[o + 1] = cy;
    _normal[o + 2] = cz;
    final s = i * 6;
    for (var q = 0; q < 3; q++) {
      final u = side[s + q], v = side[s + 3 + q], w = rn[o + q];
      m[q] = ax * u + bx * v + cx * w;
      m[3 + q] = ay * u + by * v + cy * w;
      m[6 + q] = az * u + bz * v + cz * w;
    }
    final at = i * 16;
    for (var q = 0; q < 3; q++) {
      t[at + q * 4] = m[q * 3];
      t[at + q * 4 + 1] = m[q * 3 + 1];
      t[at + q * 4 + 2] = m[q * 3 + 2];
      t[at + q * 4 + 3] = x[o + q] - m[q * 3] * r[o] - m[q * 3 + 1] * r[o + 1] - m[q * 3 + 2] * r[o + 2];
    }
    t[at + 12] = squeeze[i];
    t[at + 13] = stretch[i];
    t[at + 14] = crease[i];
  }
}

// Ties the points of a bonnet, wing or bumper to its own lattice, from the moment that one leaves the body.
class _SheetTie {
  final Panel panel;
  final List<int> points;
  final Int32List _nodes;
  final Float64List _weights, _off, _up;
  final List<List<int>> _quads;
  final Float64List _was;
  bool _hangs = false;
  RigidFit? _turned;
  late final Float64List _loosed = Float64List(_was.length);

  factory _SheetTie(Panel panel, int part, SkinMesh mesh) {
    final points = [
      for (var i = 0; i < mesh.count; i++)
        if (mesh.part[i] == part) i
    ];
    final quads = [for (final c in panel.soft.constraints.whereType<QuadSheet>()) c.nodes.toList()];
    final rest = panel.soft.cage.rest, up = Float64List(rest.length);
    _normals(rest, quads, up);
    final (nodes, weights) = mesh._sheetTies[part] ??= () {
      final nodes = Int32List(points.length * 4), weights = Float64List(points.length * 5);
      for (final (k, i) in points.indexed) {
        final (quad, u, v, h) = _place(mesh.rest.sublist(i * 3, i * 3 + 3), quads, rest, up);
        nodes.setAll(k * 4, quad);
        weights.setAll(k * 5, [(1 - u) * (1 - v), (1 - u) * v, u * (1 - v), u * v, h]);
      }
      return (nodes, weights);
    }();
    return _SheetTie._(
        panel, points, nodes, weights, Float64List(points.length * 3), up, quads, Float64List.fromList(panel.soft.x));
  }

  _SheetTie._(this.panel, this.points, this._nodes, this._weights, this._off, this._up, this._quads, this._was);

  static void _normals(Float64List x, List<List<int>> quads, Float64List out) {
    out.fillRange(0, out.length, 0);
    for (final q in quads) {
      final a = q[0] * 3, b = q[1] * 3, c = q[2] * 3, d = q[3] * 3;
      final ux = x[d] - x[a], uy = x[d + 1] - x[a + 1], uz = x[d + 2] - x[a + 2];
      final vx = x[b] - x[c], vy = x[b + 1] - x[c + 1], vz = x[b + 2] - x[c + 2];
      for (final i in q) {
        out[i * 3] += uy * vz - uz * vy;
        out[i * 3 + 1] += uz * vx - ux * vz;
        out[i * 3 + 2] += ux * vy - uy * vx;
      }
    }
    for (var i = 0; i < out.length; i += 3) {
      final l = math.max(math.sqrt(out[i] * out[i] + out[i + 1] * out[i + 1] + out[i + 2] * out[i + 2]), 1e-9);
      out[i] /= l;
      out[i + 1] /= l;
      out[i + 2] /= l;
    }
  }

  // Newton steps to the place on a quad and the height over it. The quad that has to stretch least to get there wins.
  static (List<int>, double, double, double) _place(
      List<double> p, List<List<int>> quads, Float64List x, Float64List up) {
    (List<int>, double, double, double)? best;
    var least = double.infinity;
    for (final q in quads) {
      var u = 0.5, v = 0.5, h = 0.0;
      List<double> at(double u, double v, double h) => [
            for (var k = 0; k < 3; k++)
              (1 - u) *
                      ((1 - v) * (x[q[0] * 3 + k] + h * up[q[0] * 3 + k]) +
                          v * (x[q[1] * 3 + k] + h * up[q[1] * 3 + k])) +
                  u *
                      ((1 - v) * (x[q[2] * 3 + k] + h * up[q[2] * 3 + k]) +
                          v * (x[q[3] * 3 + k] + h * up[q[3] * 3 + k]))
          ];
      for (var n = 0; n < 8; n++) {
        const e = 1e-4;
        final o = at(u, v, h), a = at(u + e, v, h), b = at(u, v + e, h), c = at(u, v, h + e);
        final f = [for (var k = 0; k < 3; k++) p[k] - o[k]];
        final m = [
          for (final w in [a, b, c]) [for (var k = 0; k < 3; k++) (w[k] - o[k]) / e]
        ];
        List<double> cross(List<double> a, List<double> b) =>
            [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
        double dot(List<double> a, List<double> b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
        final bc = cross(m[1], m[2]), det = dot(m[0], bc);
        if (det.abs() < 1e-9) break;
        u = (u + dot(f, bc) / det).clamp(-3.0, 4.0);
        v = (v + dot(f, cross(m[2], m[0])) / det).clamp(-3.0, 4.0);
        h = (h + dot(f, cross(m[0], m[1])) / det).clamp(-0.6, 0.6);
      }
      final o = at(u, v, h);
      var miss = 0.0;
      for (var k = 0; k < 3; k++) {
        miss += (p[k] - o[k]) * (p[k] - o[k]);
      }
      final cost = math.sqrt(miss) * 20 +
          math.max(0.0, math.max(-u, u - 1)) +
          math.max(0.0, math.max(-v, v - 1)) +
          0.5 * h.abs();
      if (cost < least) {
        least = cost;
        best = (q, u, v, h);
      }
    }
    return best!;
  }

  bool get hangs => _hangs;

  late final List<double> _even = List.filled(_was.length ~/ 3, 1);

  /// Takes the metal along with the part as one stiff piece. What is left after that is real bending.
  bool carry(Float64List x, Float64List goal, Float64List normal, Float64List sides) {
    if (!_hangs) return false;
    var moved = 0.0;
    for (var i = 0; i < _was.length; i++) {
      moved = math.max(moved, (panel.soft.x[i] - _was[i]).abs());
    }
    if (moved < 1e-5) return false;
    final fit = fitToRest(_was, panel.soft.x, _even), r = fit.rot;
    _was.setAll(0, panel.soft.x);
    _turned = fitToRest(_loosed, panel.soft.x, _even);
    void turn(Float64List v, int o) {
      final a = v[o], b = v[o + 1], c = v[o + 2];
      for (var q = 0; q < 3; q++) {
        v[o + q] = r[q][0] * a + r[q][1] * b + r[q][2] * c;
      }
    }

    for (final i in points) {
      fit.move(x, i * 3);
      fit.move(goal, i * 3);
      turn(normal, i * 3);
      turn(sides, i * 6);
      turn(sides, i * 6 + 3);
    }
    return true;
  }

  void aim(Float64List out) {
    if (panel.state == PanelState.fixed) return;
    final first = !_hangs, x = panel.soft.x, r = _turned?.rot;
    _hangs = true;
    if (first) {
      _was.setAll(0, x);
      _loosed.setAll(0, x);
    }
    _normals(x, _quads, _up);
    for (var k = 0; k < points.length; k++) {
      var a = 0.0, b = 0.0, c = 0.0;
      final h = _weights[k * 5 + 4], o = points[k] * 3, p = k * 3;
      for (var q = 0; q < 4; q++) {
        final n = _nodes[k * 4 + q] * 3, w = _weights[k * 5 + q];
        a += w * (x[n] + h * _up[n]);
        b += w * (x[n + 1] + h * _up[n + 1]);
        c += w * (x[n + 2] + h * _up[n + 2]);
      }
      if (first) {
        _off[p] = out[o] - a;
        _off[p + 1] = out[o + 1] - b;
        _off[p + 2] = out[o + 2] - c;
      }
      final u = _off[p], v = _off[p + 1], w = _off[p + 2];
      out[o] = a + (r == null ? u : r[0][0] * u + r[0][1] * v + r[0][2] * w);
      out[o + 1] = b + (r == null ? v : r[1][0] * u + r[1][1] * v + r[1][2] * w);
      out[o + 2] = c + (r == null ? w : r[2][0] * u + r[2][1] * v + r[2][2] * w);
    }
  }
}

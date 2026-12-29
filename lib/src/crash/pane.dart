import 'dart:math' as math;
import 'dart:typed_data';

import '../drive/vec.dart';

typedef Spot = (double, double);

/// One piece a pane breaks into. Corners are places on the flat drawing of the pane.
class Shard {
  final List<Spot> corners;

  /// For the edge from each corner to the next one: how well the crack shows, 0 to 1, or [frame].
  final List<double> edges;
  static const frame = -1.0;
  final Spot middle;
  final double area;

  /// The shards it lies against.
  final Set<int> beside = {};
  int clump = -1;
  Shard(this.corners, this.edges, this.middle, this.area);

  bool get onRim => edges.contains(frame);
}

/// The glass of one window: a curved sheet drawn flat, with the height over the drawing.
class Pane {
  static const _cell = 0.02, _weld = 5e-4;
  final String window;
  final V3 origin, along, up, out;
  final List<List<Spot>> outlines;
  final double _x0, _y0;
  final int _wide, _tall;
  final Float64List _height;

  Pane._(this.window, this.origin, this.along, this.up, this.out, this.outlines, this._x0, this._y0, this._wide,
      this._tall, this._height);

  double get left => _x0 + _cell;
  double get right => _x0 + (_wide - 2) * _cell;
  double get low => _y0 + _cell;
  double get high => _y0 + (_tall - 2) * _cell;

  /// A windscreen is two sheets with a film between them, the other windows are hardened and crumble.
  bool get laminated => window == 'windscreen';

  factory Pane(String window, Float64List at, List<int> triangles) {
    V3 p(int i) => V3(at[i * 3], at[i * 3 + 1], at[i * 3 + 2]);
    var sum = V3.zero, face = V3.zero, all = 0.0;
    for (var t = 0; t < triangles.length; t += 3) {
      final a = p(triangles[t]), b = p(triangles[t + 1]), c = p(triangles[t + 2]), n = (b - a).cross(c - a);
      face = face + (n.dot(face) < 0 ? -n : n);
      sum = sum + (a + b + c) * (n.len / 3);
      all += n.len;
    }
    final origin = sum * (1 / all);
    var out = face.norm;
    if (out.dot(V3(origin.x, origin.y, 0.5)) < 0) out = -out;
    final along = (out.y.abs() > 0.4 ? V3.ux : V3.uy).cross(out).cross(out).norm, up = out.cross(along);
    final flat = Float64List(at.length);
    for (var i = 0; i < at.length ~/ 3; i++) {
      final d = p(i) - origin;
      flat[i * 3] = d.dot(along);
      flat[i * 3 + 1] = d.dot(up);
      flat[i * 3 + 2] = d.dot(out);
    }
    var x0 = double.infinity, y0 = x0, x1 = -x0, y1 = -x0;
    for (final i in triangles) {
      x0 = math.min(x0, flat[i * 3]);
      x1 = math.max(x1, flat[i * 3]);
      y0 = math.min(y0, flat[i * 3 + 1]);
      y1 = math.max(y1, flat[i * 3 + 1]);
    }
    x0 -= _cell;
    y0 -= _cell;
    final wide = ((x1 - x0) / _cell).ceil() + 2, tall = ((y1 - y0) / _cell).ceil() + 2;
    return Pane._(window, origin, along, up, out, _outlines(at, flat, triangles), x0, y0, wide, tall,
        _raster(flat, triangles, x0, y0, wide, tall));
  }

  static Float64List _raster(Float64List p, List<int> t, double x0, double y0, int wide, int tall) {
    final h = Float64List(wide * tall)..fillRange(0, wide * tall, double.nan);
    for (var k = 0; k < t.length; k += 3) {
      final a = t[k] * 3, b = t[k + 1] * 3, c = t[k + 2] * 3;
      final ux = p[b] - p[a], uy = p[b + 1] - p[a + 1], vx = p[c] - p[a], vy = p[c + 1] - p[a + 1];
      final area = ux * vy - uy * vx;
      if (area.abs() < 1e-10) continue;
      final xs = [p[a], p[b], p[c]], ys = [p[a + 1], p[b + 1], p[c + 1]];
      final i0 = ((xs.reduce(math.min) - x0) / _cell).ceil(), i1 = ((xs.reduce(math.max) - x0) / _cell).floor();
      final j0 = ((ys.reduce(math.min) - y0) / _cell).ceil(), j1 = ((ys.reduce(math.max) - y0) / _cell).floor();
      for (var j = j0; j <= j1; j++) {
        for (var i = i0; i <= i1; i++) {
          final x = x0 + i * _cell - p[a], y = y0 + j * _cell - p[a + 1];
          final v = (x * vy - y * vx) / area, w = (ux * y - uy * x) / area;
          if (v < -1e-6 || w < -1e-6 || v + w > 1 + 1e-6) continue;
          h[j * wide + i] = p[a + 2] * (1 - v - w) + p[b + 2] * v + p[c + 2] * w;
        }
      }
    }
    // Past the edge the sheet goes on as it was.
    for (var left = true; left;) {
      left = false;
      final was = Float64List.fromList(h);
      for (var j = 0; j < tall; j++) {
        for (var i = 0; i < wide; i++) {
          if (!was[j * wide + i].isNaN) continue;
          var s = 0.0, n = 0;
          for (final (a, b) in const [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, 1), (1, -1), (-1, -1)]) {
            double at(int k) {
              final x = i + a * k, y = j + b * k;
              return x < 0 || y < 0 || x >= wide || y >= tall ? double.nan : was[y * wide + x];
            }

            final near = at(1), far = at(2);
            if (near.isNaN) continue;
            s += far.isNaN ? near : 2 * near - far;
            n++;
          }
          if (n > 0) {
            h[j * wide + i] = s / n;
          } else {
            left = true;
          }
        }
      }
      if (h.every((v) => v.isNaN)) return Float64List(wide * tall);
    }
    return h;
  }

  // The rims of the drawing, largest first. One inside another is a hole or a seam and does not count.
  static List<List<Spot>> _outlines(Float64List at, Float64List flat, List<int> t) {
    final ids = <(int, int, int), int>{}, spot = <Spot>[];
    int weld(int i) =>
        ids.putIfAbsent(((at[i * 3] / _weld).round(), (at[i * 3 + 1] / _weld).round(), (at[i * 3 + 2] / _weld).round()),
            () {
          spot.add((flat[i * 3], flat[i * 3 + 1]));
          return spot.length - 1;
        });
    final edges = <(int, int)>{};
    for (var k = 0; k < t.length; k += 3) {
      final c = [weld(t[k]), weld(t[k + 1]), weld(t[k + 2])];
      if (c[0] == c[1] || c[1] == c[2] || c[2] == c[0]) continue;
      for (var q = 0; q < 3; q++) {
        final e = (c[q], c[(q + 1) % 3]);
        if (!edges.remove((e.$2, e.$1))) edges.add(e);
      }
    }
    final next = <int, List<int>>{};
    for (final (a, b) in edges) {
      (next[a] ??= []).add(b);
    }
    final loops = <List<Spot>>[];
    while (next.isNotEmpty) {
      final first = next.keys.first, loop = <int>[];
      for (int? i = first; i != null;) {
        loop.add(i);
        final to = next[i];
        if (to == null) break;
        i = to.removeLast();
        if (to.isEmpty) next.remove(loop.last);
        if (i == first) break;
      }
      if (loop.length > 2) loops.add(_simple([for (final i in loop) spot[i]]));
    }
    loops.sort((a, b) => _area(b).abs().compareTo(_area(a).abs()));
    final kept = <List<Spot>>[];
    for (final l in loops) {
      if (l.length < 3 || _area(l).abs() < 4e-3) continue;
      if (kept.any((k) => l.where((p) => _inside(k, p)).length * 2 > l.length)) continue;
      kept.add(_area(l) < 0 ? l.reversed.toList() : l);
    }
    return kept;
  }

  static List<Spot> _simple(List<Spot> p) {
    final out = [...p];
    for (var i = 0; i < out.length && out.length > 8;) {
      final (ax, ay) = out[(i - 1 + out.length) % out.length];
      final (bx, by) = out[i];
      final (cx, cy) = out[(i + 1) % out.length];
      final l = math.sqrt((cx - ax) * (cx - ax) + (cy - ay) * (cy - ay));
      final off = ((cx - ax) * (by - ay) - (cy - ay) * (bx - ax)).abs() / math.max(l, 1e-9);
      off < 0.0008 ? out.removeAt(i) : i++;
    }
    return out;
  }

  static double _area(List<Spot> p) {
    var s = 0.0;
    for (var i = 0; i < p.length; i++) {
      final (ax, ay) = p[i];
      final (bx, by) = p[(i + 1) % p.length];
      s += ax * by - ay * bx;
    }
    return s / 2;
  }

  static bool _inside(List<Spot> p, Spot q) {
    var odd = false;
    for (var i = 0, j = p.length - 1; i < p.length; j = i++) {
      final (ax, ay) = p[i];
      final (bx, by) = p[j];
      if (ay > q.$2 != by > q.$2 && q.$1 < (bx - ax) * (q.$2 - ay) / (by - ay) + ax) odd = !odd;
    }
    return odd;
  }

  V3 at(Spot s) {
    final x = ((s.$1 - _x0) / _cell).clamp(0.0, _wide - 1.001), y = ((s.$2 - _y0) / _cell).clamp(0.0, _tall - 1.001);
    final i = x.floor(), j = y.floor(), u = x - i, v = y - j, k = j * _wide + i;
    final h = (_height[k] * (1 - u) + _height[k + 1] * u) * (1 - v) +
        (_height[k + _wide] * (1 - u) + _height[k + _wide + 1] * u) * v;
    return origin + along * s.$1 + up * s.$2 + out * h;
  }

  V3 normalAt(Spot s) {
    const e = 0.03;
    final (x, y) = s;
    return (at((x + e, y)) - at((x - e, y))).cross(at((x, y + e)) - at((x, y - e))).norm;
  }

  Spot flat(V3 p) => ((p - origin).dot(along), (p - origin).dot(up));

  /// The place in the glass nearest to [s].
  Spot within(Spot s) {
    if (outlines.any((o) => _inside(o, s))) return s;
    var best = double.infinity, at = s;
    for (final o in outlines) {
      for (var i = 0; i < o.length; i++) {
        final (ax, ay) = o[i];
        final (bx, by) = o[(i + 1) % o.length];
        final dx = bx - ax;
        final dy = by - ay;
        final t = (((s.$1 - ax) * dx + (s.$2 - ay) * dy) / math.max(dx * dx + dy * dy, 1e-12)).clamp(0.0, 1.0);
        final q = (ax + t * dx, ay + t * dy), d = _gap(q, s);
        if (d < best) (best, at) = (d, q);
      }
    }
    return at;
  }

  static double _gap(Spot a, Spot b) => math.sqrt((a.$1 - b.$1) * (a.$1 - b.$1) + (a.$2 - b.$2) * (a.$2 - b.$2));

  /// Breaks the pane from [hit]. A windscreen gets rays and rings around the blow, hardened glass breaks evenly.
  List<Shard> shatter(Spot hit, math.Random luck) {
    final shards = _trim(laminated ? _web(hit, luck) : _grains(luck));
    _group(shards, luck);
    return shards;
  }

  // Rays run on from the blow to the frame and split on the way. The rings are broken into arcs, one per gap between two
  // rays, and most of them fade out further away.
  static List<_Cell> _web(Spot hit, math.Random luck) {
    double wild(double v) => (luck.nextDouble() - 0.5) * v;
    const rays = 21, reach = 2.4;
    final cells = <_Cell>[];
    final open = [
      for (var i = 0; i < rays; i++) _Ray((i + wild(0.75)) * 2 * math.pi / rays, 0.55 + 0.45 * luck.nextDouble())
    ];
    // Each gap goes outward ring by ring. Where it gets too wide a new ray starts in it.
    void fill(_Ray a, _Ray b, double fromA, double fromB, double fromShows, List<int> inner) {
      var ra = fromA, rb = fromB, shows = fromShows, last = inner;
      final wide = b.angle - a.angle;
      while (math.min(ra, rb) < reach) {
        final r = (ra + rb) / 2, step = math.max(0.007, r * wide * (0.8 + 1.2 * luck.nextDouble()));
        final tilt = wild(0.3) * step, na = r + step + tilt, nb = r + step - tilt, i = cells.length;
        final fade = math.exp(-(r + step) / 0.28),
            arc = luck.nextDouble() < 0.25 + 0.6 * fade ? 0.2 + 0.7 * fade : 0.03;
        final outer = [_polar(hit, a.angle, na), _polar(hit, b.angle, nb)];
        final cell = r > 0
            ? _Cell([_polar(hit, a.angle, ra), ...outer, _polar(hit, b.angle, rb)], [a.shows, arc, b.shows, shows])
            : _Cell([hit, ...outer], [a.shows, arc, b.shows]);
        cell.beside.addAll(last);
        a.right.add((ra, na, i));
        b.left.add((rb, nb, i));
        cells.add(cell);
        last = [i];
        shows = arc;
        ra = na;
        rb = nb;
        if (r * wide > 0.045 + 0.04 * luck.nextDouble() && wide > 0.05) {
          final u = wide * (0.5 + wild(0.3));
          final mid = _Ray(a.angle + u, (0.25 + 0.6 * luck.nextDouble()) * math.min(a.shows, b.shows) + 0.1);
          final rm = ra * rb * math.sin(wide) / (ra * math.sin(u) + rb * math.sin(wide - u));
          fill(a, mid, ra, rm, shows, last);
          fill(mid, b, rm, rb, shows, last);
          mid.join(cells);
          return;
        }
      }
    }

    final first = open.first, end = _Ray(first.angle + 2 * math.pi, first.shows);
    for (var i = 0; i < rays; i++) {
      fill(open[i], i + 1 < rays ? open[i + 1] : end, 0, 0, 0, const []);
    }
    first.left.addAll(end.left);
    for (final o in open) {
      o.join(cells);
    }
    return cells;
  }

  static Spot _polar(Spot o, double a, double r) => (o.$1 + r * math.cos(a), o.$2 + r * math.sin(a));

  // Every place belongs to the nearest seed.
  List<_Cell> _grains(math.Random luck) {
    double wild(double v) => (luck.nextDouble() - 0.5) * v;
    const size = 0.042, far = 0.12;
    final seeds = <Spot>[
      for (var y = _y0, row = 0; y < high + size; y += size * 0.87, row++)
        for (var x = _x0 + (row.isOdd ? size / 2 : 0); x < right + size; x += size)
          (x + wild(size * 0.75), y + wild(size * 0.75))
    ];
    return [
      for (final (i, s) in seeds.indexed)
        () {
          final near = [
            for (final (j, q) in seeds.indexed)
              if (j != i && _gap(s, q) < far) (_gap(s, q), j)
          ]..sort((a, b) => a.$1.compareTo(b.$1));
          var cell = _Cell([
            (s.$1 - size, s.$2 - size),
            (s.$1 + size, s.$2 - size),
            (s.$1 + size, s.$2 + size),
            (s.$1 - size, s.$2 + size)
          ], const [
            1, 1, 1, 1 //
          ]);
          final beside = <int>[];
          for (final (d, j) in near) {
            final (qx, qy) = seeds[j];
            final nx = (qx - s.$1) / d, ny = (qy - s.$2) / d;
            final cut = cell.clip((nx, ny, nx * (qx + s.$1) / 2 + ny * (qy + s.$2) / 2, 1));
            if (cut == null) continue;
            cell = cut;
            beside.add(j);
          }
          return cell..beside.addAll(beside);
        }()
    ];
  }

  // Cuts the cells to the window.
  List<Shard> _trim(List<_Cell> cells) {
    final shards = <Shard>[], made = <int, List<int>>{};
    for (final (i, cell) in cells.indexed) {
      for (final o in outlines) {
        var part = cell;
        if (!cell.corners.every((c) => _inside(o, c)) || o.any((c) => _inside(cell.corners, c))) {
          part = _Cell(o, List.filled(o.length, Shard.frame));
          for (final side in cell.sides) {
            part = part.clip(side) ?? part;
          }
        }
        if (part.corners.length < 3) continue;
        final area = _area(part.corners);
        if (area < 2e-6) continue;
        var x = 0.0, y = 0.0;
        for (final (a, b) in part.corners) {
          x += a / part.corners.length;
          y += b / part.corners.length;
        }
        (made[i] ??= []).add(shards.length);
        shards.add(Shard(part.corners, part.edges, (x, y), area));
      }
    }
    for (final MapEntry(key: i, value: own) in made.entries) {
      for (final j in cells[i].beside) {
        for (final (a, b) in [
          for (final a in own)
            for (final b in made[j] ?? const <int>[]) (a, b)
        ]) {
          shards[a].beside.add(b);
          shards[b].beside.add(a);
        }
      }
    }
    return shards;
  }

  // Neighbours that stay stuck together when they fall.
  void _group(List<Shard> shards, math.Random luck) {
    var clump = 0;
    for (var i = 0; i < shards.length; i++) {
      if (shards[i].clump >= 0) continue;
      final want = laminated ? 1 + luck.nextInt(3) : 1 + luck.nextInt(7), most = laminated ? 0.03 : 0.01;
      var size = 0.0;
      final open = [i];
      for (var n = 0; n < want && open.isNotEmpty; n++) {
        final s = shards[open.removeAt(luck.nextInt(open.length))];
        if (s.clump >= 0 || n > 0 && size + s.area > most) continue;
        s.clump = clump;
        size += s.area;
        open.addAll(s.beside.where((b) => shards[b].clump < 0));
      }
      clump++;
    }
  }
}

class _Ray {
  final double angle, shows;
  final List<(double, double, int)> left = [], right = [];
  _Ray(this.angle, this.shows);

  // Pieces on both sides of a ray touch where their rings overlap.
  void join(List<_Cell> cells) {
    for (final (a, b, i) in left) {
      for (final (c, d, j) in right) {
        if (a < d && c < b) cells[i].beside.add(j);
      }
    }
  }
}

class _Cell {
  final List<Spot> corners;
  final List<double> edges;
  final Set<int> beside = {};
  _Cell(this.corners, this.edges);

  // The line through each edge, with the inside behind it.
  Iterable<(double, double, double, double)> get sides sync* {
    final way = Pane._area(corners) < 0 ? -1 : 1;
    for (var i = 0; i < corners.length; i++) {
      final (ax, ay) = corners[i];
      final (bx, by) = corners[(i + 1) % corners.length];
      final l = math.sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay));
      if (l < 1e-9) continue;
      final nx = way * (by - ay) / l, ny = way * (ax - bx) / l;
      yield (nx, ny, nx * ax + ny * ay, edges[i]);
    }
  }

  // Keeps what lies behind the line. Null when the line misses.
  _Cell? clip((double, double, double, double) side) {
    final (nx, ny, d, shows) = side;
    final n = corners.length, over = [for (final (x, y) in corners) nx * x + ny * y - d];
    if (over.every((v) => v <= 1e-9)) return null;
    final to = <Spot>[], tags = <double>[];
    for (var i = 0; i < n; i++) {
      final j = (i + 1) % n, a = over[i], b = over[j];
      final kept = a <= 1e-9, next = b <= 1e-9;
      if (kept) {
        to.add(corners[i]);
        tags.add(edges[i]);
      }
      if (kept == next) continue;
      final t = a / (a - b);
      final (ax, ay) = corners[i];
      final (bx, by) = corners[j];
      to.add((ax + t * (bx - ax), ay + t * (by - ay)));
      tags.add(kept ? shows : edges[i]);
    }
    return _Cell(to, tags);
  }
}

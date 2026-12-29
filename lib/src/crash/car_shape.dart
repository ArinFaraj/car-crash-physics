import 'dart:math' as math;
import 'dart:typed_data';

import '../damage/damage.dart' as dmg;

import '../drive/vec.dart';

class ShapeHit {
  final int side;
  final double distance;
  const ShapeHit(this.side, this.distance);
}

class CarShape {
  static const normals = [V3(-1, 0, 0), V3(1, 0, 0), V3(0, -1, 0), V3(0, 1, 0), V3(0, 0, 1)];
  static const _axis = [0, 0, 1, 1, 2];
  static const _sign = [-1.0, 1.0, -1.0, 1.0, 1.0];
  static const _facing = 0.08, _cover = 0.1;
  static final Map<String, CarShape> _built = {};

  final List<(List<int>, List<double>)> _points;
  final List<Int32List> _triangles;
  final dmg.CollisionMesh? _mesh;

  CarShape._(this._points, this._triangles, [this._mesh]);

  factory CarShape(dmg.Cage cage) => switch (cage.mesh) {
        null => CarShape._lattice(cage),
        final mesh => _built[cage.origin] ??= CarShape._ofMesh(mesh),
      };

  // The same car after the parts [gone] came off.
  CarShape without(Set<String> gone) {
    final mesh = _mesh;
    return mesh == null || gone.isEmpty ? this : CarShape._ofMesh(mesh, gone);
  }

  factory CarShape._lattice(dmg.Cage cage) {
    V3 node(int i) => V3(cage.rest[i * 3], cage.rest[i * 3 + 1], cage.rest[i * 3 + 2]);
    var middle = V3.zero;
    for (var i = 0; i < cage.nodeCount; i++) {
      middle = middle + node(i) * (1 / cage.nodeCount);
    }
    final sides = List.generate(normals.length, (_) => <int>[]);
    for (final f in cage.outerFaces()) {
      final a = node(f[0]), b = node(f[1]), c = node(f[2]), d = node(f[3]);
      final raw = (d - a).cross(c - b);
      final n = raw.dot((a + b + c + d) * 0.25 - middle) < 0 ? -raw.norm : raw.norm;
      for (var s = 0; s < normals.length; s++) {
        if (n.dot(normals[s]) > _facing) sides[s].addAll([f[0], f[1], f[3], f[0], f[3], f[2]]);
      }
    }
    return CarShape._([
      for (var i = 0; i < cage.nodeCount; i++) ([i], [1.0])
    ], [
      for (final s in sides) Int32List.fromList(s)
    ]);
  }

  factory CarShape._ofMesh(dmg.CollisionMesh mesh, [Set<String> gone = const {}]) {
    final at = mesh.rest, points = mesh.ties, sides = List.generate(normals.length, (_) => <int>[]);
    V3 corner(int i) => V3(at[i * 3], at[i * 3 + 1], at[i * 3 + 2]);
    for (var t = 0; t < mesh.count; t++) {
      if (gone.contains(mesh.parts[mesh.partOf[t]])) continue;
      final three = mesh.corners.sublist(t * 3, t * 3 + 3), a = corner(three[0]);
      final n = (corner(three[1]) - a).cross(corner(three[2]) - a);
      if (n.len < 1e-9) continue;
      for (var s = 0; s < normals.length; s++) {
        if (n.norm.dot(normals[s]).abs() > _facing) sides[s].addAll(three);
      }
    }
    final all = ShapePose._([for (final s in sides) Int32List.fromList(s)], at);
    return CarShape._(
        points,
        [
          for (final (s, t) in all._triangles.indexed)
            Int32List.fromList([
              for (var i = 0; i < t.length; i += 3)
                if (_shows(all, s, corner(t[i]), corner(t[i + 1]), corner(t[i + 2]))) ...[t[i], t[i + 1], t[i + 2]]
            ])
        ],
        mesh);
  }

  static bool _shows(ShapePose all, int side, V3 a, V3 b, V3 c) =>
      const [(0.34, 0.33), (0.1, 0.1), (0.8, 0.1), (0.1, 0.8)].any((q) {
        final d = all.distance(side, a * (1 - q.$1 - q.$2) + b * q.$1 + c * q.$2);
        return d == null || d > -_cover;
      });

  static (int, int) _across(int axis) => (axis == 0 ? 1 : 0, axis == 2 ? 1 : 2);

  static Float64List _place(List<(List<int>, List<double>)> points, Float64List x) {
    final out = Float64List(points.length * 3);
    for (final (i, (nodes, weights)) in points.indexed) {
      for (var k = 0; k < nodes.length; k++) {
        final n = nodes[k] * 3, w = weights[k];
        out[i * 3] += w * x[n];
        out[i * 3 + 1] += w * x[n + 1];
        out[i * 3 + 2] += w * x[n + 2];
      }
    }
    return out;
  }

  ShapePose pose(Float64List nodes) => ShapePose._(_triangles, _place(_points, nodes));

  static (V3, V3) box(Float64List x) => _boundsOf([for (var i = 0; i < x.length; i += 3) i], x);

  static (V3, V3) _boundsOf(List<int> starts, Float64List x) {
    var lo = const V3(double.infinity, double.infinity, double.infinity), hi = -lo;
    for (final i in starts) {
      lo = V3(math.min(lo.x, x[i]), math.min(lo.y, x[i + 1]), math.min(lo.z, x[i + 2]));
      hi = V3(math.max(hi.x, x[i]), math.max(hi.y, x[i + 1]), math.max(hi.z, x[i + 2]));
    }
    return (lo, hi);
  }
}

// The surface as bent by one state of the lattice.
class ShapePose {
  static const _bin = 0.1;
  final List<Int32List> _triangles;
  final Float64List x;
  final List<_Bins?> _bins = List.filled(CarShape.normals.length, null);
  ShapePose._(this._triangles, this.x);

  late final (V3, V3) box = CarShape.box(x);

  (V3, V3) bounds(int side) => CarShape._boundsOf([for (final n in _triangles[side]) n * 3], x);

  // Each bin lists its triangles by their highest corner, highest first, so a search can stop early.
  _Bins _sorted(int side) {
    final axis = CarShape._axis[side], sign = CarShape._sign[side];
    final (u, v) = CarShape._across(axis);
    final t = _triangles[side], n = t.length ~/ 3;
    final top = Float64List(n), order = List.generate(n, (i) => i);
    var u0 = double.infinity, v0 = double.infinity, u1 = -double.infinity, v1 = -double.infinity;
    for (var i = 0; i < n; i++) {
      var high = double.negativeInfinity;
      for (var k = 0; k < 3; k++) {
        final c = t[i * 3 + k] * 3, h = sign * x[c + axis], cu = x[c + u], cv = x[c + v];
        if (h > high) high = h;
        if (cu < u0) u0 = cu;
        if (cu > u1) u1 = cu;
        if (cv < v0) v0 = cv;
        if (cv > v1) v1 = cv;
      }
      top[i] = high;
    }
    order.sort((a, b) => top[b].compareTo(top[a]));
    final wide = ((u1 - u0) / _bin).floor() + 1, tall = ((v1 - v0) / _bin).floor() + 1;
    final cells = List.generate(wide * tall, (_) => <int>[]);
    for (final i in order) {
      final a = t[i * 3] * 3, b = t[i * 3 + 1] * 3, c = t[i * 3 + 2] * 3;
      final ua = x[a + u], ub = x[b + u], uc = x[c + u], va = x[a + v], vb = x[b + v], vc = x[c + v];
      final left = ((math.min(ua, math.min(ub, uc)) - u0) / _bin).floor(),
          right = ((math.max(ua, math.max(ub, uc)) - u0) / _bin).floor();
      final low = ((math.min(va, math.min(vb, vc)) - v0) / _bin).floor(),
          high = ((math.max(va, math.max(vb, vc)) - v0) / _bin).floor();
      for (var q = low; q <= high; q++) {
        for (var p = left; p <= right; p++) {
          cells[q * wide + p].add(i);
        }
      }
    }
    return _Bins(u0, v0, wide, tall, cells, top);
  }

  double? distance(int side, V3 p) {
    final d = _out(side, p.x, p.y, p.z);
    return d == double.infinity ? null : d;
  }

  double _out(int side, double px, double py, double pz) {
    final t = _triangles[side];
    if (t.isEmpty) return double.infinity;
    final bins = _bins[side] ??= _sorted(side);
    final axis = CarShape._axis[side], sign = CarShape._sign[side];
    final u = axis == 0 ? 1 : 0, v = axis == 2 ? 1 : 2;
    final pu = u == 0 ? px : py, pv = v == 1 ? py : pz;
    var height = double.negativeInfinity;
    for (final i in bins.at(pu, pv)) {
      if (bins.top[i] <= height) break;
      final a = t[i * 3] * 3, b = t[i * 3 + 1] * 3, c = t[i * 3 + 2] * 3;
      final bu = x[b + u] - x[a + u], bv = x[b + v] - x[a + v];
      final cu = x[c + u] - x[a + u], cv = x[c + v] - x[a + v];
      final area = bu * cv - bv * cu;
      if (area.abs() < 1e-9) continue;
      final qu = pu - x[a + u], qv = pv - x[a + v];
      final wb = (qu * cv - qv * cu) / area, wc = (bu * qv - bv * qu) / area;
      if (wb < -1e-6 || wc < -1e-6 || wb + wc > 1 + 1e-6) continue;
      final h = sign * (x[a + axis] * (1 - wb - wc) + x[b + axis] * wb + x[c + axis] * wc);
      if (h > height) height = h;
    }
    return height.isFinite
        ? sign *
                (axis == 0
                    ? px
                    : axis == 1
                        ? py
                        : pz) -
            height
        : double.infinity;
  }

  // The distance of [nearest], infinite where there is none.
  double gap(double px, double py, double pz, double enough) {
    var best = double.negativeInfinity;
    var covered = true;
    for (var s = 0; s < CarShape.normals.length; s++) {
      final d = _out(s, px, py, pz);
      if (d == double.infinity) {
        covered = false;
      } else if (d > best) {
        best = d;
        if (d > enough) return d;
      }
    }
    return best == double.negativeInfinity || (!covered && best <= 0) ? double.infinity : best;
  }

  // The side p is furthest out on. One found further than [enough] out ends the search.
  ShapeHit? nearest(V3 p, {double enough = double.infinity}) {
    ShapeHit? best;
    var covered = true;
    for (var s = 0; s < CarShape.normals.length; s++) {
      final d = distance(s, p);
      if (d == null) {
        covered = false;
      } else if (best == null || d > best.distance) {
        best = ShapeHit(s, d);
        if (d > enough) return best;
      }
    }
    return best == null || (!covered && best.distance <= 0) ? null : best;
  }
}

class _Bins {
  final double u0, v0;
  final int wide, tall;
  final List<List<int>> cells;
  final Float64List top;
  const _Bins(this.u0, this.v0, this.wide, this.tall, this.cells, this.top);

  List<int> at(double u, double v) {
    final p = ((u - u0) / ShapePose._bin).floor(), q = ((v - v0) / ShapePose._bin).floor();
    return p < 0 || q < 0 || p >= wide || q >= tall ? const [] : cells[q * wide + p];
  }
}

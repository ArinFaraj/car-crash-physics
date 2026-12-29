import 'dart:math' as math;
import 'dart:typed_data';

import 'cage.dart';
import 'solver.dart';

class MeshSpot {
  final int triangle, patch;
  final double u, v;
  const MeshSpot(this.triangle, this.patch, this.u, this.v);
}

class CollisionMesh {
  static const _spacing = 0.05, _flat = 0.1, patchSize = 0.2;

  final Cage cage;
  final List<String> parts = [];
  final List<int> partOf = [];
  final List<Int32List> _nodes = [];
  final List<Float64List> _weights = [];
  final Set<String> still;
  final List<bool> _stands = [];
  final List<(int, List<double>)> _place = [];
  final List<int> corners = [];
  final List<MeshSpot> spots = [];
  final List<int> firstSpot = [];
  late final Float64List rest = place(cage.rest);
  late final int patches;
  late final Float64List reach;
  final Map<int, ContactPoint> _made = {};
  static final Map<String, Map<int, SkinPoint>> _tied = {};
  late final Map<int, SkinPoint> _ties = _tied[cage.origin] ??= {};

  CollisionMesh(this.cage, Iterable<Map<String, String>> rows, {this.still = const {}}) {
    for (final row in rows) {
      final part = parts.length, base = _nodes.length;
      parts.add(row['part']!);
      final at = _ints(row['verts']!);
      for (var i = 0; i + 3 < at.length; i += 4) {
        final u = [for (var k = 1; k < 4; k++) at[i + k] / 999];
        _place.add((at[i], u));
        final cell = cage.rawCells[at[i]];
        _nodes.add(Int32List.fromList(cell));
        _stands.add(still.contains(row['part']));
        _weights.add(Float64List.fromList([for (var k = 0; k < 8; k++) _share(k, u)]));
      }
      final t = _ints(row['triangles']!);
      corners.addAll([for (final c in t) base + c]);
      partOf.addAll(List.filled(t.length ~/ 3, part));
    }
    _spread();
  }

  int get count => partOf.length;

  List<(List<int>, List<double>)> get ties => [for (final (i, n) in _nodes.indexed) (n, _weights[i])];

  static List<int> _ints(String s) => [for (final e in s.split(' ')) int.parse(e)];

  static double _share(int k, List<double> u) =>
      (k >> 2 & 1 == 1 ? u[0] : 1 - u[0]) * (k >> 1 & 1 == 1 ? u[1] : 1 - u[1]) * (k & 1 == 1 ? u[2] : 1 - u[2]);

  Float64List place(Float64List nodes) {
    final out = Float64List(_nodes.length * 3);
    for (var i = 0; i < _nodes.length; i++) {
      final n = _nodes[i], w = _weights[i], x = _stands[i] ? cage.rest : nodes;
      var a = 0.0, b = 0.0, c = 0.0;
      for (var k = 0; k < 8; k++) {
        final j = n[k] * 3, q = w[k];
        a += q * x[j];
        b += q * x[j + 1];
        c += q * x[j + 2];
      }
      out[i * 3] = a;
      out[i * 3 + 1] = b;
      out[i * 3 + 2] = c;
    }
    return out;
  }

  List<double> at(MeshSpot s, Float64List verts) {
    final a = corners[s.triangle * 3] * 3, b = corners[s.triangle * 3 + 1] * 3, c = corners[s.triangle * 3 + 2] * 3;
    final w = 1 - s.u - s.v;
    return [for (var k = 0; k < 3; k++) w * verts[a + k] + s.u * verts[b + k] + s.v * verts[c + k]];
  }

  void _spread() {
    final names = <String, int>{};
    reach = Float64List(count);
    for (var t = 0; t < count; t++) {
      firstSpot.add(spots.length);
      List<double> p(int k) => rest.sublist(corners[t * 3 + k] * 3, corners[t * 3 + k] * 3 + 3);
      final a = p(0), b = p(1), c = p(2);
      double gap(List<double> p, List<double> q) =>
          math.sqrt([for (var k = 0; k < 3; k++) (p[k] - q[k]) * (p[k] - q[k])].reduce((x, y) => x + y));
      final longest = math.max(gap(a, b), math.max(gap(b, c), gap(c, a)));
      reach[t] = longest;
      final e = [for (var k = 0; k < 3; k++) b[k] - a[k]], f = [for (var k = 0; k < 3; k++) c[k] - a[k]];
      final n = [e[1] * f[2] - e[2] * f[1], e[2] * f[0] - e[0] * f[2], e[0] * f[1] - e[1] * f[0]]
          .map((v) => v.abs())
          .toList();
      final steps = math.max(1, (longest / (n[2] > 2 * math.max(n[0], n[1]) ? _flat : _spacing)).ceil());
      for (var i = 0; i <= steps; i++) {
        for (var j = 0; i + j <= steps; j++) {
          final u = i / steps, v = j / steps;
          final key = [
            partOf[t],
            for (var k = 0; k < 3; k++) (((1 - u - v) * a[k] + u * b[k] + v * c[k]) / patchSize).floor()
          ].join(' ');
          spots.add(MeshSpot(t, names[key] ??= names.length, u, v));
        }
      }
    }
    firstSpot.add(spots.length);
    patches = names.length;
  }

  // One spot per patch, the one nearest to its middle.
  late final List<int> middles = () {
    final sum = Float64List(patches * 4);
    for (final s in spots) {
      final p = at(s, rest);
      for (var k = 0; k < 3; k++) {
        sum[s.patch * 4 + k] += p[k];
      }
      sum[s.patch * 4 + 3]++;
    }
    final best = List.filled(patches, 0), gap = List.filled(patches, double.infinity);
    for (final (i, s) in spots.indexed) {
      final p = at(s, rest);
      var d = 0.0;
      for (var k = 0; k < 3; k++) {
        final e = p[k] - sum[s.patch * 4 + k] / sum[s.patch * 4 + 3];
        d += e * e;
      }
      if (d < gap[s.patch]) {
        gap[s.patch] = d;
        best[s.patch] = i;
      }
    }
    return best;
  }();

  List<SkinPoint> get skin => [for (final i in middles) _tie(i)];

  String partAt(int spot) => parts[partOf[spots[spot].triangle]];

  ContactPoint point(int spot, Float64List invMass) => _made[spot] ??= () {
        final (nodes, weights) = _tie(spot).tie(cage.rawCells);
        return ContactPoint(nodes, weights, null, partAt(spot))..bind(invMass);
      }();

  SkinPoint _tie(int spot) => _ties[spot] ??= _findTie(spot);

  SkinPoint _findTie(int spot) {
    final s = spots[spot], p = at(s, rest);
    (int, List<double>)? best;
    var off = double.infinity;
    for (var k = 0; k < 3; k++) {
      final (cell, start) = _place[corners[s.triangle * 3 + k]];
      final (u, miss) = _inside(cage.rawCells[cell], start, p);
      if (miss < off - 1e-6) {
        off = miss;
        best = (cell, u);
      }
      if (off < 1e-6) break;
    }
    return SkinPoint(partAt(spot), [best!.$1, for (final u in best.$2) (u * 255).round()]);
  }

  (List<double>, double) _inside(List<int> cell, List<double> start, List<double> p) {
    final u = List.of(start), x = cage.rest;
    List<double> blend(List<double> u) {
      final out = [0.0, 0.0, 0.0];
      for (var k = 0; k < 8; k++) {
        final w = _share(k, u);
        for (var q = 0; q < 3; q++) {
          out[q] += w * x[cell[k] * 3 + q];
        }
      }
      return out;
    }

    for (var round = 0; round < 5; round++) {
      final now = blend(u), r = [for (var q = 0; q < 3; q++) p[q] - now[q]];
      final j = [
        for (var a = 0; a < 3; a++)
          () {
            final hi = blend([for (var b = 0; b < 3; b++) b == a ? 1 : u[b]]),
                lo = blend([for (var b = 0; b < 3; b++) b == a ? 0 : u[b]]);
            return [for (var q = 0; q < 3; q++) hi[q] - lo[q]];
          }()
      ];
      List<double> cross(List<double> a, List<double> b) =>
          [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
      double dot(List<double> a, List<double> b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
      final det = dot(j[0], cross(j[1], j[2]));
      if (det.abs() < 1e-9) break;
      u[0] += dot(r, cross(j[1], j[2])) / det;
      u[1] += dot(r, cross(j[2], j[0])) / det;
      u[2] += dot(r, cross(j[0], j[1])) / det;
    }
    for (var k = 0; k < 3; k++) {
      u[k] = u[k].clamp(0.0, 1.0).toDouble();
    }
    final now = blend(u);
    return (u, math.sqrt([for (var q = 0; q < 3; q++) (p[q] - now[q]) * (p[q] - now[q])].reduce((a, b) => a + b)));
  }
}

import 'dart:math' as math;
import 'dart:typed_data';

import 'mesh.dart';
import 'solver.dart';

// Picks, per patch of the collision mesh and per thing it is near, the one spot that is deepest in it.
class CollisionPicker {
  final CollisionMesh mesh;
  final Set<int> _picked = {};
  late Float64List _nodes, _verts;
  bool _placed = false;
  Set<String> _gone = const {};
  late final Float64List _gap = Float64List(mesh.patches);
  late final Int32List _spot = Int32List(mesh.patches);
  CollisionPicker(this.mesh);

  void start(Float64List nodes, Set<String> gone) {
    _picked.clear();
    _gone = gone;
    _placed = false;
    _nodes = nodes;
  }

  // [gap] is the distance of a point of the car to the other surface. Spots deeper than [deepest] count only if [any].
  List<int> add(double margin, double deepest, double Function(double x, double y, double z) gap,
      {bool any = false, bool Function(double x, double y, double z, double reach)? reaches}) {
    if (!_placed) {
      _verts = mesh.place(_nodes);
      _placed = true;
    }
    final v = _verts;
    double far(int k, double x, double y, double z) {
      final dx = v[k] - x, dy = v[k + 1] - y, dz = v[k + 2] - z;
      return dx * dx + dy * dy + dz * dz;
    }

    _gap.fillRange(0, _gap.length, margin);
    final met = <int>{};
    for (var t = 0; t < mesh.count; t++) {
      if (_gone.isNotEmpty && _gone.contains(mesh.parts[mesh.partOf[t]])) continue;
      final a = mesh.corners[t * 3] * 3, b = mesh.corners[t * 3 + 1] * 3, c = mesh.corners[t * 3 + 2] * 3;
      final x = (v[a] + v[b] + v[c]) / 3,
          y = (v[a + 1] + v[b + 1] + v[c + 1]) / 3,
          z = (v[a + 2] + v[b + 2] + v[c + 2]) / 3;
      final reach = math.sqrt(math.max(far(a, x, y, z), math.max(far(b, x, y, z), far(c, x, y, z))));
      if (reaches != null ? !reaches(x, y, z, reach) : gap(x, y, z) > margin + reach) continue;
      for (var i = mesh.firstSpot[t]; i < mesh.firstSpot[t + 1]; i++) {
        final s = mesh.spots[i], w = 1 - s.u - s.v;
        final d = gap(w * v[a] + s.u * v[b] + s.v * v[c], w * v[a + 1] + s.u * v[b + 1] + s.v * v[c + 1],
            w * v[a + 2] + s.u * v[b + 2] + s.v * v[c + 2]);
        if (d >= _gap[s.patch] || !any && d < -deepest) continue;
        _gap[s.patch] = d;
        _spot[s.patch] = i;
        met.add(s.patch);
      }
    }
    final out = [for (final p in met) _spot[p]];
    keep(out);
    return out;
  }

  void keep(List<int> spots) => _picked.addAll(spots);

  Iterable<ContactPoint> points(Float64List invMass) => [
        for (final i in _picked)
          if (!mesh.still.contains(mesh.partAt(i))) mesh.point(i, invMass)
      ];

  Iterable<(ContactPoint, List<double>)> standing(Float64List invMass) => [
        for (final i in _picked)
          if (mesh.still.contains(mesh.partAt(i))) (mesh.point(i, invMass), mesh.at(mesh.spots[i], mesh.rest))
      ];
}

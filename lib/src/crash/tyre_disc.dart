import 'dart:math' as math;

import 'solids.dart';
import '../drive/vec.dart';

// The collision shape of a wheel.
class TyreDisc {
  static const _around = 32, _across = [-0.5, 0.0, 0.5], _level = 0.004;

  final double radius, width;
  final V3 centre, along, up, axle;
  TyreDisc(this.radius, this.width, this.centre, this.along, this.up, this.axle);

  // One spot per slice of the tyre, in the middle of whatever lies equally deep.
  List<(V3, Face, double)> deepest(Solid s) {
    if (!s.near(centre, radius + width)) return const [];
    final out = <(V3, Face, double)>[];
    for (final side in _across) {
      final middle = centre + axle * (side * width);
      final points = [
        middle,
        for (var i = 0; i < _around; i++)
          for (final r in [radius, radius / 2])
            middle + along * (r * math.cos(2 * math.pi * i / _around)) + up * (r * math.sin(2 * math.pi * i / _around))
      ];
      final gaps = [for (final p in points) s.face(p).distance(p)];
      final least = gaps.reduce(math.min);
      final level = [
        for (final (i, p) in points.indexed)
          if (gaps[i] <= least + _level) p
      ];
      final at = level.reduce((a, b) => a + b) * (1 / level.length), face = s.face(at);
      out.add((at, face, face.distance(at)));
    }
    return out;
  }
}

import 'dart:math' as math;

import '../drive/vec.dart';

// A mirror, headlight unit or number plate. One hard push takes it off, sooner after earlier hits.
class SmallPart {
  // Closing speed (m/s) a light or plate needs to come off, a mirror needs none.
  static const _slowest = 5.0;
  static const _reach = 0.15, _spares = 500.0, _pushPerPoint = 4.0;

  final String name, parent;
  final double kg;
  final V3 lo, hi;
  final int cell;
  final V3 at;
  final double limit, softens, most;
  double damage = 0, _worn = 0;
  bool off = false;

  SmallPart._(this.name, this.parent, this.kg, this.lo, this.hi, this.cell, this.at,
      {required this.limit, required this.softens, required this.most});

  factory SmallPart(Map<String, String> row) {
    V3 v(String key) {
      final p = [for (final e in row[key]!.split(' ')) double.parse(e)];
      return V3(p[0], p[1], p[2]);
    }

    final name = row['part']!, lamp = name.startsWith('headlightcase');
    return SmallPart._(
        name, row['parent']!, double.parse(row['kg']!), v('lo'), v('hi'), int.parse(row['cell']!), v('at'),
        limit: lamp
            ? 1500
            : name.startsWith('plate')
                ? 5000
                : 1000,
        softens: lamp ? 350 : 100,
        most: lamp ? 600 : 100);
  }

  bool get lamp => name.startsWith('headlightcase');

  bool get mirror => name.startsWith('mirror');

  V3 get middle => (lo + hi) * 0.5;

  List<V3> get corners =>
      [for (var k = 0; k < 8; k++) V3(k & 4 == 0 ? lo.x : hi.x, k & 2 == 0 ? lo.y : hi.y, k & 1 == 0 ? lo.z : hi.z)];

  // [own]: the collision mesh has triangles of this very part.
  bool feels(String part, V3 rest, bool own) =>
      mirror && own ? part == name : !part.startsWith('mirror') && _near(rest);

  bool _near(V3 p) =>
      p.x > lo.x - _reach &&
      p.x < hi.x + _reach &&
      p.y > lo.y - _reach &&
      p.y < hi.y + _reach &&
      p.z > lo.z - _reach &&
      p.z < hi.z + _reach;

  // Only a crash that is over weakens the mount, so a light is not lost to many small pushes of one hit.
  void settle() => _worn = damage;

  bool hit(double whole, double share, double closing) {
    if (off) return false;
    final push = lamp ? whole * share : whole;
    final holds = limit * (1 - 0.9 * math.min(1, _worn / softens));
    off = push > holds && (mirror || closing >= _slowest);
    damage = off ? most : math.min(most, damage + math.max(0, push - _spares) / _pushPerPoint);
    return off;
  }
}

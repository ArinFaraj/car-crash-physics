import 'dart:math' as math;
import 'dart:typed_data';

import 'package:car_crash_physics/car_crash_physics.dart';
import 'package:car_crash_physics/damage.dart';
import 'package:test/test.dart';

import 'support.dart';

const _n = 20;

// A flat sheet of one square metre in the middle of a box of one cell.
SkinMesh _sheet() {
  final at = <double>[], normals = <double>[], triangles = <int>[];
  for (var i = 0; i <= _n; i++) {
    for (var j = 0; j <= _n; j++) {
      at.addAll([i / _n, j / _n, 0.5]);
      normals.addAll([0, 0, 1]);
      if (i == _n || j == _n) continue;
      final a = i * (_n + 1) + j;
      triangles.addAll([a, a + _n + 1, a + 1, a + 1, a + _n + 1, a + _n + 2]);
    }
  }
  return SkinMesh.cover(
      Float64List.fromList(at), Float64List.fromList(normals), triangles, List.filled(at.length ~/ 3, 0), 0.06);
}

final Float64List _box = Float64List.fromList([
  for (var k = 0; k < 8; k++) ...[k & 4 == 0 ? 0 : 1, k & 2 == 0 ? 0 : 1, k & 1 == 0 ? 0 : 1]
]);
const _cell = [
  [0, 1, 2, 3, 4, 5, 6, 7]
];

Float64List _squeezed(double by) => Float64List.fromList([
      for (var i = 0; i < 24; i++) i % 3 == 0 ? _box[i] * (1 - by) : _box[i],
    ]);

double _length(SkinMesh m, Float64List x) {
  var sum = 0.0;
  for (var e = 0; e < m.edges.length; e += 2) {
    var d = 0.0;
    for (var k = 0; k < 3; k++) {
      final v = x[m.edges[e] * 3 + k] - x[m.edges[e + 1] * 3 + k];
      d += v * v;
    }
    sum += math.sqrt(d);
  }
  return sum;
}

void main() {
  test('whole metal stays where it was', () {
    final mesh = _sheet(), skin = Skin(mesh, _cell, _box, const []);
    expect(skin.update(_box, const [], step), isFalse);
    for (var i = 0; i < mesh.count; i++) {
      final row = skin.table.sublist(i * 16, i * 16 + 12);
      expect(row, [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0].map((v) => near(v, 1e-5)).toList());
    }
  });

  test('squeezed metal folds and keeps most of its length', () {
    final mesh = _sheet(), skin = Skin(mesh, _cell, _box, const []);
    for (var i = 1; i <= 20; i++) {
      skin.update(_squeezed(0.3 * i / 20), const [], step);
    }
    final flat = Float64List.fromList([for (var i = 0; i < skin.x.length; i++) mesh.rest[i] * (i % 3 == 0 ? 0.7 : 1)]);
    final whole = _length(mesh, mesh.rest), pressed = whole - _length(mesh, flat), lost = whole - _length(mesh, skin.x);
    expect(lost, lessThan(0.5 * pressed));
    final up = [for (var i = 2; i < skin.x.length; i += 3) (skin.x[i] - 0.5).abs()].reduce(math.max);
    expect(up, inInclusiveRange(0.02, 0.2));
    expect(skin.crease.reduce(math.max), greaterThan(0.05));
  });

  test('metal stays out of what it hits', () {
    final mesh = _sheet(), skin = Skin(mesh, _cell, _box, const []);
    const post = SkinBlock([1, 0, 0, 0, 1, 0, 0, 0, 1], [0.5, 0.5, 0.4], [0.15, 0.15, 0.14], round: true);
    for (var i = 1; i <= 20; i++) {
      skin.update(_squeezed(0.2 * i / 20), const [post], step);
    }
    for (var i = 0; i < mesh.count; i++) {
      final x = skin.x[i * 3] - 0.5, y = skin.x[i * 3 + 1] - 0.5, z = skin.x[i * 3 + 2] - 0.4;
      final deep = math.min(0.15 - math.sqrt(x * x + y * y), 0.14 - z.abs());
      expect(deep, lessThan(1e-6));
    }
  });

  test('a dressed car bends without tearing itself apart', () {
    final lot = CrashLot(), car = Wreck(fresh('sedan'), damage, lot.solids), shell = car.cage.mesh!;
    final at = Float64List.fromList(shell.place(car.cage.rest));
    final names = {for (final (i, p) in shell.parts.indexed) p: i};
    final partOf = List.filled(at.length ~/ 3, 0);
    for (var t = 0; t < shell.count; t++) {
      for (var k = 0; k < 3; k++) {
        partOf[shell.corners[t * 3 + k]] = shell.partOf[t];
      }
    }
    final up = Float64List.fromList([for (var i = 0; i < at.length; i++) i % 3 == 2 ? 1 : 0]);
    car.dress(SkinMesh.cover(at, up, shell.corners.toList(), partOf, 0.1), names);
    lot.start(car.car, 'wall', 100);
    for (var i = 0; i < 1.5 / step; i++) {
      car.step(step);
      car.moveSkin(step);
    }
    final skin = car.skin!;
    expect(skin.table.every((v) => v.isFinite), isTrue);
    expect(skin.crease.reduce(math.max), greaterThan(0.1));
    expect(skin.torn / (skin.mesh.edges.length / 2), lessThan(0.05));
  });
}

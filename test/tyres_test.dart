import 'dart:math' as math;
import 'dart:typed_data';

import 'package:car_crash_physics/car_crash_physics.dart';
import 'package:car_crash_physics/damage.dart' show Panel, Params;
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test('every part hangs still on its pins', () {
    for (final model in cars) {
      final kg = data.car(model)!.mass, body = damage.cage(model)..lumpMass(kg);
      for (final p in Panel.build(damage, model, body, Params(), kg)) {
        expect(p.bent(body.rest), isFalse);
        p.release(body.rest, Float64List(body.rest.length));
        final from = Float64List.fromList(p.soft.x);
        for (final pin in p.pins) {
          final (gap, turn) = (pin
                ..follow(body.rest, body.rest)
                ..aim(1))
              .gapTo(p.soft.x);
          expect(gap, lessThan(2e-3), reason: '$model ${p.name}');
          expect(turn, lessThan(0.01), reason: '$model ${p.name}');
        }
        for (var i = 0; i < 12; i++) {
          p.step(step, 0, const [], body.rest, body.rest, folding: true);
        }
        final moved = [for (var i = 0; i < from.length; i++) (p.soft.x[i] - from[i]).abs()].reduce(math.max);
        expect(moved, lessThan(3e-3), reason: '$model ${p.name}');
      }
    }
  });

  test('no tyre sinks into what it hits, no loose part stays in its own tyre', () {
    for (final test in ['wall', 'offset', 'pole', 'side', 'angle', 'scrape', 'wheel']) {
      final lot = CrashLot(), w = Wreck(fresh('sedan'), damage, lot.solids);
      lot.start(w.car, test, 180);
      var deep = 0.0, inside = 0.0;
      for (var i = 0; i < 1.5 / step; i++) {
        w.step(step);
        deep = math.max(deep, _sunk(w, lot.solids));
        if (w.tyreOverlap > 0.02) inside += step;
      }
      expect(deep, lessThan(0.035), reason: test);
      expect(inside, lessThan(0.5), reason: test);
    }
  });

  test('a tyre dents the part it presses into and frees it', () {
    for (final kmh in [176.0, 178.0, 181.0]) {
      final lot = CrashLot(), w = Wreck(fresh('sedan'), damage, lot.solids);
      lot.start(w.car, 'pole', kmh);
      var inside = 0.0;
      for (var i = 0; i < 1.5 / step; i++) {
        w.step(step);
        if (w.tyreOverlap > 0.02) inside += step;
      }
      expect(inside, lessThan(0.5), reason: '$kmh');
    }
  });

  test('a car without tables of its own gets a box lattice', () {
    final bare = Wreck(fresh('sedan'), DamageData(const {}), CrashLot().solids);
    expect(bare.realCage, isFalse);
    expect(bare.cage.cellCount, 30);
  });
}

double _sunk(Wreck w, List<Solid> solids) {
  var deep = 0.0;
  for (final (i, q) in w.car.wheels.indexed) {
    if (q.gone) continue;
    final c = w.wheelCentre(i), r = q.geom.radius, half = q.geom.width / 2;
    final sin = math.sin(q.steerAngle), cos = math.cos(q.steerAngle);
    for (final s in solids) {
      if (!s.near(w.car.pos + w.car.rot.rotate(c - w.car.com), r + half)) continue;
      for (var a = 0; a < 48; a++) {
        for (final x in [-half, 0.0, half]) {
          final y = r * math.cos(a * math.pi / 24), z = r * math.sin(a * math.pi / 24);
          final p = w.car.pos + w.car.rot.rotate(c + V3(x * cos + y * sin, y * cos - x * sin, z) - w.car.com);
          deep = math.max(deep, -s.face(p).distance(p));
        }
      }
    }
  }
  return deep;
}

import 'dart:math' as math;

import 'package:car_crash_physics/car_crash_physics.dart';
import 'package:car_crash_physics/io.dart';
import 'package:test/test.dart';

const _dt = 1 / 120;

void main() {
  final data = loadCarData(), damage = loadDamageData();

  (Wreck, CrashLot, Map<String, double>) run(String model, String stunt, double seconds, {double? kmh}) {
    final lot = CrashLot(), car = Wreck(Car(data.car(model)!)..settle(1), damage, lot.solids);
    final parked = Wreck(Car(data.car(model)!)..settle(1), damage, lot.solids)..parked = true;
    lot.park(parked.car);
    lot.start(car.car, stunt, kmh ?? CrashLot.stunts[stunt]!, parked: parked.car);
    double energy() => car.energy + car.car.spec.mass * g * car.car.pos.z;
    final start = energy(), stands = car.car.pos.z;
    var turned = 0.0, high = 0.0, most = 1.0, air = 0.0;
    for (var i = 0; i < seconds / _dt; i++) {
      Wreck.stepAll([car, parked], _dt, props: lot.props);
      turned += car.car.angVel.dot(car.car.forward) * _dt;
      high = math.max(high, car.car.pos.z - stands);
      most = math.max(most, energy() / start);
      if (!car.car.wheels.any((w) => w.contact)) air += _dt;
    }
    return (car, lot, {'turned': turned, 'high': high, 'energy': most, 'air': air, 'parked': parked.maxDent});
  }

  for (final model in ['sedan', 'hatch', 'suv']) {
    test('$model jumps over the parked car and lands on its wheels', () {
      final (car, lot, seen) = run(model, 'jump', 3.5);
      expect(seen['air'], greaterThan(0.5));
      expect(seen['high'], greaterThan(1.5));
      expect(seen['parked'], 0);
      expect(seen['energy'], lessThan(1.02));
      expect(car.car.up.z, greaterThan(0.95));
      expect(car.car.pos.y, greaterThan(lot.landing.y));
    });

    test('$model turns over once on the corkscrew', () {
      final (car, _, seen) = run(model, 'barrel roll', 4);
      expect(seen['turned']!.abs() / (2 * math.pi), closeTo(1, 0.15));
      expect(seen['energy'], lessThan(1.02));
      expect(car.car.up.z, greaterThan(0.9));
    });
  }

  test('a car stands still on a slope with the handbrake on', () {
    final ramp = HillSolid(0, 0, 3, 10, (_, y) => (y + 10) * 0.15);
    final car = Wreck(Car(data.car('sedan')!)..settle(1), damage, [ramp]);
    car.car.input.handbrake = 1;
    car.car.pos = V3(0, 0, car.car.pos.z + 1.55);
    for (var i = 0; i < 360; i++) {
      car.step(_dt);
    }
    final at = car.car.pos;
    for (var i = 0; i < 120; i++) {
      car.step(_dt);
    }
    expect((car.car.pos - at).len, lessThan(0.02));
    expect(math.asin(car.car.forward.z) / deg, closeTo(math.atan(0.15) / deg, 1.5));
  });

  test('bowling sends the barrels flying and they come to rest', () {
    final (car, lot, _) = run('sedan', 'bowling', 9);
    final stood = CrashLot().props;
    final hit = [
      for (final (i, b) in lot.props.indexed)
        if ((b.pos - stood[i].pos).len > 0.5) b
    ];
    expect(hit.length, greaterThanOrEqualTo(8));
    for (final b in lot.props) {
      expect(b.height, closeTo(0, 0.03));
      if ((b.pos - car.car.pos).len > 5) expect(b.vel.len, lessThan(4));
    }
  });

  test('a ramp has a slope, sides and an end', () {
    final ramp = HillSolid(0, 0, 2, 5, (_, y) => (y + 5) * 0.2);
    expect(ramp.top, closeTo(2, 1e-6));
    expect(ramp.heightAt(0, 0), closeTo(1, 1e-6));
    expect(ramp.face(const V3(0, 0, 0.9)).normal.z, greaterThan(0.9));
    expect(ramp.face(const V3(1.95, 3, 0.5)).normal.x, closeTo(1, 1e-6));
    expect(ramp.face(const V3(0, 4.95, 0.5)).normal.y, closeTo(1, 1e-6));
    expect(ramp.under(const V3(0, -5.5, 0.3)), isNull);
    expect(ramp.under(const V3(0, 0, 1.3))!.distance(const V3(0, 0, 1)), closeTo(0, 1e-3));
  });

  test('the centre of mass goes back with a crushed front, and the car falls back on its wheels', () {
    final (car, _, _) = run('sedan', 'wall', 3, kmh: 160);
    final whole = Car(data.car('sedan')!);
    expect(car.car.com.y, lessThan(whole.com.y - 0.1));
    expect(car.car.forward.z.abs(), lessThan(0.3));
  });

  test('a loose part turns about the middle of its metal', () {
    final bow = [for (var i = 0; i <= 200; i++) V3(math.cos(math.pi * i / 200), math.sin(math.pi * i / 200), 0)];
    final (middle, all, outside) = LooseBody.shape(bow);
    expect(middle.y, closeTo(2 / math.pi, 0.01));
    final part = LooseBody('bow', 6, outside, const V3(0, 0, 50), Quat.identity, V3.zero, const V3(1, 2, 0.5),
        solid: all, fill: 0);
    var fastest = 0.0;
    for (var i = 0; i < 240; i++) {
      part.step(_dt, const []);
      fastest = math.max(fastest, part.spin.len);
    }
    expect(part.pos.x.abs() + part.pos.y.abs(), lessThan(1e-6));
    expect(fastest, lessThan(4));
  });

  test('a lost wheel rolls on, falls over and lies flat', () {
    final wheel = LooseWheel(0, 0.34, 0.24, const V3(0, 0, 0.45), Quat.axisAngle(V3.uy, 25 * deg), const V3(0, 8, 0),
        const V3(-8 / 0.34, 0, 0));
    for (var i = 0; i < 60; i++) {
      wheel.step(_dt, const []);
    }
    expect(wheel.pos.y, greaterThan(3));
    for (var i = 0; i < 120 * 30 && !wheel.resting; i++) {
      wheel.step(_dt, const []);
    }
    expect(wheel.resting, isTrue);
    expect(wheel.rot.rotate(V3.ux).z.abs(), greaterThan(0.95));
  });

  test('the camera swings back behind a moving car, but not while it is held or watching', () {
    ChaseCamera seen(void Function(ChaseCamera) set) {
      final cam = ChaseCamera();
      void step(int n) {
        for (var i = 0; i < n; i++) {
          cam.update(
              dt: 1 / 60,
              pos: V3(0, i * 0.25, 0.6),
              carYaw: 0,
              vel: const V3(0, 15, 0),
              forwardSpeed: 15,
              halfLength: 2.4,
              height: 1.4,
              groundZ: 0);
        }
      }

      step(30);
      set(cam);
      step(600);
      return cam;
    }

    expect(seen((c) => c.turn(1, 0)).yaw.abs(), lessThan(0.05));
    expect(
        seen((c) => c
          ..turn(1, 0)
          ..held = true).yaw,
        closeTo(1, 0.05));
    expect(seen((c) => c.watch(1)).yaw, closeTo(1, 1e-9));
    expect(seen((c) => c.zoomBy(3)).zoom, closeTo(3, 0.01));
    expect(seen((c) => c.turn(0, 9)).pitch, const ChaseCamSpec().steepest);
  });
}

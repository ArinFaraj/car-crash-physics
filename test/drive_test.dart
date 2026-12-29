import 'package:car_crash_physics/car_crash_physics.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  for (final model in cars) {
    test('$model accelerates, stops and corners like a road car', () {
      final m = TestDriver(data.car(model)!).runAll();
      printOnFailure('0-60 mph ${m.zeroSixty} s, top ${m.topSpeed * 3.6} km/h, 60-0 ${m.sixtyZero}, ${m.latG} g');
      expect(m.zeroSixty, inInclusiveRange(5, 14));
      expect(m.topSpeed * 3.6, inInclusiveRange(150, 260));
      expect(m.latG, inInclusiveRange(0.9, 1.6));
    });

    test('$model stands still on four wheels', () {
      final car = fresh(model);
      run(car, 1);
      expect(car.vel.len, lessThan(0.01));
      expect(car.wheels.every((w) => w.contact), isTrue);
    });
  }

  double front(Car car) => car.dataShares.entries.where((e) => e.key.geom.front).fold(0.0, (a, e) => a + e.value);

  test('drive goes to the axles the data names', () {
    expect(front(fresh('sedan')), near(0, 1e-6));
    expect(front(fresh('hatch')), near(1, 1e-6));
    expect(front(fresh('suv')), near(0.4, 1e-6));
  });

  test('a locked centre differential shares the handbrake with the front axle', () {
    double share(String model) {
      final car = rolling(model, 12)..input.handbrake = 1;
      run(car, 0.3);
      double force(bool front) => car.wheels.where((w) => w.geom.front == front).fold(0.0, (s, w) => s - w.last.fLong);
      return force(true) / (force(true) + force(false));
    }

    expect(share('suv'), inInclusiveRange(0.35, 0.65));
    expect(share('sedan'), lessThan(0.15));
  });

  test('a negative brake does nothing, a full one slows the car', () {
    double after(double brake) {
      final car = rolling('sedan', 8)..input.brake = brake;
      run(car, 1);
      return car.vel.len;
    }

    expect(after(-1), near(after(0)));
    expect(after(1), lessThan(after(0) - 1));
  });

  test('engine drag stays above the top engine speed', () {
    final engine = Engine(data.car('sedan')!)..zeroAboveMax = true;
    expect(engine.torque(engine.max * 1.05, 0), lessThan(0));
    expect(engine.torque(engine.max * 1.05, 1), lessThan(0));
  });

  test('the brakes stop the wheels in the air and the car lands on all four', () {
    final car = rolling('sedan', 20);
    car.pos = car.pos + const V3(0, 0, 3);
    car.input.brake = 1;
    run(car, 0.1);
    expect(car.wheels.every((w) => !w.contact && w.spin.abs() < 0.5), isTrue);
    car.input.brake = 0;
    run(car, 2);
    expect(car.wheels.every((w) => w.contact), isTrue);
  });

  test('the stick turns the car only while no wheel touches', () {
    double yaw(double height) {
      final car = rolling('sedan', 20);
      car.pos = car.pos + V3(0, 0, height);
      car.input.airX = 1;
      run(car, 0.1);
      return car.angVel.z.abs();
    }

    expect(yaw(4), greaterThan(0.02));
    expect(yaw(0), lessThan(0.005));
  });

  test('the player steers less at speed', () {
    double range(double speed) =>
        (PlayerDriver()..apply(rolling('sedan', speed), stick: 1, gas: 0, brake: 0, handbrake: false, dt: 1 / 60))
            .lastRange;

    expect(range(3), near(1));
    expect(range(20), lessThan(range(10)));
    expect(range(50), lessThan(range(20)));
  });

  group('bodies that overlap', () {
    CrashBody body() => CrashBody(V3.zero, V3.zero, 1 / 1000, (t) => t * (1 / 1000));
    const floor = Wall(V3.uz, 0);

    test('come apart without being thrown', () {
      final b = body();
      solveCrash(
          b,
          [
            for (final x in [-1.0, 1.0]) CrashContact(V3(x, 0, 0), floor, 0.1)
          ],
          step,
          0);
      expect(b.move.z, near(0.093, 1e-3));
      expect(b.vel.len, lessThan(0.05));
    });

    test('turn no faster than the limit on the way', () {
      final b = body();
      solveCrash(b, [CrashContact(const V3(1, 0, 0), floor, 0.3)], step, 0);
      expect(b.turn.len, lessThanOrEqualTo(25 * step + 1e-9));
    });
  });
}

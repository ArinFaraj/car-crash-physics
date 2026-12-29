import 'dart:math' as math;

import 'package:car_crash_physics/car_crash_physics.dart';
import 'package:test/test.dart';

import 'support.dart' show data;

void check(String name, double got, double want, [double tol = 1e-4]) => expect(got, closeTo(want, tol), reason: name);

void checkTrue(String name, bool ok) => expect(ok, isTrue, reason: name);

double sgn(double x) => x == 0 ? 0 : (x < 0 ? -1 : 1);

double hermite(List<double> xs, List<double> ys, double x) {
  final n = xs.length;
  var i = 0;
  while (i < n - 2 && xs[i + 1] < x) {
    i++;
  }
  final w = xs[i + 1] - xs[i];
  final p = i >= 2 ? i - 1 : i;
  final q = i + 2 < n ? i + 2 : i + 1;
  final m0 = (ys[i + 1] - ys[p]) / (xs[i + 1] - xs[p]);
  final m1 = (ys[q] - ys[i]) / (xs[q] - xs[i]);
  final t = (x.clamp(xs[i], xs[i + 1]) - xs[i]) / w;
  final t2 = t * t, t3 = t2 * t;
  return (2 * t3 - 3 * t2 + 1) * ys[i] +
      (t3 - 2 * t2 + t) * w * m0 +
      (-2 * t3 + 3 * t2) * ys[i + 1] +
      (t3 - t2) * w * m1;
}

double expectedRange(double u, SteerParams p) {
  if (u <= p.rangeMin) return 1;
  return p.rangeLow / (1 + ((1 / p.rangeAt) - 1) * (u - p.rangeMin) / (p.rangeMax - p.rangeMin));
}

void main() {
  final spec = data.car('sedan')!;
  final detail = spec.detail;
  const p = SteerParams.car;
  const dt = 1 / 60;

  test('pedal curve', () {
    for (final x in [0.0, 0.05, 0.1, 0.3, 0.5, 0.8, 0.9, 1.0]) {
      check('pedal $x', PlayerDriver.pedalCurve.at(x), hermite([0, 0.1, 0.8, 1], [0, 0.065, 0.8, 1], x), 2e-6);
    }
    check('pedal 0.1 anchor', PlayerDriver.pedalCurve.at(0.1), 0.065, 1e-6);
  });

  test('keyboard right from standstill, full press', () {
    {
      final car = Car(spec)
        ..settle()
        ..vel = V3.zero;
      final d = PlayerDriver(p);
      var cur = 0.0;
      var worst = 0.0;
      for (var i = 0; i < 90; i++) {
        d.apply(car, stick: 1, gas: 0, brake: 0, handbrake: false, dt: dt);
        final rate = p.rateStopped * detail.steerOutFwd * (p.verySlowMult + (1 - p.verySlowMult) * 0);
        final e = 1 - cur;
        final prop = math.max(0.1, math.min(1, e.abs()));
        cur += math.min(e, rate * prop * dt);
        worst = math.max(worst, (d.steer - cur).abs());
      }
      check('standstill ramp worst error over 90 frames', worst, 0, 5e-5);
    }
  });

  test('range and target at speed', () {
    for (final u in [3.0, 5.0, 10.0, 20.0, 30.0, 49.5, 60.0]) {
      final car = Car(spec)
        ..settle()
        ..vel = V3.zero;
      car.vel = car.forward * u;
      final d = PlayerDriver(p);
      d.apply(car, stick: 1, gas: 0, brake: 0, handbrake: false, dt: dt);
      check('range at $u m/s', d.lastRange, expectedRange(u, p), 2e-6);
      check('target at $u m/s', d.lastTarget, expectedRange(u, p), 2e-6);
    }
    check('range anchor 30 m/s', expectedRange(30, p), 0.28369, 2e-4);
  });

  test('reverse gives full range', () {
    {
      final car = Car(spec)
        ..settle()
        ..vel = V3.zero;
      car.vel = car.forward * -20.0;
      final d = PlayerDriver(p);
      d.apply(car, stick: 1, gas: 0, brake: 0, handbrake: false, dt: dt);
      check('range reversing at 20 m/s', d.lastRange, 1, 1e-6);
    }
  });

  test('rate window and multipliers', () {
    {
      for (final u in [0.0, 5.0, 10.0, 25.0, 40.0, 55.0]) {
        final car = Car(spec)
          ..settle()
          ..vel = V3.zero;
        car.vel = car.forward * u;
        final d = PlayerDriver(p);
        d.apply(car, stick: 1, gas: 0, brake: 0, handbrake: false, dt: dt);
        final t = math.max(0, math.min(30, u - 10)) / 30;
        var rate = t > 0 ? p.rateStopped + t * (p.rateMoving - p.rateStopped) : p.rateStopped;
        rate *= detail.steerOutFwd;
        if (detail.steersRear) rate *= p.rearMult;
        if (u <= p.slowThreshold) {
          final s = math.min(1, u / p.slowThreshold);
          rate *= p.verySlowMult + (1 - p.verySlowMult) * s;
        }
        check('rate at $u m/s', d.lastRate, rate, 2e-5);
      }
    }
  });

  test('release uses the back multiplier', () {
    {
      final car = Car(spec)
        ..settle()
        ..vel = V3.zero;
      final d = PlayerDriver(p);
      for (var i = 0; i < 120; i++) {
        d.apply(car, stick: 1, gas: 0, brake: 0, handbrake: false, dt: dt);
      }
      final held = d.steer;
      d.apply(car, stick: 0, gas: 0, brake: 0, handbrake: false, dt: dt);
      final back = detail.steerBackFwd < 0 ? p.backMult : detail.steerBackFwd;
      final rate = p.rateStopped * back * p.verySlowMult;
      final e = -held;
      final prop = math.max(0.1, math.min(1, e.abs()));
      check('release step', d.steer - held, -math.min(held, rate * prop * dt), 5e-5);
      check('release rate', d.lastRate, rate, 2e-5);
    }
  });

  test('stick polar window (pad)', () {
    {
      final car = Car(spec)
        ..settle()
        ..vel = V3.zero;
      for (final c in [
        (0.0, 1.0, 0.0),
        (1.0, 0.0, 1.0),
        (0.5, 0.0, math.pow(0.5, 1.2).toDouble()),
        (1.0, 0.2, 1.0),
        (0.0, -1.0, 0.0),
      ]) {
        final d = PlayerDriver(p);
        for (var i = 0; i < 400; i++) {
          d.apply(car, stick: c.$1, stickY: c.$2, gas: 0, brake: 0, handbrake: false, dt: dt);
        }
        final a = math.atan2(-c.$1, c.$2).abs();
        final w = c.$1 == 0
            ? 0.0
            : math.max(0.0, math.min(1.0, (a - (math.pi / 2 - 88 * math.pi / 180)) / (67 * math.pi / 180)));
        final mag = math.sqrt(c.$1 * c.$1 + c.$2 * c.$2);
        final want = math.min(1.0, w * sgn(c.$1) * math.pow(mag, 1.2).toDouble());
        check('pad stick x=${c.$1} y=${c.$2}', d.steer, want, 2e-3);
      }
    }
  });

  test('pad dead zones', () {
    {
      check('stick inside the radial zone', Pad.stick(0.17, 0.17).$1, 0, 0);
      check('stick just past on the diagonal', Pad.stick(0.2, 0.2).$1, 0.030964, 1e-6);
      check('stick half travel', Pad.stick(0.625, 0).$1, 0.5, 1e-6);
      check('stick full', Pad.stick(-1, 0).$1, -1, 1e-6);
      check('stick corner is clamped', Pad.stick(1, 1).$1, math.sqrt(0.5), 1e-6);
      check('trigger inside', Pad.trigger(0.039), 0, 0);
      check('trigger middle', Pad.trigger(0.5195), 0.5, 1e-6);
      check('trigger full', Pad.trigger(1), 1, 0);
    }
  });

  test('pedals', () {
    {
      final car = Car(spec)
        ..settle()
        ..vel = V3.zero;
      final d = PlayerDriver(p);
      for (var i = 0; i < 6; i++) {
        d.apply(car, stick: 0, gas: 0, brake: 1, handbrake: false, dt: dt);
      }
      check('standing brake at 100 ms: throttle', car.input.throttle, 0, 0);
      check('standing brake at 100 ms: brake', car.input.brake, -1, 1e-6);
      for (var i = 0; i < 18; i++) {
        d.apply(car, stick: 0, gas: 0, brake: 1, handbrake: false, dt: dt);
      }
      check('standing brake at 400 ms: throttle', car.input.throttle, -1, 1e-6);
      check('standing brake at 400 ms: brake', car.input.brake, 0, 0);
    }
    {
      final car = Car(spec)
        ..settle()
        ..vel = V3.zero;
      final d = PlayerDriver(p);
      car.vel = car.forward * 10.0;
      d.apply(car, stick: 0, gas: 0, brake: 0.5, handbrake: false, dt: dt);
      check('forward braking: brake', car.input.brake, PlayerDriver.pedalCurve.at(0.5), 1e-6);
      check('forward braking: throttle', car.input.throttle, 0, 0);
      d.apply(car, stick: 0, gas: 1, brake: 0.5, handbrake: false, dt: dt);
      check('gas and brake net', car.input.throttle, PlayerDriver.pedalCurve.at(1) - PlayerDriver.pedalCurve.at(0.5),
          1e-6);
    }
    {
      final car = Car(spec)
        ..settle()
        ..vel = V3.zero;
      car.gearbox
        ..current = Gearbox.reverseGear
        ..target = Gearbox.reverseGear;
      final d = PlayerDriver(p);
      car.vel = car.forward * -5.0;
      d.apply(car, stick: 0, gas: 1, brake: 0, handbrake: false, dt: dt);
      check('rolling back, gas first press: throttle', car.input.throttle, 0, 0);
      check('rolling back, gas first press: brake', car.input.brake, 1, 1e-6);
      car.vel = car.forward * -12.0;
      d.apply(car, stick: 0, gas: 1, brake: 0, handbrake: false, dt: dt);
      check('sliding back fast: brake', car.input.brake, 1, 1e-6);
    }
  });

  test('burnout: both curved pedals above 0.6', () {
    {
      final car = Car(spec)
        ..settle()
        ..vel = V3.zero;
      final d = PlayerDriver(p);
      d.apply(car, stick: 0, gas: 1, brake: 0.9, handbrake: false, dt: dt);
      checkTrue('burnout state', car.input.burnout);
      check('burnout throttle is the curved pedal', car.input.throttle, 1, 1e-6);
      check('burnout brake is the curved pedal', car.input.brake, PlayerDriver.pedalCurve.at(0.9), 1e-6);
      car.updateBurnoutFlags();
      checkTrue('driven rear wheels spin',
          car.wheels.where((w) => !w.geom.front).every((w) => w.burnoutSpin && !w.burnoutHold));
      checkTrue(
          'other wheels hold', car.wheels.where((w) => w.geom.front).every((w) => w.burnoutHold && !w.burnoutSpin));
      checkTrue('held wheels have no solver share',
          car.shaftShares(car.input.brake).entries.where((e) => e.key.geom.front).every((e) => e.value == 0));
      car.vel = car.forward * 6.0;
      car.updateBurnoutFlags();
      checkTrue('latched flags survive 4.5 m/s', car.wheels.any((w) => w.burnoutSpin));
      d.apply(car, stick: 0, gas: 1, brake: 0.3, handbrake: false, dt: dt);
      car.updateBurnoutFlags();
      checkTrue('released brake clears the flags',
          !car.input.burnout && car.wheels.every((w) => !w.burnoutSpin && !w.burnoutHold));
      d.apply(car, stick: 0, gas: 1, brake: 0.9, handbrake: false, dt: dt);
      car.updateBurnoutFlags();
      checkTrue('no engage at 6 m/s', car.wheels.every((w) => !w.burnoutSpin && !w.burnoutHold));
    }
  });

  test('reverse from rest, brake held', () {
    {
      final r = TestDriver(spec).reverseRun(seconds: 20);
      final at200 = r.samples.lastWhere((s) => s.time <= 0.2);
      check('no drive in the first 200 ms', at200.speed, 0, 0.02);
      checkTrue('gearbox engages reverse from the throttle sign', r.engaged && r.engagedAt > 0.2 && r.engagedAt < 1);
      checkTrue('throttle stays signed in reverse', r.samples.last.throttle == -1);
      checkTrue('steady reverse speed ${r.speed.toStringAsFixed(2)} m/s', r.steady && r.speed < -5);
    }
    {
      final car = Car(spec)..settle();
      final d = PlayerDriver(p);
      for (var i = 0; i < 300; i++) {
        d.apply(car, stick: 0, gas: 0, brake: 1, handbrake: false, dt: dt);
        car.step(dt / 2);
        car.step(dt / 2);
      }
      checkTrue('reversing after 5 s', car.gearbox.reverse && car.speed < -5);
      for (var i = 0; i < 600; i++) {
        d.apply(car, stick: 0, gas: 1, brake: 0, handbrake: false, dt: dt);
        car.step(dt / 2);
        car.step(dt / 2);
      }
      checkTrue('gas from reverse: forward gear and moving forward after 10 s',
          car.gearbox.current >= Gearbox.firstGear && car.speed > 5);
    }
  });
}

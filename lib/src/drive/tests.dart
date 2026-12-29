import 'tuning.dart';
import 'dart:math' as math;

import 'car.dart';
import 'data.dart';
import 'player.dart';
import 'vec.dart';

const double mph = 0.44704;
const double dt = 1 / 120;

class Measured {
  double topSpeed = 0, zeroTwenty = 0, zeroSixty = 0, sixtyZero = 0, turnRadius = 0, latG = 0, steerG = 0;
  int shifts = 0;
  final Map<int, double> topWithin = {};
  double distanceAtTop = 0;
  String notes = '';
}

class ReverseSample {
  final double time, speed, rpm, throttle;
  final int gear, target;
  const ReverseSample(this.time, this.speed, this.gear, this.target, this.rpm, this.throttle);
}

class ReverseRun {
  double engagedAt = -1;
  double speed = 0;
  double spread = 0;
  double rpm = 0;
  final samples = <ReverseSample>[];

  bool get engaged => engagedAt >= 0;
  bool get steady => engaged && speed < -0.5 && spread <= 0.05;
}

class TestDriver {
  final CarSpec spec;
  TestDriver(this.spec);

  Car fresh() => Car(spec)..settle();

  void accelRun(Measured m) {
    final car = fresh();
    car.input
      ..throttle = 1
      ..brake = 0
      ..handbrake = 0;
    var best = 0.0, bestAt = 0.0;
    while (car.time < 150) {
      car.step(dt);
      final v = car.speed;
      if (m.zeroTwenty == 0 && v >= 20 * mph) m.zeroTwenty = car.time;
      if (m.zeroSixty == 0 && v >= 60 * mph) m.zeroSixty = car.time;
      final dist = car.pos.y.abs() + car.pos.x.abs();
      for (final d in const [800, 1000, 1200, 1609, 2000]) {
        if (dist <= d && v > (m.topWithin[100000 + d] ?? 0)) m.topWithin[100000 + d] = v;
      }
      for (final w in const [20, 25, 30, 35, 40, 60, 90]) {
        if (car.time <= w && v > (m.topWithin[w] ?? 0)) m.topWithin[w] = v;
      }
      if (v > best + 0.01) {
        best = v;
        bestAt = car.time;
      }
      if (car.time - bestAt > 6) break;
      if (!car.pos.z.isFinite) {
        m.notes += 'diverged; ';
        break;
      }
    }
    m.topSpeed = best;
    m.shifts = car.gearbox.shifts;
  }

  void brakeRun(Measured m) {
    final car = fresh();
    car.input.throttle = 1;
    while (car.speed < 62 * mph && car.time < 60) {
      car.step(dt);
    }
    if (car.speed < 62 * mph) {
      m.notes += 'no 60 mph; ';
      return;
    }
    car.input.throttle = 0;
    while (car.speed > 60 * mph) {
      car.step(dt);
    }
    final start = car.pos;
    car.input.brake = 1;
    var t = 0.0;
    while (car.speed > 0.05 && t < 30) {
      car.step(dt);
      t += dt;
    }
    final d = car.pos - start;
    m.sixtyZero = math.sqrt(d.x * d.x + d.y * d.y);
  }

  double holdSpeed(Car car, double target, double integ) {
    final err = target - car.speed;
    final u = 0.25 * err + integ;
    car.input.throttle = clamp(u, 0, 1);
    car.input.brake = clamp(-u, 0, 1);
    return clamp(integ + 0.1 * err * dt, -0.5, 1);
  }

  void circleRadius(Measured m, {double targetSpeed = 6}) {
    final car = fresh();
    var integ = 0.0;
    car.input.steer = 1;
    final pts = <V3>[];
    var latSum = 0.0;
    var latN = 0;
    while (car.time < 25) {
      integ = holdSpeed(car, targetSpeed, integ);
      car.step(dt);
      if (car.time > 12) {
        pts.add(car.pos);
        final r = car.right;
        final flat = V3(r.x, r.y, 0);
        latSum +=
            (Tuning.v('latGHorizontal') > 0 && flat.len > 1e-6 ? car.lastAccel.dot(flat.norm) : car.lastAccel.dot(r))
                    .abs() /
                g;
        latN++;
      }
    }
    m.steerG = latN > 0 ? latSum / latN : 0;
    m.turnRadius = _fitRadius(pts);
  }

  void skidpad(Measured m) {
    final targetSpeed = Tuning.v('skidpadSpeed');
    final car = fresh();
    var integ = 0.0;
    car.input.steer = 0;
    while (car.time < 30 && car.speed < targetSpeed) {
      car.input.throttle = 1;
      car.step(dt);
    }
    var steer = 0.0;
    var best = 0.0;
    var window = <double>[];
    final t0 = car.time;
    while (car.time - t0 < 20) {
      steer = math.min(1, steer + 0.04 * dt);
      car.input.steer = steer;
      integ = holdSpeed(car, targetSpeed, integ);
      car.step(dt);
      final r = car.right;
      final flat = V3(r.x, r.y, 0);
      final lat = Tuning.v('latGHorizontal') > 0 && flat.len > 1e-6
          ? car.lastAccel.dot(flat.norm).abs() / g
          : car.lastAccel.dot(r).abs() / g;
      window.add(lat);
      if (window.length > 60) window.removeAt(0);
      final avg = window.reduce((a, b) => a + b) / window.length;
      if (window.length == 60 && avg > best) best = avg;
      if (car.speed < targetSpeed * 0.7) break;
      final stopRoll = Tuning.v('skidpadStopRollDeg');
      if (stopRoll > 0 && math.asin(clamp(car.right.z, -1, 1)).abs() / deg > stopRoll) break;
      if (Tuning.v('skidpadStopOnWheelLift') > 0 && car.time - t0 > 1 && car.wheels.any((w) => !w.contact)) break;
      if (car.up.z < (car.spec.bike != null ? 0.2 : 0.9)) {
        m.notes += 'rolled at ${best.toStringAsFixed(2)} g; ';
        break;
      }
    }
    m.latG = best;
  }

  void fullLockRamp(Measured m) {
    final car = fresh();
    var integ = 0.0;
    car.input.steer = 1;
    var target = Tuning.v('circleTestSpeed');
    final rate = Tuning.v('latRampRate');
    var best = 0.0;
    var reached = false;
    final window = <double>[];
    while (car.time < 60) {
      if (car.speed >= target) reached = true;
      if (reached) target += rate * dt;
      integ = holdSpeed(car, target, integ);
      car.step(dt);
      final r = car.right;
      final flat = V3(r.x, r.y, 0);
      final lat = flat.len > 1e-6 ? car.lastAccel.dot(flat.norm).abs() / g : 0.0;
      window.add(lat);
      if (window.length > 60) window.removeAt(0);
      final avg = window.reduce((a, b) => a + b) / window.length;
      if (window.length == 60 && avg > best) best = avg;
      if (reached && car.speed < target - 3) break;
      if (car.up.z < 0.9) {
        m.notes += 'rolled on the ramp; ';
        break;
      }
    }
    m.latG = best;
  }

  ReverseRun reverseRun({double seconds = 30, double frameHz = 60, double window = 5}) {
    final car = fresh();
    final driver = PlayerDriver();
    final r = ReverseRun();
    final frame = 1 / frameHz;
    final steps = (frame / dt).round();
    final tail = <double>[];
    while (car.time < seconds) {
      driver.apply(car, stick: 0, gas: 0, brake: 1, handbrake: false, dt: frame);
      for (var i = 0; i < steps; i++) {
        car.step(dt);
      }
      final gb = car.gearbox;
      if (r.engagedAt < 0 && gb.reverse) r.engagedAt = car.time;
      r.samples.add(ReverseSample(car.time, car.speed, gb.current, gb.target, car.engine.rpm, car.input.throttle));
      if (car.time > seconds - window) tail.add(car.speed);
    }
    if (tail.isNotEmpty) {
      final lo = tail.reduce(math.min), hi = tail.reduce(math.max);
      r.speed = tail.reduce((a, b) => a + b) / tail.length;
      r.spread = hi - lo;
    }
    r.rpm = car.engine.rpm;
    return r;
  }

  Measured runAll() {
    final m = Measured();
    accelRun(m);
    brakeRun(m);
    circleRadius(m, targetSpeed: Tuning.v('circleTestSpeed'));
    if (Tuning.v('latTest') == 1) {
      fullLockRamp(m);
    } else {
      skidpad(m);
    }
    return m;
  }

  static double _fitRadius(List<V3> pts) {
    if (pts.length < 10) return 0;
    var cx = 0.0, cy = 0.0;
    for (final p in pts) {
      cx += p.x;
      cy += p.y;
    }
    cx /= pts.length;
    cy /= pts.length;
    var r = 0.0;
    for (final p in pts) {
      r += math.sqrt((p.x - cx) * (p.x - cx) + (p.y - cy) * (p.y - cy));
    }
    return r / pts.length;
  }
}

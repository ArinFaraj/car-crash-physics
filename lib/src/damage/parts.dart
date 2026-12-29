import 'dart:math' as math;

const gravity = 9.8;

class HingeSpec {
  final String name;
  final double maxAngle;
  final double springK;
  final double damperC;
  final double friction;
  final double maxAccel;
  final double ajar;
  final bool lid;
  final double mass;
  final double length;
  final double air;

  const HingeSpec(this.name, this.maxAngle, this.springK, this.damperC, this.friction, this.maxAccel, this.ajar,
      this.lid, this.mass, this.length, this.air);

  HingeSpec weighing(double? kg) => kg == null || kg <= 0
      ? this
      : HingeSpec(name, maxAngle, springK, damperC, friction, maxAccel, ajar, lid, kg, length, air);

  static const door = HingeSpec('door', 72 * math.pi / 180, 60, 10, 0.05, 500, 0, false, 6, 1.1, -20);
  static const bonnet = HingeSpec('bonnet', 54 * math.pi / 180, 150, 20, 0.75, 1000, 0.03, true, 4, 1.2, 10);
  static const boot = HingeSpec('boot', 54 * math.pi / 180, 200, 20, 0.75, 15, 0.04, true, 5, 0.9, 0);

  static const looseK = 5.25, looseC = 0.25, looseFriction = 0.01;

  double get lever => length / 2;
  double get inertia => mass * length * length / 3;
}

class Hinge {
  final HingeSpec spec;
  final double side;
  double angle = 0;
  double rate = 0;
  bool latched = true;
  double maxRate = 0;
  double wear = 0;
  double target = 0;
  double gap = 0, _wait = 0;

  Hinge(this.spec, {this.side = 1});

  void open([double push = 0]) {
    if (!latched) return;
    latched = false;
    gap = math.max(gap, spec.ajar);
    _wait = 1;
    angle = math.max(angle, gap);
    rate = push;
  }

  // A weakened latch lets the door stand a little open.
  void crack(double by) {
    gap = math.max(gap, by);
    if (latched) angle = math.max(angle, gap);
  }

  // A lid gets its loose set as the car moves off, full at 3 m/s.
  (double, double, double) set(double speed) {
    if (!spec.lid) {
      return wear > 0
          ? (15 - 10 * wear, 2.5 - 1.5 * wear, 0.25 - 0.2 * wear)
          : (spec.springK, spec.damperC, spec.friction);
    }
    final w = 1 - math.min(speed.abs(), 3) / 3;
    double mix(double loose, double firm) => loose + (firm - loose) * w;
    return (
      mix(HingeSpec.looseK, spec.springK),
      mix(HingeSpec.looseC, spec.damperC),
      mix(HingeSpec.looseFriction, spec.friction)
    );
  }

  // In N m per m/s: the air shuts a door and lifts a bonnet, more the further it is open.
  double wind(double speed) {
    if (speed.abs() <= 0.1) return 0;
    final shut = 1 - (angle / spec.maxAngle).clamp(0.0, 1.0);
    return spec.air * speed * (1 - shut * shut);
  }

  // Once a second a door that swings shut fast enough may catch its latch again.
  void _catch(double Function() luck) {
    final range = spec.maxAngle - gap;
    final near = (angle - gap) / range < (spec.lid ? 0.02 : 0.09), fast = rate / range < -0.5;
    if (_wait > 0 || !near || !fast) return;
    _wait = 1;
    if (luck() >= 1 - wear / 1.1) return;
    latched = true;
    angle = gap;
    rate = target = 0;
  }

  void raise(double least) {
    if (latched || angle >= least) return;
    angle = math.min(least, spec.maxAngle);
    rate = 0;
  }

  void step(double dt,
      {required double along,
      required double across,
      double carYawAccel = 0,
      double speed = 0,
      double Function()? luck}) {
    if (latched) return;
    _wait = math.max(0, _wait - dt);
    final (k, c, friction) = set(speed);
    final aim = target.clamp(0, spec.maxAngle);
    final torque = spec.mass * spec.lever * (-across * side * math.cos(angle) - along * math.sin(angle));
    final outer = (torque + wind(speed)) / spec.inertia - carYawAccel;
    final hold = friction * gravity / spec.lever;
    final pull = outer + k * (aim - angle);
    if (rate == 0 && pull.abs() <= hold) return;
    final free = outer - hold * (rate == 0 ? pull.sign : rate.sign);
    final solved = (rate + (free + k * (aim - angle)) * dt) / (1 + c * dt + k * dt * dt);
    final drive = ((solved - rate) / dt - free).clamp(-spec.maxAccel, spec.maxAccel);
    final next = rate + (free + drive) * dt;
    rate = rate * next < 0 ? 0 : next;
    angle += rate * dt;
    if (luck != null) _catch(luck);
    if (latched) return;
    if (angle < gap) {
      angle = gap;
      rate = rate < -0.5 ? -rate * 0.1 : 0;
    } else if (angle > spec.maxAngle) {
      angle = spec.maxAngle;
      rate = 0;
    }
    maxRate = math.max(maxRate, rate.abs());
  }
}

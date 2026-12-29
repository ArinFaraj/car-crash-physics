import 'dart:math' as math;

import 'car.dart';
import 'curve.dart';

double _fma(double a, double b, double c) => f32(a * b + c);
double _sgn(double x) => x == 0 ? 0 : (x < 0 ? -1 : 1);
double _pow(double x, double e) => f32(math.pow(x, e).toDouble());
double _rad(double deg) => f32(f32(0.0174532924) * f32(deg));
double _unit(double x) => x < -1 ? -1 : (x > 1 ? 1 : x);

class Pad {
  static const stickInner = 0.25;
  static const triggerInner = 0.039;
  static const buttonDown = 0.5;

  static (double, double) stick(double x, double y) {
    final gx = f32(x), gy = f32(y);
    final m = f32(math.sqrt(f32(f32(gx * gx) + f32(gy * gy))));
    if (m < stickInner) return (0, 0);
    final s = math.max(0.0, math.min(1.0, f32(f32(m - stickInner) / f32(1 - stickInner))));
    return (f32(f32(gx * s) / m), f32(f32(gy * s) / m));
  }

  static double trigger(double v) {
    final x = f32(v), inner = f32(triggerInner);
    if (x >= 1) return 1;
    if (x.abs() <= inner) return 0;
    return f32(f32(x - _sgn(x) * inner) / f32(1 - inner));
  }
}

class SteerParams {
  final double exponent, rateStopped, rateMoving, slowThreshold, verySlowMult, backMult, rearMult, ease;
  final double windowMin, windowMax, rangeLow, rangeAt, rangeMin, rangeMax, flick;
  final double upperFull, lowerFull, upperZero, lowerZero;
  const SteerParams({
    this.exponent = 1.2,
    this.rateStopped = 6.2,
    this.rateMoving = 5.3,
    this.slowThreshold = 12,
    this.verySlowMult = 0.82,
    this.backMult = 1,
    this.rearMult = 0.2,
    this.ease = 1,
    this.windowMin = -1,
    this.windowMax = -1,
    this.rangeLow = 1,
    this.rangeAt = 0.182,
    this.rangeMin = 5,
    this.rangeMax = 49.5,
    this.flick = 0,
    this.upperFull = 21,
    this.lowerFull = -21,
    this.upperZero = 88,
    this.lowerZero = -88,
  });

  static const car = SteerParams();
  static const truck = SteerParams(exponent: 1, rangeMin: 6, rangeMax: 46, rangeAt: 0.19);
}

class PlayerDriver {
  static final DataCurve pedalCurve = DataCurve([0, 0.1, 0.8, 1], [0, 0.065, 0.8, 1], 2);
  static const stoppedSpeed = 0.5;
  static const slidingBackSpeed = -10.0;
  static const stoppedHoldMs = 201;
  static const burnoutPedal = 0.6;

  final SteerParams params;
  bool steerAssistEnabled = true;
  double _cur = 0;
  double _prevThrottle = 0;
  int _stopTimer = 0;
  double _time = 0;
  double lastRange = 1;
  double lastTarget = 0;
  double lastRate = 0;
  double lastThrottle = 0;
  double lastBrake = 0;

  PlayerDriver([this.params = SteerParams.car]);

  double get steer => -_cur;

  int get _nowMs => 1000 + (_time * 1000).floor();

  void apply(
    Car car, {
    required double stick,
    double stickY = 0,
    required double gas,
    required double brake,
    required bool handbrake,
    required double dt,
  }) {
    _time += dt;
    final u = f32(car.speed);
    _steer(car, f32(stick), f32(-stickY), u, f32(dt));
    _pedals(car, gas, brake, u);
    car.input.handbrake = handbrake ? 1 : 0;
  }

  double _stickToRaw(double gx, double gy) {
    final p = params;
    final vx = _unit(f32(-gx)), vy = _unit(f32(-gy));
    final mag = f32(math.sqrt(f32(f32(vx * vx) + f32(vy * vy))));
    final ang = mag > f32(1e-6) ? f32(math.atan2(vx, vy)) : 0.0;
    final a = ang.abs();
    final pi2 = f32(1.57079637);
    final uz = _rad(p.upperZero), lz = _rad(p.lowerZero), uf = _rad(p.upperFull), lf = _rad(p.lowerFull);
    final lo = f32(pi2 - uz);
    if (lo >= a || a >= f32(pi2 - lz)) return 0;
    final eps = f32(1e-6);
    double w;
    if (f32(pi2 - uf) >= a) {
      final d = f32(uz - uf);
      if (d >= eps) {
        w = f32(f32(a - lo) / d);
        w = w < 0 ? 0 : math.min(1.0, w);
      } else {
        w = 1;
      }
    } else {
      final dn = f32(pi2 - lf);
      if (a >= dn) {
        final d = f32(lf - lz);
        if (d >= eps) {
          final t = f32(f32(a - dn) / d);
          w = t < 0 ? 1 : (1 < t ? 0 : f32(1 - t));
        } else {
          w = 1;
        }
      } else {
        w = 1;
      }
    }
    final s = gx > 0 ? -1.0 : (gx == 0 ? 0.0 : 1.0);
    return f32(f32(w * s) * mag);
  }

  double _range(double u) {
    final p = params;
    final mn = f32(p.rangeMin);
    if (!(u > mn)) return 1;
    var k = f32(1 / f32(p.rangeAt));
    k = f32(k - 1);
    final d1 = f32(u - mn);
    final d2 = f32(f32(p.rangeMax) - mn);
    var x = f32(k * d1);
    x = f32(x / d2);
    x = f32(x + 1);
    return f32(f32(p.rangeLow) / x);
  }

  double _window(double u) {
    final p = params;
    final mn = p.windowMin < 0 ? 10.0 : f32(p.windowMin);
    final mx = p.windowMax < 0 ? 30.0 : f32(p.windowMax);
    final d = f32(u - mn);
    final c = d < 0 ? 0.0 : math.min(mx, d);
    return f32(c / mx);
  }

  double _rate(Car car, double u, double t, double target, double cur) {
    final p = params, detail = car.spec.detail;
    final stopped = p.rateStopped < 0 ? 10.0 : f32(p.rateStopped);
    final moving = p.rateMoving < 0 ? 5.0 : f32(p.rateMoving);
    double r;
    if (t > 1) {
      r = moving;
    } else if (t > 0) {
      r = _fma(f32(moving - stopped), t, stopped);
    } else {
      r = stopped;
    }
    final rev = u < 0 && u.abs() > 1;
    final back = f32(cur * target) < 0 || cur.abs() > target.abs();
    if (back) {
      final m = f32(rev ? detail.steerBackRev : detail.steerBackFwd);
      r = m < 0 ? f32(r * f32(p.backMult)) : f32(r * m);
    } else {
      r = f32(r * f32(rev ? detail.steerOutRev : detail.steerOutFwd));
      if (detail.steersRear) r = f32(r * f32(p.rearMult));
    }
    final au = u.abs();
    final thr = f32(p.slowThreshold);
    if (!(thr < au)) {
      final vs = f32(p.verySlowMult);
      double f;
      if (thr < f32(1e-6)) {
        f = thr <= au ? 1 : vs;
      } else {
        final s = math.min(1.0, f32(au / thr));
        f = _fma(f32(1 - vs), s, vs);
      }
      r = f32(f * r);
    }
    return r;
  }

  void _steer(Car car, double gx, double gy, double u, double dt) {
    final p = params;
    final raw = _stickToRaw(gx, gy);
    final curved = f32(_sgn(raw) * _pow(raw.abs(), f32(p.exponent)));
    final range = steerAssistEnabled ? _range(u) : 1.0;
    final target = f32(range * curved);
    final t = _window(u);
    final cur = _cur;
    final rate = _rate(car, u, t, target, cur);
    final e = f32(target - cur);
    var sf = 1.0;
    if (target != 0 && f32(cur * target) >= 0) {
      final x = math.min(1.0, f32(cur.abs() + f32(0.3)));
      final f = _fma(2, x, -1);
      var s = _fma(f32(0.714285731), f32(f * f), f32(0.285714298));
      if (f < 0) {
        s = f32(_fma(f32(1.05405414), x, f32(0.472972929)) * s);
      } else if (f > 0) {
        s = f32(_fma(0.5, f, 1) * s);
      }
      final a = math.min(1.0, t.abs());
      final mult = p.flick < 0 ? 1.0 : f32(1 - math.min(1.0, f32(p.flick)));
      sf = _fma(mult, f32(a * f32(s - 1)), 1);
    }
    final q = f32(e / range).abs();
    final prop = q < f32(0.1) ? f32(0.1) : math.min(1.0, q);
    final ae = e.abs();
    var step = f32(f32(f32(f32(_sgn(e) * rate) * sf) * prop) * dt);
    step = step < -ae ? -ae : math.min(ae, step);
    final next = f32(step + cur);
    final out = f32(f32(_sgn(next) * range) * _pow(f32(next / range).abs(), f32(p.ease)));
    final lim = math.max(range, 1.0);
    _cur = out < -lim ? -lim : (out > lim ? lim : out);
    lastRange = range;
    lastTarget = -target;
    lastRate = rate;
    car.input.steer = -_cur;
  }

  void _pedals(Car car, double gas, double brake, double u) {
    final accel = f32(pedalCurve.at(gas)), decel = f32(pedalCurve.at(brake));
    final n = f32(accel - decel);
    final now = _nowMs;
    double p, q;
    if (u.abs() < stoppedSpeed) {
      if (_stopTimer == 0) _stopTimer = now;
      if (n < 0 && now - _stopTimer < stoppedHoldMs) {
        p = 0;
        q = _unit(n);
      } else {
        p = _unit(n);
        q = 0;
      }
    } else {
      if (u >= 0) {
        if (n < 0) {
          p = 0;
          q = f32(-n);
        } else {
          p = n;
          q = 0;
        }
      } else if (n >= 0 && (_prevThrottle <= 0.5 || u <= slidingBackSpeed)) {
        p = 0;
        q = n;
      } else {
        p = n;
        q = 0;
      }
      _stopTimer = 0;
    }
    _prevThrottle = p;
    final burnout = accel > f32(burnoutPedal) && decel > f32(burnoutPedal);
    car.input.burnout = burnout;
    lastThrottle = car.input.throttle = burnout ? accel : p;
    lastBrake = car.input.brake = burnout ? decel : q;
  }
}

import 'dart:math' as math;
import 'dart:typed_data';

import 'vec.dart';

class ChaseCamSpec {
  final double fovDeg;
  final double framingA;
  final double framingHalfAngle;
  final double zoomIn, zoomOut, zoomRate;
  final double pivotFrac;
  final double orbitPitch;
  final double tilt;
  final double lowest, steepest;
  final double heave;
  final double shakeLo, shakeHi, shakeScaleLo, shakeScaleHi, shakeFade;
  final double vignetteLoMph, vignetteHiMph, vignetteAttack, vignetteRelease;
  final double extraFovDeg, extraFovLo, extraFovHi;

  const ChaseCamSpec({
    this.fovDeg = 50,
    this.framingA = 0.11,
    this.framingHalfAngle = 0.4475,
    this.zoomIn = 0.3,
    this.zoomOut = 9,
    this.zoomRate = 14,
    this.pivotFrac = 0.78,
    this.orbitPitch = 0.16,
    this.tilt = 0.04,
    this.lowest = -0.08,
    this.steepest = 1.5,
    this.heave = 9,
    this.shakeLo = 5,
    this.shakeHi = 70,
    this.shakeScaleLo = 0.2,
    this.shakeScaleHi = 0.8,
    this.shakeFade = 1,
    this.vignetteLoMph = 15,
    this.vignetteHiMph = 70,
    this.vignetteAttack = 0.08,
    this.vignetteRelease = 0.25,
    this.extraFovDeg = 8,
    this.extraFovLo = 20,
    this.extraFovHi = 60,
  });

  double boom(double halfLength, double height) {
    final angle = math.min(math.pi / 2, framingHalfAngle * (1 - 2 * framingA));
    return halfLength / math.tan(angle) + height;
  }
}

double _wrap(double a) {
  while (a > math.pi) {
    a -= 2 * math.pi;
  }
  while (a < -math.pi) {
    a += 2 * math.pi;
  }
  return a;
}

final Float32List _f32 = Float32List(1);

double _single(double v) {
  _f32[0] = v;
  return _f32[0];
}

class AngleSpring {
  double x = 0, v = 0;

  void reset(double value) {
    x = value;
    v = 0;
  }

  void update(double dt, double target, double stiffness, double zeta) {
    if (dt <= 0) return;
    final c = _wrap(x - target);
    final tol = 1e-6 * math.max(1, math.max(x.abs(), target.abs()));
    if (c.abs() <= tol && v.abs() < 1e-6) {
      x = target;
      return;
    }
    final k = _single(stiffness);
    if (k < 1e-6) {
      reset(target);
      return;
    }
    final a = _single(_single(zeta) * _single(math.sqrt(k)));
    final disc = _single(k - a * a);
    if (disc >= 1e-6) {
      final wd = math.sqrt(disc);
      final e = math.exp(-a * dt), cs = math.cos(wd * dt), sn = math.sin(wd * dt);
      final b = (v + c * a) / wd;
      x = _wrap(target + e * (c * cs + b * sn));
      v = e * (v * cs - (c * wd + b * a) * sn);
    } else {
      final r = math.sqrt(math.max(0, a * a - k)) - a;
      final e = math.exp(r * dt);
      x = _wrap(target + c * e);
      v = c * r * e;
    }
  }
}

class HeadingSource {
  final AngleSpring spring = AngleSpring();
  bool _init = false;

  void reset() => _init = false;

  double update(double dt, V3 vel, double carYaw, double forwardSpeed) {
    var want = carYaw;
    final speed = math.sqrt(vel.x * vel.x + vel.y * vel.y);
    if (speed > 0.1 && forwardSpeed > 0) {
      final slip = _wrap(math.atan2(vel.x, vel.y) - carYaw);
      final w = clamp((slip.abs() - 0.1) / (0.4 - 0.1), 0, 1);
      want = _wrap(carYaw + slip * (1 - w));
    }
    if (!_init) {
      spring.reset(want);
      _init = true;
    } else {
      spring.update(dt, want, 100, 1);
    }
    return spring.x;
  }
}

double _curve(double v, List<(double, double)> keys) {
  if (v <= keys.first.$1) return keys.first.$2;
  for (var i = 1; i < keys.length; i++) {
    final (x1, y1) = keys[i];
    if (v <= x1) {
      final (x0, y0) = keys[i - 1];
      return lerp(y0, y1, (v - x0) / (x1 - x0));
    }
  }
  return keys.last.$2;
}

class PullAround {
  static const gainBySpeed = [(0.2, 0.0), (1.0, 1.0)];
  static const gainByAngle = [(0.0, 0.5), (0.52, 1.0), (2.094, 1.0), (3.12, 0.9)];
  static const stiffnessBySpeed = [(0.5, 20.0), (3.5, 80.0)];

  final AngleSpring spring = AngleSpring();
  double suppression = 0;
  double releaseAt = double.negativeInfinity;
  double t = 0;

  void reset() {
    suppression = 0;
    releaseAt = double.negativeInfinity;
  }

  double update(double dt, double current, double target, double speed, bool looking) {
    t += dt;
    final strength = lerp(1, 0.71, clamp((speed - 8) / 32, 0, 1));
    if (looking) {
      suppression = strength;
      releaseAt = t + lerp(1.8, 4.4, clamp(_wrap(current - target).abs() / 2, 0, 1));
    } else if (t < releaseAt) {
      suppression = 1;
    } else {
      final duration = lerp(2, 1, clamp((speed - 8) / 32, 0, 1));
      suppression = strength * (1 - clamp((t - releaseAt) / duration, 0, 1));
    }
    if (suppression >= 0.999999) {
      spring.reset(current);
      return current;
    }
    final error = _wrap(target - current);
    final gain = (1 - suppression) * _curve(speed, gainBySpeed) * _curve(error.abs(), gainByAngle);
    spring.x = current;
    spring.update(dt, _wrap(current + error * gain), _curve(speed, stiffnessBySpeed), 1);
    return spring.x;
  }
}

class Oscillator {
  final double amplitude, frequency, offset;
  final double phase;
  Oscillator(this.amplitude, this.frequency, this.offset, math.Random rnd) : phase = rnd.nextDouble() * 2 * math.pi;
  double at(double t) => offset + amplitude * math.sin(2 * math.pi * frequency * t + phase);
}

/// Follows the car from behind. [turn] and [zoomBy] move it, and it swings back behind the car once that is over and
/// the car drives.
class ChaseCamera {
  final ChaseCamSpec spec;
  final math.Random _rnd = math.Random(7);
  late final Oscillator bob = Oscillator(0.015, 1.2, -0.015, _rnd);
  late final Oscillator buzz = Oscillator(0.012, 5, 0, _rnd);
  late final Oscillator drift = Oscillator(0.0111, 0.043, 0, _rnd);
  final HeadingSource source = HeadingSource();
  final PullAround pull = PullAround();

  double yaw = 0;
  late double pitch = spec.orbitPitch;
  bool _init = false;
  double zoom = 1, _wanted = 1;
  double _turned = 0;

  /// A finger or a mouse button is down, so the camera stays where it is put.
  bool held = false;

  /// Keeps its direction whatever the car does, to look at a crash from the side.
  bool watching = false;
  double shakeEnv = 0;
  double vignette = 0;
  double time = 0;

  V3 eye = V3.zero;
  V3 pivot = V3.zero;
  V3 target = V3.zero;
  double fov = 50;
  double roll = 0;
  double shakePitch = 0, shakeYaw = 0;
  double boomLength = 0;

  ChaseCamera([this.spec = const ChaseCamSpec()]);

  void reset() {
    _init = false;
    watching = false;
    source.reset();
    pull.reset();
  }

  void turn(double yaw, double pitch) {
    _turned += yaw;
    this.pitch = clamp(this.pitch + pitch, spec.lowest, spec.steepest);
  }

  void zoomBy(double factor) => _wanted = clamp(_wanted * factor, spec.zoomIn, spec.zoomOut);

  /// Looks at the car along [yaw] until the car is driven again.
  void watch(double yaw) {
    this.yaw = _wrap(yaw);
    watching = _init = true;
  }

  /// Puts the camera at once where it would be in the end.
  void put({double? yaw, double? pitch, double? zoom}) {
    if (yaw != null) watch(yaw);
    this.pitch = pitch ?? this.pitch;
    this.zoom = _wanted = zoom ?? _wanted;
  }

  void update({
    required double dt,
    required V3 pos,
    required double carYaw,
    required V3 vel,
    required double forwardSpeed,
    required double halfLength,
    required double height,
    required double groundZ,
  }) {
    time += dt;
    final planar = math.sqrt(vel.x * vel.x + vel.y * vel.y);
    final heading = source.update(dt, vel, carYaw, forwardSpeed);
    final low = groundZ + spec.pivotFrac * height;
    if (!_init) yaw = heading;
    final jumped = V3(pos.x - pivot.x, pos.y - pivot.y, 0).len > 5;
    pivot = V3(pos.x, pos.y, jumped ? low : pivot.z + (low - pivot.z) * (1 - math.exp(-spec.heave * dt)));
    _init = true;
    final moved = held || _turned != 0;
    yaw = _wrap(yaw + _turned);
    _turned = 0;
    final pulled = pull.update(dt, yaw, heading, planar, moved);
    if (!watching && !held) yaw = pulled;

    zoom *= math.pow(_wanted / zoom, 1 - math.exp(-spec.zoomRate * dt));

    final speedT = clamp((forwardSpeed - spec.shakeLo) / (spec.shakeHi - spec.shakeLo), 0, 1);
    final eased = 0.5 - 0.5 * math.cos(math.pi * speedT);
    final wantShake = forwardSpeed > spec.shakeLo ? 1.0 : 0.0;
    final step = dt / spec.shakeFade;
    shakeEnv = wantShake > shakeEnv ? math.min(1, shakeEnv + step) : math.max(0, shakeEnv - step);
    final envEase = 0.5 - 0.5 * math.cos(math.pi * shakeEnv);
    final amp = envEase * lerp(spec.shakeScaleLo, spec.shakeScaleHi, eased);
    shakePitch = amp * bob.at(time);
    roll = amp * buzz.at(time);
    shakeYaw = amp * drift.at(time);

    final mph = planar * 2.23694;
    final vt = clamp((mph - spec.vignetteLoMph) / (spec.vignetteHiMph - spec.vignetteLoMph), 0, 1);
    final tau = vt > vignette ? spec.vignetteAttack : spec.vignetteRelease;
    vignette += (vt - vignette) * (1 - math.exp(-dt / tau));

    fov =
        spec.fovDeg + spec.extraFovDeg * clamp((planar - spec.extraFovLo) / (spec.extraFovHi - spec.extraFovLo), 0, 1);

    boomLength = spec.boom(halfLength, height) * zoom;
    final back = V3(math.sin(yaw) * math.cos(pitch), math.cos(yaw) * math.cos(pitch), -math.sin(pitch));
    eye = pivot - back * boomLength;
    final lookPitch = -(pitch + spec.tilt) + shakePitch, lookYaw = yaw + shakeYaw;
    final fwd =
        V3(math.sin(lookYaw) * math.cos(lookPitch), math.cos(lookYaw) * math.cos(lookPitch), math.sin(lookPitch));
    target = eye + fwd * 10;
  }
}

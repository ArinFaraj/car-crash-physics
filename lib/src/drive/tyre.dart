import 'dart:math' as math;

import 'tuning.dart';
import 'data.dart';
import 'vec.dart';

class TyreResult {
  final double fLong, fLat, mu, slipRatio, slipLat, x, xp;
  const TyreResult(this.fLong, this.fLat, this.mu, this.slipRatio, this.slipLat, this.x, this.xp);
  static const none = TyreResult(0, 0, 0, 0, 0, 0, 0);
}

class TyreModel {
  final TyreSpec spec;
  final double peakMu, slideMu;
  final double gripScale;
  final double tanPeak, tanLimit;
  final double surfacePeak, surfaceSlide, rolling;

  TyreModel(this.spec, this.peakMu, this.slideMu, {this.gripScale = 1})
      : tanPeak = math.min(10, math.tan(spec.road.peakAngleDeg * deg)),
        tanLimit = math.min(10, math.tan(spec.road.limitAngleDeg * deg)),
        surfacePeak = surfaceMult(onRoadHighGripStatic, spec.roadLoss),
        surfaceSlide = surfaceMult(onRoadHighGripSliding, spec.roadLoss),
        rolling = Tuning.v('surfaceGrip') > 0
            ? math.max(0.0, lerp(onRoadHighGripRolling.$1, onRoadHighGripRolling.$2, spec.roadRollGain))
            : 0.0;

  static const onRoadHighGripStatic = (1.0, 0.90);
  static const onRoadHighGripSliding = (1.0, 0.90);
  static const onRoadHighGripRolling = (0.01, 0.05);

  static double surfaceMult((double, double) suitUnsuit, double loss) =>
      Tuning.v('surfaceGrip') > 0 ? clamp(lerp(suitUnsuit.$1, suitUnsuit.$2, loss), 0.01, 1) : 1.0;

  static double ellipse(double a, double b, double cosT, double sinT) {
    final d = math.sqrt((b * cosT) * (b * cosT) + (a * sinT) * (a * sinT));
    return d > 1e-12 ? a * b / d : math.max(a, b);
  }

  static double curve(double x, double xp, double p, double s) {
    double mu;
    if (x < xp) {
      final t = x / xp - 1;
      mu = p * (1 - t * t);
    } else if (x <= 1) {
      mu = p - (p - s) * smoothstep((x - xp) / (1 - xp));
    } else {
      mu = s;
    }
    return math.max(mu, s * smoothstep(x));
  }

  double peakLongMu({double health = 1, bool burst = false}) {
    final d = burst
        ? Tuning.v('tyreDamageX') * spec.burstReduction
        : (1 - health) * Tuning.v('tyreDamageX') * spec.punctureReduction;
    final damageGrip = math.max(0.0, 1 - d * spec.damageCScale);
    return peakMu * surfacePeak * gripScale * damageGrip * spec.road.longMult;
  }

  TyreResult force({
    required double fz,
    required double fzRef,
    required double vLong,
    required double vLat,
    required double surfaceSpeed,
    double latFactor = 1,
    double longFactor = 1,
    double health = 1,
    bool burst = false,
    bool readSlip = false,
  }) {
    if (fz <= 0) return TyreResult.none;
    final b = spec.road;

    double slipRatio, slipLat, slipUsed;
    if (readSlip) {
      final side = surfaceSpeed < 0 ? -1.0 : 1.0;
      final ws = surfaceSpeed * side, vl = vLong * side;
      slipRatio = side * clamp((ws - vl) / math.max(0.3, vl), -10, 10);
      final den = math.max(ws, vl);
      slipLat = den <= 1.19e-7 ? -sgn(vLat) : clamp(-vLat / den, -10, 10);
      slipUsed = clamp(slipRatio, -1, 1);
    } else {
      final floor = Tuning.v('lowSpeedSlipFloor');
      slipRatio = clamp((surfaceSpeed - vLong) / math.max(0.3, vLong.abs()), -10, 10);
      slipLat = clamp(-vLat / math.max(floor, math.max(surfaceSpeed.abs(), vLong.abs())), -10, 10);
      slipUsed = slipRatio;
    }
    if (spec.tractionStiffnessSpeedMult > 0) {
      slipLat *= 1 + math.min(spec.tractionStiffnessSpeedCap, spec.tractionStiffnessSpeedMult * surfaceSpeed.abs());
    }

    final mag = math.sqrt(slipUsed * slipUsed + slipLat * slipLat);
    if (mag < 1e-9) {
      return TyreResult(0, 0, 0, slipRatio, slipLat, 0, 0);
    }

    final load = fzRef > 0 ? fz / fzRef : 1.0;
    final damageShape = burst ? 0.5 : 1 + 0.4 * (1 - health) * spec.damageShapeVarianceScale;
    final shape = damageShape * (1 + spec.loadShapeVarianceScale * (0.2 * load - 0.2));
    final damageX = Tuning.v('tyreDamageX');
    final d = burst ? damageX * spec.burstReduction : (1 - health) * damageX * spec.punctureReduction;
    final damageGrip = math.max(0.0, 1 - d * spec.damageCScale);

    final cosT = slipUsed.abs() / mag;
    final sinT = slipLat.abs() / mag;
    final limitR = math.max(0.001, b.limitRatio * shape);
    final limitA = math.max(0.001, tanLimit * shape);
    final peakR = math.min(b.peakRatio * shape, 0.99 * limitR);
    final peakA = math.min(tanPeak * shape, 0.99 * limitA);

    final limit = ellipse(limitR, limitA, cosT, sinT);
    final peak = ellipse(peakR, peakA, cosT, sinT);

    var p = peakMu * surfacePeak * gripScale * damageGrip;
    var s = slideMu * surfaceSlide * gripScale * damageGrip;
    if (load > 1 && spec.loadSensitivity > 0) {
      var f = 1 + spec.loadSensitivity * (1 - load);
      final gRef = math.max(1.0, math.min(p, s));
      if (gRef * load * f < gRef) f = 1 / load;
      p *= f;
      s *= f;
    }
    final pE = ellipse(p * b.longMult, p * b.latMult, cosT, sinT);
    final sE = ellipse(s * b.longMult, s * b.latMult, cosT, sinT);

    final x = math.min(mag / limit, 1.0);
    final xp = peak / limit;
    final mu = curve(x, xp, pE, sE);
    final f = fz * mu;
    return TyreResult(
      f * (slipUsed / mag) * longFactor,
      f * (slipLat / mag) * latFactor,
      mu,
      slipRatio,
      slipLat,
      x,
      xp,
    );
  }
}

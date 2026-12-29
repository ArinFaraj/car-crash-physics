import 'bound16.dart' show f32;
import 'dent.dart' show fma32;

class TrackedPart {
  final double damage;
  final double max;
  final double deadDamage;
  const TrackedPart(this.damage, this.max, [this.deadDamage = -1]);
}

double _ratio(double v) => v < 0 ? 0.0 : (v > 1 ? 1.0 : v);

// Remaining health of one tracker.
double partHealth(double damage, double max) {
  final d = f32(damage / max);
  return f32(f32(d < 0 ? 1.0 : 1 - (d <= 1 ? d : 1.0)) * max);
}

double bodyHealth(double level) {
  final f = f32(1 - f32(level));
  if (f > 1) return 1000;
  return f < 0 ? 0 : f32(f * 1000);
}

double bodyDamageFraction(double level, {double override = 0}) {
  final x = fma32(bodyHealth(level), f32(-0.001), 1);
  final o = f32(override);
  return o > x ? o : x;
}

double engineCondition(List<TrackedPart> parts, {bool useDeadLevel = true, double override = 0}) {
  var dead = 0.0, damage = 0.0;
  for (final q in parts) {
    final inv = f32(1 / q.max);
    dead = fma32(inv, f32(q.deadDamage), dead);
    damage = f32(damage + _ratio(f32(inv * f32(q.damage))));
  }
  final n = (parts.isEmpty ? 1 : parts.length).toDouble();
  var b = f32(damage / n);
  if (useDeadLevel) {
    final a = f32(dead / n);
    b = f32((b < a ? b : a) / a);
  }
  var h = fma32(-b, 1000, 1000);
  if (b > 1 || b < 0) h = b < 0 ? 1000.0 : 0.0;
  final cap = fma32(-f32(override), 1000, 1000);
  return cap < h ? cap : h;
}

double engineDamageFraction(List<TrackedPart> parts, {bool useDeadLevel = true, double override = 0}) =>
    fma32(engineCondition(parts, useDeadLevel: useDeadLevel, override: override), f32(-0.001), 1);

double engineHealth(List<TrackedPart> parts) {
  var dead = 0.0, damage = 0.0;
  for (final q in parts) {
    damage = f32(damage + _ratio(f32(f32(q.damage) / q.max)));
    dead = f32(dead + f32(f32(q.deadDamage) / q.max));
  }
  final inv = f32(1 / parts.length);
  final a = f32(dead * inv);
  final b = f32(damage * inv);
  if (b >= a) {
    final f = f32(f32(f32(a / f32(1 - a)) - b) + 1);
    return f < 0 ? -4000.0 : fma32(f > 1 ? 1.0 : f, 4000, -4000);
  }
  final r = f32(b / a);
  return r < 0 ? 1000.0 : fma32(-(r > 1 ? 1.0 : r), 1000, 1000);
}

class WheelCondition {
  final double bent;
  final double suspensionDamage;
  final double suspensionMax;
  final bool counts;
  const WheelCondition(this.bent, this.suspensionDamage, this.suspensionMax, {this.counts = true});
}

double wheelDamageFraction(Iterable<WheelCondition> wheels, {bool flagOnly = false}) {
  var bent = 0.0, health = 1000.0;
  for (final w in wheels) {
    if (flagOnly && !w.counts) continue;
    final x = f32(w.bent);
    bent = bent > x ? bent : x;
    final h = partHealth(w.suspensionDamage, w.suspensionMax);
    health = h < health ? h : health;
  }
  final worn = fma32(health, f32(-0.001), 1);
  return bent > worn ? bent : worn;
}

double engineCoolingFactor(double health, {bool flag = false, double base = 0.2}) {
  if (flag) return 0;
  final b = f32(base);
  return health < 400 ? f32(b * 0.5) : b;
}

// The engine effect strength, a ramp from 0 at 200 health to 1 at 0 while flag holds, else 1.
double engineEffectStrength(double health, {bool flag = false}) =>
    flag ? _ratio(f32(f32(f32(health) - 200) / -200)) : 1.0;

// Engine audio takes its damaged branch below 400.
bool engineAudioDamaged(double health) => health < 400;

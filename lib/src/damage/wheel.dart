import 'dart:math' as math;

import 'bound16.dart' show f32;
import 'cage.dart';
import 'dent.dart';
import 'glass.dart';
import 'mount.dart';

final double _pi = f32(math.pi);
final double _twoPi = f32(2 * math.pi);
final double _invTwoPi = f32(1 / (2 * math.pi));
final double _halfPi = f32(math.pi / 2);

double _clamp01(double v) => v < 0 ? 0 : math.min(1.0, v);

double _least(double a, double b) => a < b ? a : b;

double _unit32(double v) => v < 0 ? 0.0 : _least(1.0, v);

// Squared speed of the body velocity, (x^2 + y^2) + z^2 in single precision.
double bodySpeed2(double x, double y, double z) {
  final fx = f32(x), fy = f32(y), fz = f32(z);
  return f32(f32(f32(fx * fx) + f32(fy * fy)) + f32(fz * fz));
}

class WheelHub {
  final String name;
  final double x, y, z, radius, width;
  final bool front, right;
  const WheelHub(this.name, this.x, this.y, this.z, this.radius, this.width, this.front, this.right);
}

class WheelEvent {
  final bool crossed;
  final bool contact;
  final bool other;
  final bool bend;
  final double bendAmount;
  final double effectAmount;
  const WheelEvent(this.crossed, this.contact, this.other, this.bend, this.bendAmount, this.effectAmount);
}

// [a] is the damage after the hit, [b] before it, [x0] the damage at which the wheel comes off.
WheelEvent buildWheelEvent(double a, double b, double x0,
    {required bool contact, required bool other, bool special = false}) {
  final fa = f32(a), fb = f32(b), fx = f32(x0);
  final q = f32(f32(fa * -2.0) / fx);
  final effect = f32(_unit32(f32(f32(-0.6) - q)) * (special ? f32(0.1) : 1.0));
  final bendAmount = _unit32(f32(f32(-0.4) - q));
  final bend = fb < fa && (0 < effect || 0 < bendAmount);
  final crossed = fa >= fx && fx > fb;
  return WheelEvent(crossed, contact, other, bend, bendAmount, effect);
}

enum WheelSource { blast, crash, other }

double wheelAmountModifier(double amount,
    {required double max,
    required double current,
    WheelSource source = WheelSource.blast,
    bool wheelCapExempt = false,
    bool wheelImmune = false,
    bool containerImmune = false,
    double? vehicleSourceFraction,
    bool special = false,
    bool nearlyImmune = false}) {
  if (wheelImmune || containerImmune) return 0.0;
  var a = amount;
  if (source != WheelSource.blast && !(source == WheelSource.crash && wheelCapExempt)) {
    final room = f32(max * f32(0.9)) - current;
    a = math.min(a, room < 0 ? 0.0 : room);
  }
  if (vehicleSourceFraction != null) {
    final v = max * vehicleSourceFraction - current;
    a = v < 0 ? 0.0 : v;
  } else if (special) {
    a = a * f32(0.1);
  }
  if (nearlyImmune) a = a * f32(0.01);
  return a;
}

// Amount modifier of the tyre tracker for a collision source.
double tyreAmountModifier(double amount,
    {required double value,
    required double burstLevel,
    required double punctureLevel,
    double capLevel = double.infinity,
    bool halve = false,
    bool capped = false,
    bool containerNoTyre = false,
    bool tyreNoDamage = false,
    bool burstCrossAllowed = false,
    bool punctureCrossAllowed = false}) {
  var a = amount;
  if (halve) a = a * f32(0.5);
  if (capped) a = math.max(0.0, math.min(capLevel - value, a));
  if (containerNoTyre || tyreNoDamage) return 0.0;
  final next = value + a;
  if ((!burstCrossAllowed && value < burstLevel && burstLevel <= next) ||
      (!punctureCrossAllowed && value < punctureLevel && punctureLevel <= next && next < burstLevel)) {
    return 0.0;
  }
  return a;
}

// The event magnitude is the square of the sum of the positive amounts times 0.2.
double wheelHitMagnitude(Iterable<double> amounts) {
  var sum = 0.0;
  for (final a in amounts) {
    sum = f32(math.max(a, 0.0) * f32(0.2) + sum);
  }
  return f32(sum * sum);
}

bool wheelContactFlag(List<double> recordAmounts) => recordAmounts.isNotEmpty && 0.0 < recordAmounts.last;

bool wheelOtherFlag(
    {required bool hasRecords,
    bool recordFlag = false,
    bool exempt = false,
    bool causerIsVehicle = false,
    bool selfHarm = false}) {
  if (!hasRecords) return true;
  final spared = recordFlag && exempt;
  final differs = !causerIsVehicle;
  if (differs || spared) return !spared;
  return selfHarm;
}

bool hasRoom(int used, int capacity) => used != capacity;

bool wheelBreakShortcut(double chance, Mwc rng, {required bool budgetOk, bool forced = false}) {
  final draw = (rng.nextBits() & 0x7fff) * f32(3.051851e-05);
  return (chance != 0.0 && !budgetOk) || forced || draw < chance;
}

class WheelFrame {
  final List<double> stretch;
  final double yawDegrees;
  const WheelFrame(this.stretch, this.yawDegrees);
}

bool mountBent(WheelFrame f, {bool flagged = false, double scale = 1.0}) {
  final k = (flagged ? f32(0.4) : f32(0.2)) * scale;
  final thr = k * k;
  final d0 = f.stretch[0], d1 = f.stretch[1];
  if (d0 * d0 + d1 * d1 < thr || d1.abs() <= f32(0.05)) return false;
  return f.yawDegrees.abs() > 15.0 || d0.abs() > f32(0.05);
}

class WheelHit {
  final bool broke;
  final bool bent;
  final double strength;
  const WheelHit(this.broke, this.bent, this.strength);
}

class Wheel {
  final WheelHub hub;
  double bent = 0;
  double wobbleAmount = 0;
  double phase1 = 0;
  double phase2 = 0;
  double rate = 0.5;
  double staticCamber = 0;
  double seed;
  double spin = 0;
  double spinBefore = 0;
  double amount = 0;
  bool detached = false;
  int cell = -1;
  MountBinding? mount;
  final dent = WheelDent();

  Wheel(this.hub, this.seed);

  // Camber rotation per unit of bent amount is 0.12 rad.
  void setBent(double v) => bent = _clamp01(v);

  double get camber => staticCamber + 0.12 * bent;

  WheelHit hit(WheelEvent e, Mwc rng,
      {required double carSpeed2,
      double magnitude = 0,
      double? cosine,
      bool containerNoBreak = false,
      bool summaryValid = true,
      List<double?> dentDistances = const [],
      double dentRadius = 0,
      bool wide = false}) {
    var strength = 0.0;
    if (summaryValid) {
      var s = magnitude;
      if (cosine != null) s = f32(fma32(f32(math.min(1.0, cosine.abs())), f32(1.9), f32(0.1)) * s);
      final scale = f32((rng.nextBits() & 0x7fff) * f32(-9.155553e-06) + f32(1.15));
      strength = _clamp01(f32(scale * s));
      dent.hit(dentDistances, dentRadius, strength, rng, wide: wide);
    }
    if (e.crossed && e.contact && !containerNoBreak && e.other) {
      wheelBreakShortcut(0.0, rng, budgetOk: true);
      detached = true;
      return WheelHit(true, false, strength);
    }
    if (e.bend) {
      setBent(e.effectAmount);
      wobbleAmount = _clamp01(e.bendAmount);
      if (225.0 < carSpeed2 && _pi < phase1) phase1 = _halfPi;
      rate = 0.5;
      return WheelHit(false, true, strength);
    }
    return WheelHit(false, false, strength);
  }

  void setSpin(double v) {
    final f = f32(v);
    if (!f.isFinite) {
      spin = 0;
      spinBefore = 0;
      return;
    }
    spinBefore = spin;
    spin = f.abs() > 1000 ? (f < -1000 ? -1000.0 : _least(1000.0, f)) : f;
  }

  // There is no dt in the step.
  void relaxSpin(double vForward, double radius) {
    final v = f32(vForward);
    final d = f32(f32(v / f32(radius)) - spin);
    final t = fma32(f32(0.067114092), v, f32(-0.0067114094));
    final k = t < 0 ? f32(0.75) : fma32(f32(-0.65), _least(1.0, t), f32(0.75));
    final step = _least(d.abs(), f32(d * k).abs());
    final sign = d < 0 ? -1.0 : (d == 0 ? 0.0 : 1.0);
    setSpin(f32(sign * step + spin));
  }

  // [omega] in rad/s.
  void stepWobble(double dt, double omega, Mwc rng) {
    final v = fma32(f32(0.05), f32(omega).abs(), f32(-0.25));
    final gate = v < 0 ? 0.0 : f32(_least(1.0, v) * 4.0);
    final s = f32(math.sin(phase1));
    final sp = s > 0 ? s : 0.0;
    final w = f32(_twoPi * f32(dt));
    final p2 = fma32(gate, f32(w * sp), phase2);
    final k = f32(p2 * _invTwoPi).floorToDouble();
    phase2 = fma32(-_twoPi, k, p2);
    final dir = 0 > gate ? -1.0 : (gate == 0 ? 0.0 : 1.0);
    final old = phase1;
    final now = fma32(dir, f32(w * rate), old);
    phase1 = now;
    double base, mult;
    if (_pi > old && _pi <= now && now < _twoPi) {
      base = f32(0.5);
      mult = f32(4.5777764e-05);
    } else {
      if (!(_twoPi > old) || !(now >= _twoPi)) return;
      base = f32(0.01);
      mult = f32(3.0213325e-05);
      phase1 = 0;
    }
    rate = fma32((rng.nextBits() & 0x7fff).toDouble(), mult, base);
  }

  double axisOffset({double base = 0, double scale = 1, double bias = 0, required double wobbleK}) {
    var v = base;
    if (wobbleAmount >= 0.55) {
      final drawn = math.sin(2 * (seed - phase2)) * wobbleK;
      v += (wobbleAmount * 1.7777779 - 0.9777779) * drawn;
    }
    if (scale > 0) v = ((scale * 0.75 + 0.25) * v) / scale;
    return v + bias;
  }

  // The new damage amount from a bent mount, null when it did not grow enough to count.
  double? damageAmount(WheelFrame f, {bool big = false, double factor = 1.0}) {
    const off = [0.03, 0.03, 0.1, 0.03];
    final lim = big ? const [0.22, 0.42, 0.32, 0.22] : const [0.18, 0.30, 0.20, 0.18];
    final maxAngle = big ? 50.0 : 30.0;
    final d = [f.stretch[0], f.stretch[1], f.stretch[2], f.stretch[0]];
    final t = [for (var i = 0; i < 4; i++) _clamp01((d[i] - off[i]) / (lim[i] - off[i]))];
    final span = maxAngle - 5.0;
    final angle = f.yawDegrees.abs();
    final s = span >= 1e-6 ? _clamp01((angle - 5.0) / span) : (maxAngle <= angle ? 1.0 : 0.0);
    final trigger = t[0] > 0 || t[2] > 0 || lim[1] <= t[1];
    if (!trigger) return null;
    final now = math.max(math.max(t[0], t[1]), math.max(math.max(t[2], t[3]), s)) * factor;
    if (now - amount < 0.025 && (amount == 1.0 || now != 1.0)) return null;
    amount = now;
    return now;
  }
}

WheelFrame cellFrame(Cage cage, List<double> x, int cell) {
  final nodes = cage.cells[cell];
  List<List<double>> axes(List<double> p) {
    final out = <List<double>>[];
    for (final k in const [1, 0, 2]) {
      final v = [0.0, 0.0, 0.0];
      for (final n in nodes) {
        final g = cage.nodeGrid[n][k];
        var lo = 1 << 30;
        for (final m in nodes) {
          lo = math.min(lo, cage.nodeGrid[m][k]);
        }
        final sign = g == lo ? -1.0 : 1.0;
        for (var j = 0; j < 3; j++) {
          v[j] += sign * p[n * 3 + j] / 4.0;
        }
      }
      out.add(v);
    }
    return out;
  }

  double len(List<double> v) => math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]);
  final rest = axes(cage.rest);
  final cur = axes(x);
  final stretch = [for (var k = 0; k < 3; k++) (len(cur[k]) / len(rest[k]) - 1).abs()];
  final yaw = math.atan2(cur[1][0], cur[1][1]) - math.atan2(rest[1][0], rest[1][1]);
  return WheelFrame(stretch, yaw * 180 / math.pi);
}

WheelFrame mountFrame(Cage cage, List<double> x, Wheel w) {
  final f = cellFrame(cage, x, w.cell);
  final m = w.mount;
  return m == null ? f : WheelFrame(mountStretch(m, cage.rawCells, x), f.yawDegrees);
}

void bindWheelMount(Cage cage, Wheel w) {
  w.mount = bindMount(cage.rawCells, cage.rest, [w.hub.x, w.hub.y, w.hub.z]);
  w.cell = w.mount?.cell ?? -1;
}

class TyreTunables {
  final bool enabled;
  final double burst, puncture, cap, leakLow, leakHigh;
  const TyreTunables(
      {this.enabled = false,
      this.burst = 1000,
      this.puncture = 100,
      this.cap = 950,
      this.leakLow = 1,
      this.leakHigh = 2});
}

class TyreEvent {
  final bool punctured, burst;
  final double value;
  final double? leakRate;
  const TyreEvent(this.punctured, this.burst, this.value, this.leakRate);
}

TyreEvent tyreEvent(double before, double after, Mwc rng,
    {TyreTunables t = const TyreTunables(),
    bool upgrade = false,
    bool validEvent = true,
    bool hasSource = true,
    bool burstBlocked = false}) {
  if (!t.enabled) return TyreEvent(false, false, after, null);
  final punctured = before < t.puncture && t.puncture <= after;
  var v = after;
  if (punctured && upgrade && after < t.burst) v = t.burst;
  final burst = before < t.burst && t.burst <= v;
  double? leak;
  if (validEvent && t.puncture <= v && hasSource && !burstBlocked && !burst) {
    final step = f32(f32(f32(t.leakHigh) - f32(t.leakLow)) * f32(1.1920929e-07));
    leak = fma32(step, (rng.nextBits() & 0x7fffff).toDouble(), f32(t.leakLow));
  }
  return TyreEvent(punctured, burst, v, leak);
}

double tyreDeflate(double h, double r, double dt) {
  if (h <= 0 || r <= 0) return h;
  final v = fma32(f32(dt), fma32(f32(h), -0.5, -f32(r)), f32(h));
  return v > 0 ? v : 0.0;
}

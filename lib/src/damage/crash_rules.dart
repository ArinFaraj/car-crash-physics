import 'dart:math' as math;

double _unit(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

double _lerp(double a, double b, double t) => a + (b - a) * _unit(t);

const partMax = 1000.0;
const wheelMax = 1000.0;
const softClosingSpeed = 3.0;
const panelBend = 0.05;
const smallestAmount = 0.1;

// A rate of 120 Hz, less when a frame is longer than 1/30 s, never under 90 Hz.
int stepsAt(double dt, {double floor = 90, double rate = 120}) {
  final r = rate / 30 / dt;
  return (dt * (r < floor ? floor : math.min(rate, r)) - 1e-6).ceil().clamp(1, 100);
}

// Contact passes of a crash frame.
int crashPasses(double dt, {bool loose = false}) =>
    loose ? (dt * 40 - 1e-6).ceil().clamp(1, 8) : stepsAt(dt).clamp(2, 4);

class PushSum {
  final double total;
  final List<double> way, at;
  const PushSum(this.total, this.way, this.at);
}

// The pushes of one contact pair over a frame, as (push, point). Lengths add up, so friction and pushes that spread
// out all count.
PushSum? sumPushes(Iterable<(List<double>, List<double>)> pushes) {
  var total = 0.0;
  final way = [0.0, 0.0, 0.0], at = [0.0, 0.0, 0.0];
  for (final (j, p) in pushes) {
    final size = math.sqrt(j[0] * j[0] + j[1] * j[1] + j[2] * j[2]);
    if (size <= 5) continue;
    total += size;
    for (var k = 0; k < 3; k++) {
      way[k] += j[k];
      at[k] += p[k] * size;
    }
  }
  final size = math.sqrt(way[0] * way[0] + way[1] * way[1] + way[2] * way[2]);
  if (total <= 0) return null;
  return PushSum(total, [for (final v in way) size < 1e-9 ? 0 : v / size], [for (final v in at) v / total]);
}

double liftedTotal(double total, List<double> way, List<double> own, double mass, double frame) {
  if (way[2] <= 0 || own[2] <= 0) return total;
  final low = total * math.sqrt(own[0] * own[0] + own[1] * own[1] + own[2] * own[2] / 16);
  return low * way[2] < mass * 30 * frame ? low * math.sqrt(way[0] * way[0] + way[1] * way[1]) : low;
}

double collisionAmount(double impulse, double mass, double bounce, double frame) {
  if (impulse <= mass * frame * 30) return 0;
  final amount = impulse / mass / (1 + bounce);
  return amount < smallestAmount ? 0 : amount;
}

double doorCurve(double x, double lo, double hi) => x < lo ? 0.01 : _lerp(0.01, 1, (x - lo) / (hi - lo));

enum DoorKind { side, boot, bonnet }

class DoorRule {
  final DoorKind kind;
  double damage = 0;
  bool weak = false;
  double sag = 0, ajar = 0;

  DoorRule(this.kind);

  double get wear => damage / partMax;

  // Returns the push in rad/s when this hit unlatches the door, else null.
  double? hit(double raw, bool latched, double Function() random, {bool upsideDown = false}) {
    var x = raw <= 0.5 ? 0.0 : raw * 1.75;
    if (upsideDown) x *= 10;
    damage = math.min(partMax, damage + x);
    double? push;
    if (kind != DoorKind.side) push = _pass(raw, latched, random, 0.95, 0.85);
    return push ?? _pass(x, latched, random, 0.85, 0.8);
  }

  double? _pass(double x, bool latched, double Function() random, double weaken, double open) {
    if (x < 5) return null;
    final r = random();
    final value = doorCurve(x, 5, 45);
    final opens = latched && (weak || x > 67.5) && r <= open * value;
    if (latched && !weak && kind != DoorKind.bonnet && r <= weaken * doorCurve(x, 5, 30)) {
      weak = true;
      ajar = kind == DoorKind.boot ? 0.03 : 0.017 + 0.033 * random();
    }
    if (kind == DoorKind.side && damage >= 100 && r <= 0.5 * doorCurve(x, 5, 30)) {
      sag += random() * 0.9 * (damage - 100) / (partMax - 100);
    }
    return opens ? math.min(3, 23 * value) : null;
  }
}

// An impulse (N s) of at least the floor in the last inner step of a part step comes off what is left.
class Pin {
  final double strength, floor;
  double left;
  Pin(this.strength, this.floor) : left = strength;

  bool get broken => left <= 0;

  double get ratio => floor > strength ? 1 : left * left / (strength * strength);

  void load(double impulse) {
    if (broken || floor > strength) return;
    if (impulse >= floor || (impulse * impulse - left * left).abs() < 1e-4) left = math.max(0, left - impulse);
  }

  void wear(double by) => left = math.max(0, left - by);

  void snap() => left = 0;
}

enum EngineZone { none, bay, engine }

// Boxes around the engine bone and the reach of an impulse.
class EngineBay {
  final List<double> bone;
  const EngineBay(this.bone);

  static const _engine = ([-0.35, -0.4, -0.25], [0.35, 0.45, 0.35]);
  static const _bay = ([-0.7, -0.45, -0.5], [0.7, 0.55, 0.35]);

  static double reach(double amount) => amount < 5 ? 0 : _lerp(0.25, 0.9, (amount - 5) / 20);

  double _distance(List<double> p, (List<double>, List<double>) box) {
    var sum = 0.0;
    for (var k = 0; k < 3; k++) {
      final d = p[k] - bone[k];
      final out = math.max(0.0, math.max(box.$1[k] - d, d - box.$2[k]));
      sum += out * out;
    }
    return math.sqrt(sum);
  }

  (EngineZone, double) at(List<double> p, double amount) {
    final far = reach(amount);
    final core = _distance(p, _engine);
    if (core <= far) return (EngineZone.engine, core);
    final bay = _distance(p, _bay);
    return bay <= far ? (EngineZone.bay, bay) : (EngineZone.none, bay);
  }
}

class EngineRule {
  static const dead = 1000.0, stage = 800.0, misfireFrom = 300.0;

  final EngineBay bay;
  double damage = 0;

  EngineRule(this.bay);

  bool get isDead => damage >= dead;

  double hit(List<double> at, double amount, double Function() random, {bool upsideDown = false}) {
    final (zone, distance) = bay.at(at, amount);
    if (zone == EngineZone.none) return 0;
    var a = amount * (zone == EngineZone.engine ? 6 : 4.2) * (upsideDown ? 2 : 1);
    if (zone != EngineZone.engine && a <= 1.01) return 0;
    final far = EngineBay.reach(amount);
    if (far > 0.1) a *= 1 - 0.5 * _unit((distance - 0.1) / (far - 0.1));
    final before = damage;
    var add = 0.0;
    if (before < stage) {
      final room = (stage - before) / 1.5;
      add = a <= room ? a * 1.5 : (stage - before) + (a - room) * 1.2;
    } else if (a >= 5) {
      add = a * 1.2;
    }
    var after = before + math.min(1000, add);
    if (before < dead && after > dead) after = random() < 0.5 ? dead : dead + 1;
    damage = math.min(5000, after);
    return damage - before;
  }
}

class Misfire {
  double _left = 0, _pulse = 0;
  bool _spell = false;
  bool cut = false;

  void step(double dt, double damage, double load, double Function() random) {
    if (damage < EngineRule.misfireFrom || damage >= EngineRule.dead) {
      _spell = cut = false;
      _left = 0;
      return;
    }
    final t = (damage - EngineRule.misfireFrom) / (EngineRule.dead - EngineRule.misfireFrom);
    final gap = _lerp(35, 10, t), longest = _lerp(0.5, 1.5, t);
    if (_left <= 0) {
      _spell = !_spell;
      _left = _spell ? longest * random() : gap * (0.8 + 0.4 * random());
      cut = _spell;
      _pulse = 0.22 * random();
    }
    _left -= dt * (_spell ? 1 : 1 + 1.5 * _unit((load - 0.7) / 0.3));
    if (!_spell) return;
    _pulse -= dt;
    if (_pulse <= 0) {
      cut = !cut;
      _pulse = 0.22 * random();
    }
  }
}

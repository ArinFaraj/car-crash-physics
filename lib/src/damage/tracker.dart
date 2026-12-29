import 'bound16.dart' show f32;

// [after] is not clamped, [stored] is.
class TrackerEvent {
  final double before;
  final double after;
  final double heal;
  final int kept;
  final double stored;
  const TrackerEvent(this.before, this.after, this.heal, this.kept, this.stored);

  bool get callsHealListener => heal > 0;
  bool get callsValueListener => kept > 0;
}

TrackerEvent trackerEvent(double before, Iterable<double> amounts, {double max = double.infinity}) {
  final b = f32(before);
  final m = f32(max);
  var after = b;
  var stored = b;
  var heal = 0.0;
  var kept = 0;
  for (final a in amounts) {
    final v = f32(a);
    after = f32(after + v);
    if (v != 0) {
      final s = f32(stored + v);
      stored = s < 0 ? 0.0 : (m < s ? m : s);
    }
    if (v < 0) {
      heal = f32(heal - v);
    } else {
      kept++;
    }
  }
  return TrackerEvent(b, after, heal, kept, stored);
}

double? sourceAmount(double amount, double max, double dt,
    {bool rate = false,
    bool fraction = false,
    bool runModifiers = false,
    List<double Function(double)> modifiers = const [],
    bool rejected = false,
    int maxState = -1,
    int blockBits = 0}) {
  var a = f32(amount);
  if (rate) a = f32(a * f32(dt));
  if (fraction) a = f32(a * f32(max));
  if (runModifiers && !(a < 0)) {
    for (final m in modifiers) {
      a = f32(m(a));
    }
  }
  if (a == 0 || rejected) return null;
  if (a > 0 && maxState >= 0 && maxState <= 2 && (blockBits >> maxState) & 1 == 1) return null;
  return a;
}

import 'dart:math' as math;
import 'dart:typed_data';

import 'bound16.dart' show f32;
import 'glass.dart' show Mwc;

final _d = ByteData(8);

// Single rounding f32 fused multiply add. The f32 product is exact in a double; the sum is taken with round to
// odd so that the final rounding to f32 matches one rounding of the exact value.
double fma32(double a, double b, double c) {
  final p = a * b;
  final s = p + c;
  final bb = s - p;
  final err = (p - (s - bb)) + (c - bb);
  if (err == 0 || s.isNaN || s.isInfinite) return f32(s);
  _d.setFloat64(0, s);
  final bits = _d.getInt64(0);
  if (bits & 1 == 0) {
    _d.setInt64(0, (err > 0) == (s > 0) ? bits + 1 : bits - 1);
    return f32(_d.getFloat64(0));
  }
  return f32(s);
}

double _maxps(double a, double b) => a > b ? a : b;
double _minps(double a, double b) => a < b ? a : b;

final double _k0714 = f32(0.71428573);
final double _kM0714 = f32(-0.071428575);
final double _k1071 = f32(1.0714285);

// Weight of one wheel damage bone at distance d (m) from the hit position, r the hit radius (m).
double dentWeight(double distance, double radius) {
  final v = f32(distance - radius);
  final x = 0.0 > v ? 0.0 : v;
  final f = f32(_k0714 * x);
  final t = f32(_kM0714 + f);
  var w = f32(_k1071 - f);
  if (1.0 < t) w = 0.0;
  if (t < 0.0) w = 1.0;
  return w;
}

class WheelDent {
  static const slots = 5;
  final offset = List.generate(slots, (_) => List<double>.filled(4, 0.0));
  final angles = List.generate(slots, (_) => List<double>.filled(4, 0.0));
  bool dirty = false;

  double _sign(double v, Mwc rng, double scale) {
    if (v != 0 || v.isNaN) return v < 0 ? -1.0 : 1.0;
    final n = f32((rng.nextBits() & 0x7fff) * scale).truncate();
    return (n + n - 1).toDouble();
  }

  void bone(int slot, double amount, Mwc rng, {bool wide = false}) {
    final u = wide ? f32(0.05) : f32(0.01);
    final t = wide ? f32(0.02) : f32(0.01);
    final c = f32(0.02);
    final h = wide ? c : 0.0;
    final p = offset[slot];
    final d = [f32(amount * c), f32(amount * u), f32(amount * t), f32(amount * c)];
    final sy = _sign(p[1], rng, f32(6.1035156e-05));
    final sx = _sign(p[0], rng, f32(6.1035156e-05));
    final s = [sx, sy, -1.0, sx];
    final lo = [-c, -u, -t, -c];
    final hi = [h, u, 0.0, h];
    for (var i = 0; i < 4; i++) {
      p[i] = _minps(_maxps(fma32(d[i], s[i], p[i]), lo[i]), hi[i]);
    }
    final r = angles[slot];
    final sz = _sign(r[2], rng, f32(3.0517578e-05));
    final ry = _sign(r[1], rng, f32(3.0517578e-05));
    final rx = _sign(r[0], rng, f32(3.0517578e-05));
    final a = f32(amount * f32(0.03));
    final m = [a, a, d[0], a];
    final s2 = [rx, ry, sz, rx];
    final rl = [f32(-0.03), f32(-0.03), f32(-0.02), f32(-0.03)];
    final rh = [f32(0.03), f32(0.03), f32(0.02), f32(0.03)];
    for (var i = 0; i < 4; i++) {
      r[i] = _minps(_maxps(fma32(m[i], s2[i], r[i]), rl[i]), rh[i]);
    }
    dirty = true;
  }

  void hit(List<double?> distances, double radius, double strength, Mwc rng, {bool wide = false}) {
    final n = math.min(slots, distances.length);
    for (var i = 0; i < n; i++) {
      final d = distances[i];
      if (d == null) continue;
      final w = dentWeight(d, radius);
      if (w > 0) bone(i, f32(w * strength), rng, wide: wide);
    }
  }

  bool active(int slot) {
    for (var i = 0; i < 3; i++) {
      if (offset[slot][i] != 0 || angles[slot][i] != 0) return true;
    }
    return false;
  }
}

List<double> _sinCosHalf(double a) {
  final h = f32(a * 0.5);
  final y = f32(a * f32(0.31830987));
  final k = f32(y + (y.isNegative ? -0.5 : 0.5)).truncate();
  final kf = k.toDouble();
  var x = fma32(kf, f32(-1.5707963), h);
  x = fma32(kf, f32(-7.54979e-08), x);
  final x2 = f32(x * x);
  final c8 = fma32(x2, f32(-0.0013602249), f32(0.041656695));
  final x3 = f32(x2 * x);
  final s9 = fma32(x2, f32(-0.0001950727), f32(0.008332076));
  final c7 = fma32(x2, c8, f32(-0.49999902));
  final s8 = fma32(x2, s9, f32(-0.16666652));
  final sinP = fma32(x3, s8, x);
  final cosP = fma32(x2, c7, 1.0);
  var s = (k & 1) == 0 ? sinP : cosP;
  var c = (k & 1) != 0 ? sinP : cosP;
  if ((k & 2) != 0) s = -s;
  if (((k + 1) & 2) != 0) c = -c;
  return [s, c];
}

List<double> dentQuat(List<double> r) {
  final x = _sinCosHalf(r[0]), y = _sinCosHalf(r[1]), z = _sinCosHalf(r[2]);
  final sx = x[0], cx = x[1], sy = y[0], cy = y[1], sz = z[0], cz = z[1];
  final syCx = f32(sy * cx), cyCx = f32(cy * cx), sxCy = f32(sx * cy), sxSy = f32(sx * sy);
  return [
    f32(-f32(syCx * sz) + f32(sxCy * cz)),
    f32(f32(syCx * cz) + f32(sxCy * sz)),
    f32(f32(cyCx * sz) + -f32(sxSy * cz)),
    f32(f32(cyCx * cz) + f32(sxSy * sz)),
  ];
}

class DentPose {
  final List<double> rotation, translation, scale;
  const DentPose(this.rotation, this.translation, this.scale);
}

// Local pose of a dented bone from its rest pose (rotation quaternion, translation, scale) and the skeleton scale:
// rotation = q * rest rotation, translation = q applied to (scale x rest translation) + offset.
DentPose dentPose(List<double> restRotation, List<double> restTranslation, List<double> restScale,
    List<double> skeletonScale, List<double> offset, List<double> angles) {
  final q = dentQuat(angles);
  final v = [for (var i = 0; i < 4; i++) f32(skeletonScale[i] * restTranslation[i])];
  final scale = [for (var i = 0; i < 4; i++) f32(skeletonScale[i] * restScale[i])];
  final q1 = [q[1], q[2], q[0], q[3]];
  final q2 = [q[2], q[0], q[1], q[3]];
  final v3 = [v[2], v[0], v[1], v[3]];
  final v4 = [v[1], v[2], v[0], v[3]];
  final base = [for (var i = 0; i < 4; i++) f32(offset[i] + v[i])];
  final c = [for (var i = 0; i < 4; i++) fma32(-q2[i], v4[i], f32(q1[i] * v3[i]))];
  final f = [for (var i = 0; i < 4; i++) f32(c[i] + c[i])];
  final f4 = [f[2], f[0], f[1], f[3]];
  final f5 = [f[1], f[2], f[0], f[3]];
  final cr = [for (var i = 0; i < 4; i++) fma32(-q2[i], f5[i], f32(f4[i] * q1[i]))];
  final translation = [for (var i = 0; i < 4; i++) f32(fma32(q[3], f[i], base[i]) + cr[i])];
  final r = restRotation;
  final ra = [r[3], -r[2], r[1], -r[0]];
  final rb = [r[2], r[3], -r[0], -r[1]];
  final rc = [-r[1], r[0], r[3], -r[2]];
  final rotation = [
    for (var i = 0; i < 4; i++) fma32(q[2], rc[i], fma32(q[1], rb[i], fma32(q[0], ra[i], f32(q[3] * r[i]))))
  ];
  return DentPose(rotation, translation, scale);
}

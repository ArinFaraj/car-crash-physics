import 'dart:typed_data';

final Float32List _scratch = Float32List(1);

double f32(double x) {
  _scratch[0] = x;
  return _scratch[0];
}

final double _eps = f32(1e-6);

/// Every operation rounds to single precision, so curves give the same bits on every platform.
class DataCurve {
  final List<double> xs, ys;
  final int mode;
  final List<double> _invW = [], _c3 = [], _c2 = [], _c1 = [];

  DataCurve(List<double> x, List<double> y, this.mode)
      : xs = [for (final v in x) f32(v)],
        ys = [for (final v in y) f32(v)] {
    final n = xs.length;
    for (var i = 0; i < n - 1; i++) {
      final w = f32(xs[i + 1] - xs[i]);
      _invW.add(w.abs() > _eps ? f32(1 / w) : 0);
      if (mode != 2) {
        _c3.add(0);
        _c2.add(0);
        _c1.add(0);
        continue;
      }
      final p = i >= 2 ? i - 1 : i;
      final dxs = f32(xs[i + 1] - xs[p]);
      final mStart = dxs.abs() > _eps ? f32(f32(ys[i + 1] - ys[p]) / dxs) : 0.0;
      final int q = i + 2 < n ? i + 2 : i + 1;
      final dxe = f32(xs[q] - xs[i]);
      final mEnd = dxe.abs() > _eps ? f32(f32(ys[q] - ys[i]) / dxe) : 0.0;
      final ms = f32(w * mStart), me = f32(w * mEnd);
      final p0 = ys[i], p1 = ys[i + 1];
      var a = f32(2 * p0);
      a = f32(a + ms);
      a = f32(a + p1 * -2);
      a = f32(a + me);
      _c3.add(a);
      var b = f32(-3 * p0);
      b = f32(b + ms * -2);
      b = f32(b + p1 * 3);
      b = f32(b + me * -1);
      _c2.add(b);
      _c1.add(ms);
    }
  }

  double at(double xIn) {
    final n = xs.length;
    if (n <= 0) return 0;
    if (n == 1) return ys[0];
    final x = f32(xIn);
    var i = 0;
    while (i < n - 2 && xs[i + 1] < x) {
      i++;
    }
    final x0 = xs[i], x1 = xs[i + 1];
    final xc = x0 > x ? x0 : (x1 < x ? x1 : x);
    final t = f32(f32(xc - x0) * _invW[i]);
    switch (mode) {
      case 2:
        final t2 = f32(t * t);
        final t3 = f32(t2 * t);
        final a = f32(f32(t3 * _c3[i]) + f32(t2 * _c2[i]));
        final b = f32(f32(t * _c1[i]) + ys[i]);
        return f32(a + b);
      case 1:
        return f32((f32(ys[i + 1] - ys[i])) * t + ys[i]);
      case 0:
        return ys[i];
      default:
        return 0;
    }
  }
}

import 'dart:math' as math;
import 'bound16.dart' show f32;

final double _fltMax = 3.4028234663852886e38;
final double _converged = f32(1e-6);

double _f(int bit, double t) => bit != 0 ? t : 1 - t;

List<double> trilinearPoint(List<List<double>> c, double u, double v, double w) {
  final p = [0.0, 0.0, 0.0];
  for (var i = 0; i < 8; i++) {
    final k = _f(i & 4, u) * _f(i & 2, v) * _f(i & 1, w);
    for (var a = 0; a < 3; a++) {
      p[a] += k * c[i][a];
    }
  }
  return p;
}

// Columns d/du, d/dv, d/dw of the trilinear map at (u, v, w).
List<List<double>> trilinearJacobian(List<List<double>> c, double u, double v, double w) {
  final j = [
    [0.0, 0.0, 0.0],
    [0.0, 0.0, 0.0],
    [0.0, 0.0, 0.0]
  ];
  for (var i = 0; i < 8; i++) {
    final su = i & 4 != 0 ? 1.0 : -1.0, sv = i & 2 != 0 ? 1.0 : -1.0, sw = i & 1 != 0 ? 1.0 : -1.0;
    final ku = su * _f(i & 2, v) * _f(i & 1, w);
    final kv = sv * _f(i & 4, u) * _f(i & 1, w);
    final kw = sw * _f(i & 4, u) * _f(i & 2, v);
    for (var a = 0; a < 3; a++) {
      j[0][a] += ku * c[i][a];
      j[1][a] += kv * c[i][a];
      j[2][a] += kw * c[i][a];
    }
  }
  return j;
}

List<double> _cross(List<double> a, List<double> b) =>
    [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];

double _unit(double t) => math.min(math.max(t, 0.0), 1.0);

double _dot(List<double> a, List<double> b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];

// Rows of the inverse of the matrix whose columns are j[0], j[1], j[2]; null when it is singular.
List<List<double>>? _inverseRows(List<List<double>> j) {
  final r0 = _cross(j[1], j[2]), r1 = _cross(j[2], j[0]), r2 = _cross(j[0], j[1]);
  final det = _dot(j[0], r0);
  if (det == 0 || !det.isFinite) return null;
  return [
    [for (final x in r0) x / det],
    [for (final x in r1) x / det],
    [for (final x in r2) x / det]
  ];
}

class CellSolve {
  final double u, v, w, residual;
  const CellSolve(this.u, this.v, this.w, this.residual);
}

// Newton steps on the trilinear map from (0.5, 0.5, 0.5), at most n of them. Each step takes the squared residual e =
// |p - X(uvw)|^2; it stops with the previous point when e is not below the best so far, with this point when e is 1e-6
// or less, and otherwise moves uvw by J^-1 (p - X) and clamps each of u, v, w to 0..1.
CellSolve inverseTrilinear(List<List<double>> c, List<double> p, {int n = 10}) {
  var u = 0.5, v = 0.5, w = 0.5;
  var su = u, sv = v, sw = w;
  var best = _fltMax;
  for (var it = math.max(1, n); it > 0; it--) {
    final x = trilinearPoint(c, u, v, w);
    final r = [p[0] - x[0], p[1] - x[1], p[2] - x[2]];
    final e = _dot(r, r);
    if (best <= e) return CellSolve(su, sv, sw, best);
    if (!(_converged < e)) return CellSolve(u, v, w, e);
    best = e;
    su = u;
    sv = v;
    sw = w;
    final inv = _inverseRows(trilinearJacobian(c, u, v, w));
    if (inv == null) return CellSolve(u, v, w, e);
    u = _unit(u + _dot(inv[0], r));
    v = _unit(v + _dot(inv[1], r));
    w = _unit(w + _dot(inv[2], r));
  }
  return CellSolve(u, v, w, best);
}

List<List<double>> cellCorners(List<int> cell, List<double> x) => [
      for (final n in cell) [x[n * 3], x[n * 3 + 1], x[n * 3 + 2]]
    ];

class MountBinding {
  final int cell;
  final CellSolve at;
  final List<List<double>> rows;
  const MountBinding(this.cell, this.at, this.rows);

  List<int> get bytes =>
      [for (var i = 0; i < 8; i++) (255 * _f(i & 4, at.u) * _f(i & 2, at.v) * _f(i & 1, at.w)).round()];
}

// The first cell that holds the point, else the nearest, with the inverse Jacobian of its rest shape there.
MountBinding? bindMount(List<List<int>> cells, List<double> rest, List<double> origin) {
  var bestCell = -1;
  CellSolve? bestAt;
  var best = _fltMax;
  for (var i = 0; i < cells.length; i++) {
    final s = inverseTrilinear(cellCorners(cells[i], rest), origin);
    if (s.residual <= _converged) {
      bestCell = i;
      bestAt = s;
      break;
    }
    if (s.residual < best) {
      best = s.residual;
      bestCell = i;
      bestAt = s;
    }
  }
  if (bestAt == null) return null;
  final j0 = trilinearJacobian(cellCorners(cells[bestCell], rest), bestAt.u, bestAt.v, bestAt.w);
  final inv = _inverseRows(j0);
  if (inv == null) return null;
  final rows = [
    for (var k = 0; k < 3; k++) [inv[0][k], inv[1][k], inv[2][k]]
  ];
  return MountBinding(bestCell, bestAt, rows);
}

// Axis k = J(now) x row k, stretch k = |1 - |axis k||.
List<double> mountStretch(MountBinding b, List<List<int>> cells, List<double> x) {
  final j = trilinearJacobian(cellCorners(cells[b.cell], x), b.at.u, b.at.v, b.at.w);
  return [
    for (final r in b.rows)
      (1 -
              math.sqrt(_dot([for (var a = 0; a < 3; a++) j[0][a] * r[0] + j[1][a] * r[1] + j[2][a] * r[2]],
                  [for (var a = 0; a < 3; a++) j[0][a] * r[0] + j[1][a] * r[1] + j[2][a] * r[2]])))
          .abs()
  ];
}

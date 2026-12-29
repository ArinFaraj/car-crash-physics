import 'dart:math' as math;
import 'dart:typed_data';

import 'cage.dart';
import 'params.dart';

class Yield {
  final double min, max, creep;
  const Yield(this.min, this.max, this.creep);

  double rate(double dt) => math.min(1.0, dt * creep);

  double update(double r, double x, double dt) {
    final e = x - r;
    if (e.abs() <= min) return r;
    return (r + rate(dt) * (1 - min / e.abs()) * e).clamp(-max, max).toDouble();
  }
}

abstract class Constraint {
  int get type;
  List<int> get nodes;
  double plasticStrain();
  void solve(Soft s, double invH2);
  void plastic(Soft s, double dt);
  void resetLambda();
  void adopt(Float64List x);
}

// Holds a lattice to something outside it. Solved after the material and before the contacts.
abstract class Tie {
  void aim(double t);
  void solve(Soft s, double invH2);
  void settle(Soft s, double h);
}

const _pairs = [
  [0, 1],
  [2, 3],
  [4, 5],
  [6, 7],
  [0, 2],
  [1, 3],
  [4, 6],
  [5, 7],
  [0, 4],
  [1, 5],
  [2, 6],
  [3, 7],
  [0, 3],
  [1, 2],
  [4, 7],
  [5, 6],
  [0, 5],
  [1, 4],
  [2, 7],
  [3, 6],
  [0, 6],
  [1, 7],
  [2, 4],
  [3, 5],
  [0, 7],
  [1, 6],
  [2, 5],
  [3, 4],
];

const _blocks = [
  [0, 1],
  [2, 3],
  [4, 5],
  [6],
];

const _around = [
  [1, 2, 4],
  [0, 5, 3],
  [0, 3, 6],
  [1, 7, 2],
  [0, 6, 5],
  [1, 4, 7],
  [2, 7, 4],
  [3, 5, 6],
];

final _n = Float64List(3);

const _cornerFloor = 0.001;
const _alphaFloor = 1.0000009e-18;
const _lengthFloor = 1e-6;
const _packed = 0.3, _packing = 8.0;

class HexCell implements Constraint {
  @override
  int get type => 2;
  @override
  final Int32List nodes;
  final double volume;
  final double volumeCompliance;
  final double detRestInverse;
  final Yield y;
  final Float64List invL0 = Float64List(28);
  final Float64List compliance = Float64List(28);
  final Float64List r = Float64List(28);
  final Float64List lambda = Float64List(28);
  double lambdaVolume = 0;
  double volumeStrain = 0;
  double restVolume = 0;
  double scale = 1.0;
  bool rigid = false, flipped = false, changed = false;

  HexCell(List<int> corners, Float64List rest, this.volume, double young, double nu, this.y, double youngCap)
      : nodes = Int32List.fromList(corners),
        volumeCompliance = _volumeCompliance(math.min(young, youngCap), nu),
        detRestInverse = 1 / _det(_jacobian(rest, corners)) {
    final e = math.min(young, youngCap);
    for (var p = 0; p < 28; p++) {
      final a = nodes[_pairs[p][0]], b = nodes[_pairs[p][1]];
      var d2 = 0.0;
      for (var k = 0; k < 3; k++) {
        final d = rest[a * 3 + k] - rest[b * 3 + k];
        d2 += d * d;
      }
      invL0[p] = 1 / math.sqrt(d2);
      final f = p < 24 ? 1 / 12 : 1 / 4;
      compliance[p] = 1 / (e * f * volume);
    }
  }

  // Six times the volume of the corner tetrahedron; the normal of its far face is left in [_n].
  double _corner(Float64List x, int c) {
    final near = _around[c];
    final a = nodes[near[0]] * 3, b = nodes[near[1]] * 3, d = nodes[near[2]] * 3, o = nodes[c] * 3;
    final ux = x[b] - x[a], uy = x[b + 1] - x[a + 1], uz = x[b + 2] - x[a + 2];
    final vx = x[d] - x[a], vy = x[d + 1] - x[a + 1], vz = x[d + 2] - x[a + 2];
    _n[0] = uy * vz - uz * vy;
    _n[1] = uz * vx - ux * vz;
    _n[2] = ux * vy - uy * vx;
    return _n[0] * (x[o] - x[a]) + _n[1] * (x[o + 1] - x[a + 1]) + _n[2] * (x[o + 2] - x[a + 2]);
  }

  double smallestCorner(Float64List x) => [for (var c = 0; c < 8; c++) _corner(x, c)].reduce(math.min);

  // Pushes a corner that went through the opposite side back out. The cell stays marked while one is in.
  void unfold(Float64List x) {
    if (rigid) return;
    for (var c = 0; c < 8; c++) {
      final s = _corner(x, c);
      if (s >= _cornerFloor) continue;
      final k = (_cornerFloor - s) / math.max(_n[0] * _n[0] + _n[1] * _n[1] + _n[2] * _n[2], 1e-12);
      for (var q = 0; q < 3; q++) {
        x[nodes[c] * 3 + q] += 0.75 * k * _n[q];
        for (final o in _around[c]) {
          x[nodes[o] * 3 + q] -= 0.25 * k * _n[q];
        }
      }
      if (!flipped) flipped = changed = true;
    }
    if (flipped && smallestCorner(x) >= _cornerFloor) {
      flipped = false;
      changed = true;
    }
  }

  // In one step no corner moves more than twice its distance from the middle of the cell.
  void calm(Float64List x, Float64List v, double h) {
    if (rigid) return;
    final c = [0.0, 0.0, 0.0], m = [0.0, 0.0, 0.0], sum = [0.0, 0.0, 0.0], gain = List.filled(8, 0.0);
    for (var round = 0; round < 2; round++) {
      for (var q = 0; q < 3; q++) {
        c[q] = m[q] = sum[q] = 0;
        for (final n in nodes) {
          c[q] += x[n * 3 + q] / 8;
          m[q] += v[n * 3 + q] / 8;
        }
      }
      var any = false;
      for (var i = 0; i < 8; i++) {
        final n = nodes[i] * 3;
        var far = 0.0, fast = 0.0;
        for (var q = 0; q < 3; q++) {
          far += (x[n + q] - c[q]) * (x[n + q] - c[q]);
          fast += (v[n + q] - m[q]) * (v[n + q] - m[q]);
        }
        final f = fast * h * h * 0.25 / far;
        gain[i] = f > 1 ? math.sqrt(1 / f) - 1 : 0;
        any |= f > 1;
        for (var q = 0; q < 3; q++) {
          sum[q] += gain[i] * (v[n + q] - m[q]) / 8;
        }
      }
      if (!any) return;
      for (var i = 0; i < 8; i++) {
        for (var q = 0; q < 3; q++) {
          final n = nodes[i] * 3 + q;
          v[n] += gain[i] * (v[n] - m[q]) - sum[q];
        }
      }
    }
  }

  static double _volumeCompliance(double e, double nu) {
    final lame = nu * e / ((1 - 2 * nu) * (1 + nu));
    return lame > 1e-6 ? 1 / lame : 0;
  }

  static List<List<double>> _jacobian(Float64List x, List<int> nodes) {
    final j = List.generate(3, (_) => [0.0, 0.0, 0.0]);
    for (var k = 0; k < 8; k++) {
      for (var a = 0; a < 3; a++) {
        final s = ((k >> a) & 1) == 1 ? 0.25 : -0.25;
        for (var w = 0; w < 3; w++) {
          j[a][w] += s * x[nodes[k] * 3 + w];
        }
      }
    }
    return j;
  }

  static List<double> _cross(List<double> u, List<double> v) =>
      [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]];

  static double _det(List<List<double>> j) {
    final c = _cross(j[1], j[2]);
    return j[0][0] * c[0] + j[0][1] * c[1] + j[0][2] * c[2];
  }

  @override
  void resetLambda() {
    lambda.fillRange(0, 28, 0);
    lambdaVolume = 0;
    volumeStrain = 0;
  }

  // Crushed metal packs solid: past a third of its length a cell takes ever more push.
  double _strength(double r) => y.min * (r > -_packed ? 1 : 1 - _packing * (r + _packed));

  static final Float64List _at = Float64List(24);

  // A push past the yield point is cut inside the pass, so the metal gives way at the same force at any speed.
  @override
  void solve(Soft s, double invH2) {
    if (rigid) return;
    final x = s.x, w = s.invMass, at = _at;
    _solveVolume(x, w, invH2);
    final flows = !flipped && y.creep * y.creep >= invH2;
    for (final block in _blocks) {
      for (var k = 0; k < 8; k++) {
        final n = nodes[k] * 3;
        at[k * 3] = x[n];
        at[k * 3 + 1] = x[n + 1];
        at[k * 3 + 2] = x[n + 2];
      }
      for (final g in block) {
        for (var q = 0; q < 4; q++) {
          final p = g * 4 + q;
          final ia = _pairs[p][0], ib = _pairs[p][1];
          final a = nodes[ia], b = nodes[ib];
          final dx = at[ia * 3] - at[ib * 3],
              dy = at[ia * 3 + 1] - at[ib * 3 + 1],
              dz = at[ia * 3 + 2] - at[ib * 3 + 2];
          final d2 = dx * dx + dy * dy + dz * dz;
          final len = d2 >= 1.17549435e-38 ? math.sqrt(d2) : 0.0;
          final c = len * invL0[p] - 1 - r[p];
          final alpha = math.max(scale * compliance[p] * invH2, _alphaFloor);
          final sigma = (w[a] + w[b]) * invL0[p] * invL0[p] + alpha;
          var next = lambda[p] - (c + alpha * lambda[p]) / sigma;
          if (flows) {
            final most = _strength(r[p]) / alpha;
            next = next.clamp(-most, most).toDouble();
          }
          final dl = next - lambda[p];
          lambda[p] = next;
          final k = invL0[p] / math.max(len, _lengthFloor);
          final ka = w[a] * dl * k, kb = w[b] * dl * k;
          x[a * 3] += ka * dx;
          x[a * 3 + 1] += ka * dy;
          x[a * 3 + 2] += ka * dz;
          x[b * 3] -= kb * dx;
          x[b * 3 + 1] -= kb * dy;
          x[b * 3 + 2] -= kb * dz;
        }
      }
    }
  }

  static final Float64List _j = Float64List(9), _cof = Float64List(9);

  // The share of its volume a cell keeps however hard it is pressed. Without this end stop a fast crash pushes the
  // front of a cell out through its back.
  static const _thinnest = 0.1;

  void endStop(Soft s) => _solveVolume(s.x, s.invMass, 0, stopOnly: true);

  void _solveVolume(Float64List x, Float64List w, double invH2, {bool stopOnly = false}) {
    final j = _j, cof = _cof;
    j.fillRange(0, 9, 0);
    for (var k = 0; k < 8; k++) {
      final n = nodes[k] * 3, px = 0.25 * x[n], py = 0.25 * x[n + 1], pz = 0.25 * x[n + 2];
      for (var a = 0; a < 3; a++) {
        final s = (k >> a) & 1 == 1 ? 1.0 : -1.0;
        j[a * 3] += s * px;
        j[a * 3 + 1] += s * py;
        j[a * 3 + 2] += s * pz;
      }
    }
    for (var a = 0; a < 3; a++) {
      final u = (a + 1) % 3 * 3, v = (a + 2) % 3 * 3;
      cof[a * 3] = j[u + 1] * j[v + 2] - j[u + 2] * j[v + 1];
      cof[a * 3 + 1] = j[u + 2] * j[v] - j[u] * j[v + 2];
      cof[a * 3 + 2] = j[u] * j[v + 1] - j[u + 1] * j[v];
    }
    final detJ = j[0] * cof[0] + j[1] * cof[1] + j[2] * cof[2];
    volumeStrain = detJ * detRestInverse - 1;
    final flat = volumeStrain + 1 < _thinnest;
    if (!flat && (stopOnly || volumeCompliance == 0)) return;
    final c = flat ? volumeStrain + 1 - _thinnest : volumeStrain - restVolume;
    final alpha = flat ? 0.0 : math.max(scale * (1 / volume) * invH2 * volumeCompliance, _alphaFloor);
    final g = 0.25 * detRestInverse;
    var sum = 0.0;
    for (var k = 0; k < 8; k++) {
      final a = k & 1 != 0 ? g : -g, b = k & 2 != 0 ? g : -g, d = k & 4 != 0 ? g : -g;
      final gx = a * cof[0] + b * cof[3] + d * cof[6];
      final gy = a * cof[1] + b * cof[4] + d * cof[7];
      final gz = a * cof[2] + b * cof[5] + d * cof[8];
      sum += w[nodes[k]] * (gx * gx + gy * gy + gz * gz);
    }
    if (sum + alpha < 1e-18) return;
    final dl = (-c - alpha * lambdaVolume) / (sum + alpha);
    if (!flat) lambdaVolume += dl;
    for (var k = 0; k < 8; k++) {
      final a = k & 1 != 0 ? g : -g, b = k & 2 != 0 ? g : -g, d = k & 4 != 0 ? g : -g;
      final n = nodes[k] * 3, f = w[nodes[k]] * dl;
      x[n] += f * (a * cof[0] + b * cof[3] + d * cof[6]);
      x[n + 1] += f * (a * cof[1] + b * cof[4] + d * cof[7]);
      x[n + 2] += f * (a * cof[2] + b * cof[5] + d * cof[8]);
    }
  }

  @override
  void plastic(Soft s, double dt) {
    if (rigid) return;
    if (flipped) {
      for (var p = 0; p < 28; p++) {
        r[p] *= 0.9;
      }
      restVolume *= 0.9;
      return;
    }
    final x = s.x;
    for (var p = 0; p < 28; p++) {
      final a = nodes[_pairs[p][0]], b = nodes[_pairs[p][1]];
      var d2 = 0.0;
      for (var k = 0; k < 3; k++) {
        final d = x[a * 3 + k] - x[b * 3 + k];
        d2 += d * d;
      }
      final strain = (d2 >= 1.17549435e-38 ? math.sqrt(d2) : 0.0) * invL0[p] - 1;
      final e = strain - r[p], hold = _strength(r[p]);
      var next = r[p];
      if (e.abs() > hold) next += y.rate(dt) * (1 - hold / e.abs()) * e;
      r[p] = next.clamp(-y.max, y.max).toDouble();
    }
    final ev = volumeStrain - restVolume;
    if (ev.abs() > y.min) {
      restVolume = (restVolume + y.rate(dt) * (1 - y.min / ev.abs()) * ev).clamp(-y.max, y.max).toDouble();
    }
  }

  @override
  void adopt(Float64List x) {
    for (var p = 0; p < 28; p++) {
      final a = nodes[_pairs[p][0]], b = nodes[_pairs[p][1]];
      var d2 = 0.0;
      for (var k = 0; k < 3; k++) {
        final d = x[a * 3 + k] - x[b * 3 + k];
        d2 += d * d;
      }
      r[p] = (math.sqrt(d2) * invL0[p] - 1).clamp(-y.max, y.max).toDouble();
    }
    restVolume = (_det(_jacobian(x, nodes)) * detRestInverse - 1).clamp(-y.max, y.max).toDouble();
  }

  @override
  double plasticStrain() {
    var sum = 0.0;
    for (var p = 0; p < 28; p++) {
      sum += r[p].abs();
    }
    return sum / 28;
  }
}

// Six nodes: a panel edge (0, 1), the hinge (2, 3) and the edge of the next panel (4, 5).
class Fold implements Constraint {
  @override
  int get type => 7;
  @override
  final Int32List nodes;
  final double length, rest, compliance;
  final Yield y;
  double r = 0, lambda = 0;
  bool off = false;
  final Float64List _u = Float64List(3), _w = Float64List(3), _gu = Float64List(3), _gw = Float64List(3);
  double _cos = 1, _uu = 0, _ww = 0;

  Fold(List<int> nodes, this.length, this.rest, this.compliance, this.y) : nodes = Int32List.fromList(nodes);

  // Signed tan(half angle) between the panels less its rest value; NaN when a panel has no width.
  double measure(Float64List x) {
    final a = nodes[0] * 3, b = nodes[1] * 3, c = nodes[2] * 3, d = nodes[3] * 3, e = nodes[4] * 3, f = nodes[5] * 3;
    var ee = 0.0, eu = 0.0, ew = 0.0;
    for (var k = 0; k < 3; k++) {
      final m = (x[c + k] + x[d + k]) / 2, h = x[d + k] - x[c + k];
      _u[k] = m - (x[a + k] + x[b + k]) / 2;
      _w[k] = (x[e + k] + x[f + k]) / 2 - m;
      _gu[k] = h;
      ee += h * h;
      eu += h * _u[k];
      ew += h * _w[k];
    }
    if (ee == 0) return double.nan;
    _uu = _ww = 0;
    var uw = 0.0;
    for (var k = 0; k < 3; k++) {
      _u[k] -= _gu[k] * eu / ee;
      _w[k] -= _gu[k] * ew / ee;
      _uu += _u[k] * _u[k];
      _ww += _w[k] * _w[k];
      uw += _u[k] * _w[k];
    }
    if (_uu == 0 || _ww == 0) return double.nan;
    _cos = (uw / math.sqrt(_uu * _ww)).clamp(-1.0, 1.0).toDouble();
    final side = (_u[1] * _w[2] - _u[2] * _w[1]) * _gu[0] +
        (_u[2] * _w[0] - _u[0] * _w[2]) * _gu[1] +
        (_u[0] * _w[1] - _u[1] * _w[0]) * _gu[2];
    if (1 + _cos == 0) return side.sign * 3.4028234663852886e38;
    return side.sign * math.sqrt(0.5 * math.max(0, (1 - _cos) / (1 + _cos))) - rest;
  }

  @override
  void resetLambda() => lambda = 0;

  @override
  void adopt(Float64List x) {
    final m = measure(x);
    r = m.isNaN ? 0 : m.clamp(-y.max, y.max).toDouble();
  }

  @override
  void solve(Soft s, double invH2) {
    if (off) return;
    final x = s.x, w = s.invMass;
    final m = measure(x);
    if (m.isNaN) return;
    final q = (1 + _cos) * (1 + _cos) * (m + rest);
    if (q == 0) return;
    final k = length * -0.5 / (math.sqrt(_uu * _ww) * q);
    var uw = 0.0;
    for (var i = 0; i < 3; i++) {
      uw += _u[i] * _w[i];
    }
    var uu = 0.0, mid = 0.0, ww = 0.0;
    for (var i = 0; i < 3; i++) {
      _gw[i] = k * (_u[i] - _w[i] * uw / _ww);
      _gu[i] = k * (_u[i] * uw / _uu - _w[i]);
      uu += _gu[i] * _gu[i];
      ww += _gw[i] * _gw[i];
      mid += (_gu[i] + _gw[i]) * (_gu[i] + _gw[i]);
    }
    final alpha = math.max(length * compliance * invH2, _alphaFloor);
    final dl = -(2 * length * (m - r) + alpha * lambda) /
        (uu * (w[nodes[0]] + w[nodes[1]]) +
            mid * (w[nodes[2]] + w[nodes[3]]) +
            ww * (w[nodes[4]] + w[nodes[5]]) +
            alpha);
    lambda += dl;
    for (var i = 0; i < 3; i++) {
      for (var n = 0; n < 6; n++) {
        final g = n < 2
            ? _gu[i]
            : n < 4
                ? -_gu[i] - _gw[i]
                : _gw[i];
        x[nodes[n] * 3 + i] += w[nodes[n]] * dl * g;
      }
    }
  }

  @override
  void plastic(Soft s, double dt) {
    if (off) return;
    final m = measure(s.x);
    if (!m.isNaN) r = y.update(r, m, dt);
  }

  @override
  double plasticStrain() => 0;
}

class RigidBlock implements Constraint {
  @override
  int get type => 9;
  @override
  final Int32List nodes;
  final Float64List _shape, _kg;
  double mass = 0;
  final Float64List centre = Float64List(3), _inverse = Float64List(9), _s = Float64List(9), _m = Float64List(9);
  double _qw = 1, _qx = 0, _qy = 0, _qz = 0;

  RigidBlock(Iterable<int> nodes, Float64List x, Float64List invMass)
      : nodes = Int32List.fromList(nodes.toList()),
        _shape = Float64List(nodes.length * 3),
        _kg = Float64List.fromList([for (final n in nodes) 1 / invMass[n]]) {
    mass = _kg.reduce((a, b) => a + b);
    adopt(x);
  }

  void _centre(Float64List x) {
    centre.fillRange(0, 3, 0);
    for (var i = 0; i < nodes.length; i++) {
      for (var k = 0; k < 3; k++) {
        centre[k] += _kg[i] * x[nodes[i] * 3 + k] / mass;
      }
    }
  }

  @override
  void adopt(Float64List x) {
    _centre(x);
    for (var i = 0; i < _shape.length; i++) {
      _shape[i] = x[nodes[i ~/ 3] * 3 + i % 3] - centre[i % 3];
    }
    _qw = 1;
    _qx = _qy = _qz = 0;
  }

  void pose(Float64List x) {
    _centre(x);
    var xx = 0.0, yy = 0.0, zz = 0.0, xy = 0.0, xz = 0.0, yz = 0.0;
    for (var i = 0; i < nodes.length; i++) {
      final n = nodes[i] * 3, m = _kg[i];
      final a = x[n] - centre[0], b = x[n + 1] - centre[1], c = x[n + 2] - centre[2];
      xx += m * (b * b + c * c);
      yy += m * (a * a + c * c);
      zz += m * (a * a + b * b);
      xy -= m * a * b;
      xz -= m * a * c;
      yz -= m * b * c;
    }
    final det = xx * (yy * zz - yz * yz) - xy * (xy * zz - yz * xz) + xz * (xy * yz - yy * xz);
    _inverse[0] = (yy * zz - yz * yz) / det;
    _inverse[4] = (xx * zz - xz * xz) / det;
    _inverse[8] = (xx * yy - xy * xy) / det;
    _inverse[1] = _inverse[3] = (xz * yz - xy * zz) / det;
    _inverse[2] = _inverse[6] = (xy * yz - xz * yy) / det;
    _inverse[5] = _inverse[7] = (xy * xz - xx * yz) / det;
  }

  (double, double, double) _spin(double ax, double ay, double az, double x, double y, double z) {
    final tx = ay * z - az * y, ty = az * x - ax * z, tz = ax * y - ay * x;
    return (
      _inverse[0] * tx + _inverse[1] * ty + _inverse[2] * tz,
      _inverse[3] * tx + _inverse[4] * ty + _inverse[5] * tz,
      _inverse[6] * tx + _inverse[7] * ty + _inverse[8] * tz,
    );
  }

  double give(List<double> at, double x, double y, double z) {
    final ax = at[0] - centre[0], ay = at[1] - centre[1], az = at[2] - centre[2];
    final (sx, sy, sz) = _spin(ax, ay, az, x, y, z);
    return 1 / mass + x * (sy * az - sz * ay) + y * (sz * ax - sx * az) + z * (sx * ay - sy * ax);
  }

  // The block takes the impulse as one body.
  void push(Float64List x, Float64List v, List<double> at, double jx, double jy, double jz) {
    final (sx, sy, sz) = _spin(at[0] - centre[0], at[1] - centre[1], at[2] - centre[2], jx, jy, jz);
    for (final node in nodes) {
      final n = node * 3;
      final a = x[n] - centre[0], b = x[n + 1] - centre[1], c = x[n + 2] - centre[2];
      v[n] += jx / mass + sy * c - sz * b;
      v[n + 1] += jy / mass + sz * a - sx * c;
      v[n + 2] += jz / mass + sx * b - sy * a;
    }
  }

  @override
  void resetLambda() {}

  void _turn() {
    final w = _qw, x = _qx, y = _qy, z = _qz;
    _m[0] = 1 - 2 * (y * y + z * z);
    _m[1] = 2 * (x * y - w * z);
    _m[2] = 2 * (x * z + w * y);
    _m[3] = 2 * (x * y + w * z);
    _m[4] = 1 - 2 * (x * x + z * z);
    _m[5] = 2 * (y * z - w * x);
    _m[6] = 2 * (x * z - w * y);
    _m[7] = 2 * (y * z + w * x);
    _m[8] = 1 - 2 * (x * x + y * y);
  }

  @override
  void solve(Soft s, double invH2) {
    final x = s.x;
    _centre(x);
    _s.fillRange(0, 9, 0);
    for (var i = 0; i < nodes.length; i++) {
      final n = nodes[i] * 3;
      for (var a = 0; a < 3; a++) {
        final d = _kg[i] * (x[n + a] - centre[a]);
        for (var b = 0; b < 3; b++) {
          _s[a * 3 + b] += d * _shape[i * 3 + b];
        }
      }
    }
    for (var it = 0; it < 30; it++) {
      _turn();
      var ox = 0.0, oy = 0.0, oz = 0.0, dot = 0.0;
      for (var b = 0; b < 3; b++) {
        final rx = _m[b], ry = _m[3 + b], rz = _m[6 + b], ax = _s[b], ay = _s[3 + b], az = _s[6 + b];
        ox += ry * az - rz * ay;
        oy += rz * ax - rx * az;
        oz += rx * ay - ry * ax;
        dot += rx * ax + ry * ay + rz * az;
      }
      final f = 1 / (dot.abs() + 1e-9);
      ox *= f;
      oy *= f;
      oz *= f;
      final angle = math.sqrt(ox * ox + oy * oy + oz * oz);
      if (angle < 1e-9) break;
      final si = math.sin(angle / 2) / angle, c = math.cos(angle / 2);
      final px = ox * si, py = oy * si, pz = oz * si;
      final w = c * _qw - px * _qx - py * _qy - pz * _qz, i = c * _qx + px * _qw + py * _qz - pz * _qy;
      final j = c * _qy - px * _qz + py * _qw + pz * _qx, k = c * _qz + px * _qy - py * _qx + pz * _qw;
      final l = math.sqrt(w * w + i * i + j * j + k * k);
      _qw = w / l;
      _qx = i / l;
      _qy = j / l;
      _qz = k / l;
    }
    _turn();
    double goal(int i, int a) =>
        centre[a] + _m[a * 3] * _shape[i * 3] + _m[a * 3 + 1] * _shape[i * 3 + 1] + _m[a * 3 + 2] * _shape[i * 3 + 2];
    var most = 0.0;
    for (var i = 0; i < nodes.length; i++) {
      var d2 = 0.0;
      for (var a = 0; a < 3; a++) {
        final d = goal(i, a) - x[nodes[i] * 3 + a];
        d2 += d * d;
      }
      most = math.max(most, d2);
    }
    if (most <= 1e-6) return;
    for (var i = 0; i < nodes.length; i++) {
      for (var a = 0; a < 3; a++) {
        x[nodes[i] * 3 + a] = goal(i, a);
      }
    }
  }

  @override
  void plastic(Soft s, double dt) {}

  @override
  double plasticStrain() => 0;
}

class Plane {
  final double nx, ny, nz, d, mu;
  const Plane(this.nx, this.ny, this.nz, this.d, this.mu);
  double dist(double x, double y, double z) => nx * x + ny * y + nz * z - d;
  Plane sunk(double by) => Plane(nx, ny, nz, d + by, mu);
}

abstract class Obstacle {
  Plane? planeFor(double x, double y, double z, double margin);
  Mover? get mover => null;

  // Corners of the other body that press into this one: the point of this lattice, the plane, and the corner.
  Iterable<(ContactPoint, Plane, List<double>)> corners(double margin) => const [];
}

class Mover {
  final double invMass;
  final List<double> invInertia;
  final Float64List at, turn = Float64List.fromList([0, 0, 0, 1]), vel, spin;
  late final Float64List at0 = Float64List.fromList(at), turn0 = Float64List.fromList(turn);
  Mover(this.invMass, this.invInertia, List<double> at, List<double> vel, List<double> spin)
      : at = Float64List.fromList(at),
        vel = Float64List.fromList(vel),
        spin = Float64List.fromList(spin);

  double get speed => math.sqrt(vel[0] * vel[0] + vel[1] * vel[1] + vel[2] * vel[2]);

  static List<double> rotate(List<double> q, List<double> v) {
    final tx = 2 * (q[1] * v[2] - q[2] * v[1]),
        ty = 2 * (q[2] * v[0] - q[0] * v[2]),
        tz = 2 * (q[0] * v[1] - q[1] * v[0]);
    return [
      v[0] + q[3] * tx + q[1] * tz - q[2] * ty,
      v[1] + q[3] * ty + q[2] * tx - q[0] * tz,
      v[2] + q[3] * tz + q[0] * ty - q[1] * tx,
    ];
  }

  static List<double> unrotate(List<double> q, List<double> v) => rotate([-q[0], -q[1], -q[2], q[3]], v);

  List<double> spinFrom(double x, double y, double z) {
    final m = invInertia;
    return [m[0] * x + m[1] * y + m[2] * z, m[3] * x + m[4] * y + m[5] * z, m[6] * x + m[7] * y + m[8] * z];
  }

  void _spinBy(double x, double y, double z) {
    final a = turn[0], b = turn[1], c = turn[2], w = turn[3];
    turn[0] = a + 0.5 * (x * w + y * c - z * b);
    turn[1] = b + 0.5 * (y * w + z * a - x * c);
    turn[2] = c + 0.5 * (z * w + x * b - y * a);
    turn[3] = w - 0.5 * (x * a + y * b + z * c);
    final l = 1 / math.sqrt(turn[0] * turn[0] + turn[1] * turn[1] + turn[2] * turn[2] + turn[3] * turn[3]);
    for (var i = 0; i < 4; i++) {
      turn[i] *= l;
    }
  }

  void predict(double h) {
    at0.setAll(0, at);
    turn0.setAll(0, turn);
    for (var i = 0; i < 3; i++) {
      at[i] += vel[i] * h;
    }
    _spinBy(spin[0] * h, spin[1] * h, spin[2] * h);
  }

  void readSpeed(double h, double top) {
    for (var i = 0; i < 3; i++) {
      vel[i] = ((at[i] - at0[i]) / h).clamp(-top, top).toDouble();
    }
    final a = turn, b = turn0, s = 2 / h * (a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3] < 0 ? -1 : 1);
    spin[0] = s * (a[0] * b[3] - a[3] * b[0] - a[1] * b[2] + a[2] * b[1]);
    spin[1] = s * (a[1] * b[3] - a[3] * b[1] - a[2] * b[0] + a[0] * b[2]);
    spin[2] = s * (a[2] * b[3] - a[3] * b[2] - a[0] * b[1] + a[1] * b[0]);
  }

  double give(List<double> arm, double x, double y, double z) {
    final cx = arm[1] * z - arm[2] * y, cy = arm[2] * x - arm[0] * z, cz = arm[0] * y - arm[1] * x;
    final s = spinFrom(cx, cy, cz);
    return invMass + s[0] * cx + s[1] * cy + s[2] * cz;
  }

  void shove(List<double> arm, double x, double y, double z) {
    at[0] += invMass * x;
    at[1] += invMass * y;
    at[2] += invMass * z;
    final s = spinFrom(arm[1] * z - arm[2] * y, arm[2] * x - arm[0] * z, arm[0] * y - arm[1] * x);
    _spinBy(s[0], s[1], s[2]);
  }
}

class WallObstacle extends Obstacle {
  final Plane p;
  WallObstacle(this.p);
  @override
  Plane? planeFor(double x, double y, double z, double margin) => p.dist(x, y, z) < margin ? p : null;
}

class PoleObstacle extends Obstacle {
  final double cx, cy, radius, mu;
  PoleObstacle(this.cx, this.cy, this.radius, this.mu);
  @override
  Plane? planeFor(double x, double y, double z, double margin) {
    final dx = x - cx, dy = y - cy;
    final l = math.sqrt(dx * dx + dy * dy);
    if (l - radius >= margin || l < 1e-9) return null;
    final nx = dx / l, ny = dy / l;
    return Plane(nx, ny, 0, nx * cx + ny * cy + radius, mu);
  }
}

// From the shell of a part to its outer skin, in the axes of one of its quads.
class Reach {
  final List<int> quad;
  final List<double> offset;
  const Reach(this.quad, this.offset);

  factory Reach.of(List<int> quad, Float64List rest, List<double> off) =>
      Reach(quad, [for (final a in _axes(quad, rest)) a[0] * off[0] + a[1] * off[1] + a[2] * off[2]]);

  static final Float64List _out = Float64List(3);

  // The answer is overwritten by the next call.
  List<double> at(Float64List x) {
    final a = quad[0] * 3, b = quad[1] * 3, c = quad[2] * 3, d = quad[3] * 3;
    var ux = x[c] + x[d] - x[a] - x[b],
        uy = x[c + 1] + x[d + 1] - x[a + 1] - x[b + 1],
        uz = x[c + 2] + x[d + 2] - x[a + 2] - x[b + 2];
    final lu = 1 / math.max(math.sqrt(ux * ux + uy * uy + uz * uz), 1e-12);
    ux *= lu;
    uy *= lu;
    uz *= lu;
    final vx = x[b] + x[d] - x[a] - x[c],
        vy = x[b + 1] + x[d + 1] - x[a + 1] - x[c + 1],
        vz = x[b + 2] + x[d + 2] - x[a + 2] - x[c + 2];
    var nx = uy * vz - uz * vy, ny = uz * vx - ux * vz, nz = ux * vy - uy * vx;
    final ln = 1 / math.max(math.sqrt(nx * nx + ny * ny + nz * nz), 1e-12);
    nx *= ln;
    ny *= ln;
    nz *= ln;
    final o = offset[0], p = offset[1], q = offset[2];
    _out[0] = o * ux + p * (ny * uz - nz * uy) + q * nx;
    _out[1] = o * uy + p * (nz * ux - nx * uz) + q * ny;
    _out[2] = o * uz + p * (nx * uy - ny * ux) + q * nz;
    return _out;
  }

  static List<List<double>> _axes(List<int> n, Float64List x) {
    double side(int to0, int to1, int from0, int from1, int q) =>
        x[n[to0] * 3 + q] + x[n[to1] * 3 + q] - x[n[from0] * 3 + q] - x[n[from1] * 3 + q];
    List<double> unit(List<double> v) {
      final l = math.max(math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]), 1e-12);
      return [for (final e in v) e / l];
    }

    List<double> cross(List<double> a, List<double> b) =>
        [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
    final u = unit([for (var q = 0; q < 3; q++) side(2, 3, 0, 1, q)]);
    final up = unit(cross(u, [for (var q = 0; q < 3; q++) side(1, 3, 0, 2, q)]));
    return [u, cross(up, u), up];
  }
}

class ContactPoint {
  final Reach? reach;
  final Int32List nodes;
  final List<int> bytes;
  final String part;
  late final Float64List weights;
  late final Float64List shares;
  late final double sum;
  RigidBlock? block;
  ContactPoint(List<int> nodes, this.bytes, [this.reach, this.part = '']) : nodes = Int32List.fromList(nodes);

  void bind(Float64List invMass) {
    weights = Float64List.fromList([for (final b in bytes) b / 255]);
    var s = 0.0;
    for (var k = 0; k < nodes.length; k++) {
      s += weights[k] * weights[k] * invMass[nodes[k]];
    }
    sum = s;
    shares = Float64List.fromList([for (var k = 0; k < nodes.length; k++) invMass[nodes[k]] * weights[k] / s]);
  }
}

class RigidMotion {
  final List<double> centre, velocity, spin;
  const RigidMotion(this.centre, this.velocity, this.spin);
}

class Contact {
  final ContactPoint cp;
  final Plane plane;
  final Mover? mover;
  late final List<double> spot, facing;
  double lambda = 0, mx = 0, my = 0, mz = 0;

  Contact(this.cp, this.plane, [this.mover, List<double> at = const [0, 0, 0]]) {
    final m = mover;
    if (m == null) return;
    final d = plane.dist(at[0], at[1], at[2]);
    spot = Mover.unrotate(
        m.turn, [at[0] - d * plane.nx - m.at[0], at[1] - d * plane.ny - m.at[1], at[2] - d * plane.nz - m.at[2]]);
    facing = Mover.unrotate(m.turn, [plane.nx, plane.ny, plane.nz]);
  }
}

class StepStats {
  int substeps = 0;
  int contacts = 0;
  int iterations = 0;
  bool bufferFull = false;
  final List<Contact> lastContacts = [];
  final Map<ContactPoint, double> lambdaSum = {};

  StepStats();

  factory StepStats.merge(List<StepStats> steps) {
    final out = StepStats();
    final latest = <ContactPoint, Contact>{};
    for (final s in steps) {
      out.substeps = math.max(out.substeps, s.substeps);
      out.contacts = math.max(out.contacts, s.contacts);
      out.iterations += s.iterations;
      out.bufferFull |= s.bufferFull;
      for (final c in s.lastContacts) {
        latest[c.cp] = c;
      }
      for (final e in s.lambdaSum.entries) {
        out.lambdaSum.update(e.key, (v) => v + e.value, ifAbsent: () => e.value);
      }
    }
    out.lastContacts.addAll(latest.values);
    return out;
  }
}

class Soft {
  final Cage cage;
  final Params p;
  late final Float64List x, x0, invMass;
  final List<Constraint> constraints = [];
  final List<ContactPoint> points = [];
  final List<RigidBlock> blocks = [];
  final List<Obstacle> obstacles = [];
  final List<Tie> ties = [];

  /// A set body has no springs left in it: only ties and contacts move it.
  bool isSet = false;
  int keepCounter = 0;

  // The share of an overlap that a contact takes out: none for a body, 0.01 for its parts.
  double overlapPush = 0;
  static const _deepest = 0.25;
  double pointSpeed = 0;

  Soft(this.cage, this.p, {List<Constraint> shell = const []}) {
    final n = cage.nodeCount;
    x = Float64List.fromList(cage.rest);
    x0 = Float64List(n * 3);
    invMass = Float64List(n);
    for (var i = 0; i < n; i++) {
      invMass[i] = 1 / cage.nodeMass[i];
    }
    constraints.addAll(shell.where((c) => c.type < 2));
    _buildHex();
    constraints.addAll(shell.where((c) => c.type > 2));
    _buildBlocks();
    _buildPoints();
  }

  void _buildHex() {
    final cap = p.v('hex.youngCap');
    final fallback = Yield(p.v('material.yieldMin'), p.v('material.yieldMax'), p.v('material.creep'));
    for (var c = 0; c < cage.cellCount; c++) {
      final rec = cage.records[c];
      final raw = cage.rawCells[c];
      if (rec != null) {
        constraints.add(HexCell(List<int>.from(raw), cage.rest, rec.volume, rec.young, rec.nu,
            Yield(rec.yieldMin, rec.yieldMax, rec.creep), cap));
      } else {
        constraints.add(HexCell(List<int>.from(raw), cage.rest, cage.cellVolume(c, cage.rest),
            math.pow(10, p.v('material.youngExp')).toDouble(), p.v('hex.poissonSlot'), fallback, cap));
      }
    }
  }

  void _buildBlocks() {
    for (final (c, cell) in constraints.whereType<HexCell>().indexed) {
      cell.rigid = (cage.records[c]?.young ?? 0) > 1e12;
    }
    _join();
  }

  // A cell that could not be turned right side out is rigid from then on, with the cells and folds its nodes hold.
  void _join() {
    final cells = constraints.whereType<HexCell>().toList();
    final held = <int>{};
    for (final cell in cells) {
      cell.rigid |= cell.flipped;
      cell.changed = false;
      if (cell.rigid) held.addAll(cell.nodes);
    }
    constraints.removeWhere(blocks.contains);
    blocks.clear();
    if (held.isNotEmpty) {
      _thicken(cells);
      for (final cell in cells) {
        cell.rigid |= cell.nodes.where(held.contains).length >= 7;
      }
      for (final fold in constraints.whereType<Fold>()) {
        fold.off |= fold.nodes.where(held.contains).length >= 3;
      }
      final groups = <List<HexCell>>[];
      for (final cell in cells.where((c) => c.rigid)) {
        final touching = [
          for (final g in groups)
            if (g.any((o) => o.nodes.where(cell.nodes.contains).length >= 4)) g
        ];
        groups
          ..removeWhere(touching.contains)
          ..add([cell, for (final g in touching) ...g]);
      }
      for (final g in groups) {
        blocks.add(RigidBlock({for (final c in g) ...c.nodes}, x, invMass));
      }
      constraints.addAll(blocks);
    }
    points.forEach(settle);
  }

  void _thicken(List<HexCell> cells) {
    for (var pass = 0; pass < 3; pass++) {
      for (final c in cells) {
        c.endStop(this);
      }
    }
  }

  void use(Iterable<ContactPoint> now) {
    points
      ..clear()
      ..addAll(now);
    points.forEach(settle);
  }

  void settle(ContactPoint cp) => cp.block = blocks.where((b) => cp.nodes.every(b.nodes.contains)).firstOrNull;

  void _refresh() {
    if (constraints.any((c) => c is HexCell && c.changed)) _join();
  }

  void _buildPoints() {
    final spacing = p.v('contact.faceSpacing');
    for (final s in cage.skin) {
      final (nodes, weights) = s.tie(cage.rawCells);
      points.add(ContactPoint(nodes, weights, null, s.part));
    }
    for (final layer in points.isEmpty ? cage.skins : const <List<Reach>?>[]) {
      points.addAll([
        for (var n = 0; n < cage.nodeCount; n++) ContactPoint([n], [255], layer?[n])
      ]);
      for (final face in cage.outerFaces()) {
        points.addAll([
          for (final cp in _facePoints(face, spacing))
            layer == null ? cp : ContactPoint(face, cp.bytes, _between(face, cp.bytes, layer))
        ]);
      }
    }
    for (final cp in points) {
      cp.bind(invMass);
      settle(cp);
    }
  }

  Reach _between(List<int> face, List<int> bytes, List<Reach> layer) {
    final off = List.filled(3, 0.0);
    for (final (k, n) in face.indexed) {
      final r = layer[n].at(cage.rest);
      for (var q = 0; q < 3; q++) {
        off[q] += bytes[k] / 255 * r[q];
      }
    }
    return Reach.of(face, cage.rest, off);
  }

  // Where each point is, then how far its outer skin reaches.
  Float64List _where = Float64List(0);

  void _locate() {
    if (_where.length != points.length * 6) _where = Float64List(points.length * 6);
    for (var i = 0; i < points.length; i++) {
      final cp = points[i], at = _mix(cp, x, _mixed), out = cp.reach?.at(x), o = i * 6;
      for (var q = 0; q < 3; q++) {
        _where[o + q] = at[q];
        _where[o + 3 + q] = out == null ? 0 : out[q];
      }
    }
  }

  // The outer skin meets the obstacle and the shell carries the push, so the plane is moved in by the reach.
  Plane? _meet(Obstacle o, int point, double margin) {
    final w = _where, i = point * 6, ox = w[i + 3], oy = w[i + 4], oz = w[i + 5];
    final b = o.planeFor(w[i] + ox, w[i + 1] + oy, w[i + 2] + oz, margin);
    return b == null || points[point].reach == null
        ? b
        : Plane(b.nx, b.ny, b.nz, b.d - ox * b.nx - oy * b.ny - oz * b.nz, b.mu);
  }

  List<ContactPoint> _facePoints(List<int> corners, double spacing) {
    if (spacing <= 0) {
      return [
        ContactPoint(corners, [63, 64, 64, 64])
      ];
    }
    int samples(int a, int b, int c, int d) =>
        math.max(1, (math.max(_restGap(corners[a], corners[b]), _restGap(corners[c], corners[d])) / spacing).ceil());
    final nu = samples(0, 1, 2, 3), nv = samples(0, 2, 1, 3);
    return [
      for (var i = 0; i < nu; i++)
        for (var j = 0; j < nv; j++) ContactPoint(corners, _faceBytes((i + 0.5) / nu, (j + 0.5) / nv))
    ];
  }

  double _restGap(int a, int b) {
    var sum = 0.0;
    for (var k = 0; k < 3; k++) {
      final d = cage.rest[a * 3 + k] - cage.rest[b * 3 + k];
      sum += d * d;
    }
    return math.sqrt(sum);
  }

  static List<int> _faceBytes(double u, double v) {
    final b = [(1 - u) * (1 - v), u * (1 - v), (1 - u) * v, u * v].map((w) => (w * 255).round()).toList();
    b[b.indexOf(b.reduce(math.max))] += 255 - b.reduce((a, c) => a + c);
    return b;
  }

  int counts(int type) => constraints.where((c) => c.type == type).length;

  static final _mixed = Float64List(3), _speed = Float64List(3);

  List<double> blend(ContactPoint cp, Float64List arr) => _mix(cp, arr, Float64List(3));

  static Float64List _mix(ContactPoint cp, Float64List arr, Float64List out) {
    final nodes = cp.nodes, weights = cp.weights;
    var x = 0.0, y = 0.0, z = 0.0;
    for (var k = 0; k < nodes.length; k++) {
      final i = nodes[k] * 3, w = weights[k];
      x += w * arr[i];
      y += w * arr[i + 1];
      z += w * arr[i + 2];
    }
    out[0] = x;
    out[1] = y;
    out[2] = z;
    return out;
  }

  int substepCount(double dt, double partSpeed) {
    final rate = math.max(
        _f32(p.v('substep.minHz')), _f32(p.v('substep.speedFactor') * _f32(_f32(partSpeed) + _f32(pointSpeed))));
    final count = _f32(_f32(dt) * rate).ceil();
    return math.max(1, math.min(p.v('substep.max').toInt(), count));
  }

  static final _single = Float32List(1);
  static double _f32(double v) {
    _single[0] = v;
    return _single[0];
  }

  // Returns the push along the normal on each point in N s; [onPush] gets the push of each contact with its friction.
  Map<ContactPoint, double> strike(Float64List v,
      {void Function(Obstacle o, ContactPoint cp, double jx, double jy, double jz)? onPush}) {
    _refresh();
    for (final b in blocks) {
      b.pose(x);
    }
    final hits = <Contact>[], owners = <Obstacle>[];
    final touch = p.v('contact.touch');
    _locate();
    for (var i = 0; i < points.length; i++) {
      for (final o in obstacles) {
        final plane = _meet(o, i, touch);
        if (plane == null) continue;
        hits.add(Contact(points[i], plane));
        owners.add(o);
      }
    }
    for (final o in obstacles) {
      for (final (cp, plane, _) in o.corners(touch)) {
        hits.add(Contact(cp, plane));
        owners.add(o);
      }
    }
    final push = Float64List(hits.length), rub = Float64List(hits.length * 3);
    for (var it = 0; it < p.v('contact.velocityIterations').toInt() && hits.isNotEmpty; it++) {
      for (var i = 0; i < hits.length; i++) {
        final cp = hits[i].cp, b = hits[i].plane;
        final u = _mix(cp, v, _speed);
        final total = math.max(0.0, push[i] - (u[0] * b.nx + u[1] * b.ny + u[2] * b.nz) / give(cp, b.nx, b.ny, b.nz)),
            dn = total - push[i];
        push[i] = total;
        kick(cp, v, dn * b.nx, dn * b.ny, dn * b.nz);
        final w = _mix(cp, v, _speed);
        final vn = w[0] * b.nx + w[1] * b.ny + w[2] * b.nz;
        final sx = w[0] - vn * b.nx, sy = w[1] - vn * b.ny, sz = w[2] - vn * b.nz;
        final slip = math.sqrt(sx * sx + sy * sy + sz * sz);
        final grip = slip > 1e-9 ? give(cp, sx / slip, sy / slip, sz / slip) : cp.sum;
        final tx = rub[i * 3] - sx / grip, ty = rub[i * 3 + 1] - sy / grip, tz = rub[i * 3 + 2] - sz / grip;
        final size = math.sqrt(tx * tx + ty * ty + tz * tz);
        final f = size > b.mu * total ? b.mu * total / size : 1.0;
        kick(cp, v, tx * f - rub[i * 3], ty * f - rub[i * 3 + 1], tz * f - rub[i * 3 + 2]);
        rub[i * 3] = tx * f;
        rub[i * 3 + 1] = ty * f;
        rub[i * 3 + 2] = tz * f;
      }
    }
    final out = <ContactPoint, double>{};
    for (var i = 0; i < hits.length; i++) {
      if (push[i] <= 0) continue;
      out.update(hits[i].cp, (q) => q + push[i], ifAbsent: () => push[i]);
      final n = hits[i].plane;
      onPush?.call(owners[i], hits[i].cp, push[i] * n.nx + rub[i * 3], push[i] * n.ny + rub[i * 3 + 1],
          push[i] * n.nz + rub[i * 3 + 2]);
    }
    return out;
  }

  // Speed gained per N s along the unit vector (x, y, z); blocks must be posed by [strike].
  double give(ContactPoint cp, double x, double y, double z) =>
      cp.block?.give(_mix(cp, this.x, _mixed), x, y, z) ?? cp.sum;

  void kick(ContactPoint cp, Float64List v, double x, double y, double z) {
    if (cp.block case final b?) return b.push(this.x, v, _mix(cp, this.x, _mixed), x, y, z);
    for (var j = 0; j < cp.nodes.length; j++) {
      final i = cp.nodes[j] * 3, s = cp.shares[j] * cp.sum;
      v[i] += s * x;
      v[i + 1] += s * y;
      v[i + 2] += s * z;
    }
  }

  // The nodes carry the whole motion of the car in [v]; [onPush] gets the impulse (N s) each obstacle gave a point.
  StepStats glide(Float64List v, double dt, double partSpeed,
      {void Function(Obstacle o, ContactPoint cp, double jx, double jy, double jz)? onPush}) {
    final stats = StepStats();
    _refresh();
    pointSpeed = _fastest(v);
    final n = substepCount(dt, partSpeed), h = dt / n, invH2 = 1 / (h * h);
    stats.substeps = n;
    final cap = math.max(1, p.v('contact.bufferCap').toInt() ~/ n);
    final movers = [for (final o in obstacles) o.mover].nonNulls.toList();
    final latest = <ContactPoint, Contact>{};
    final cells = constraints.whereType<HexCell>().toList();
    for (final c in cells) {
      c.unfold(x);
    }
    for (final c in cells) {
      c.calm(x, v, h);
    }
    final top = p.v('node.maxSpeed');
    final (contacts, owners) = _gather(dt, cap);
    stats
      ..contacts = contacts.length
      ..bufferFull = contacts.length >= cap;
    for (var s = 0; s < n; s++) {
      x0.setAll(0, x);
      for (final c in contacts) {
        c.lambda = c.mx = c.my = c.mz = 0;
      }
      for (var i = 0; i < x.length; i++) {
        x[i] += v[i] * h;
      }
      for (final m in movers) {
        m.predict(h);
      }
      for (final t in ties) {
        t.aim((s + 1) / n);
      }
      stats.iterations += _solve(contacts, invH2);
      _thicken(cells);
      if (!isSet) {
        for (final c in constraints) {
          c.plastic(this, h);
        }
      }
      _keepOutside(contacts);
      for (var i = 0; i < x.length; i++) {
        v[i] = ((x[i] - x0[i]) / h).clamp(-top, top).toDouble();
      }
      for (final m in movers) {
        m.readSpeed(h, top);
      }
      for (final (i, c) in contacts.indexed) {
        if (c.lambda <= 0) continue;
        stats.lambdaSum.update(c.cp, (q) => q + c.lambda / h, ifAbsent: () => c.lambda / h);
        latest[c.cp] = c;
        onPush?.call(owners[i], c.cp, c.mx / h, c.my / h, c.mz / h);
      }
    }
    for (final t in ties) {
      t.settle(this, h);
    }
    stats.lastContacts.addAll(latest.values);
    pointSpeed = _fastest(v);
    return stats;
  }

  // Once per part step: the inner steps share the planes.
  (List<Contact>, List<Obstacle>) _gather(double dt, int cap) {
    final contacts = <Contact>[], owners = <Obstacle>[];
    void add(Obstacle o, ContactPoint cp, List<double> at, Plane plane) {
      if (contacts.length >= cap) return;
      final deep = math.min(-plane.dist(at[0], at[1], at[2]), _deepest);
      contacts.add(Contact(
          cp, deep > 0 ? plane.sunk(plane.dist(at[0], at[1], at[2]) + overlapPush * deep) : plane, o.mover, at));
      owners.add(o);
    }

    _locate();
    for (final o in obstacles) {
      final margin = p.v('contact.margin') + (pointSpeed + (o.mover?.speed ?? 0)) * dt;
      for (var i = 0; i < points.length; i++) {
        final plane = _meet(o, i, margin);
        if (plane != null) add(o, points[i], _where.sublist(i * 6, i * 6 + 3), plane);
      }
      for (final (cp, plane, corner) in o.corners(margin)) {
        add(o, cp, corner, plane);
      }
    }
    return (contacts, owners);
  }

  static double _fastest(Float64List v) {
    var best = 0.0;
    for (var i = 0; i < v.length; i += 3) {
      best = math.max(best, v[i] * v[i] + v[i + 1] * v[i + 1] + v[i + 2] * v[i + 2]);
    }
    return math.sqrt(best);
  }

  // The car moves as the mass-weighted mean of its nodes and spins as their angular momentum over their inertia, with
  // 0.001 on the diagonal when the determinant is at most 0.001.
  RigidMotion motion(Float64List v) {
    final n = cage.nodeCount;
    var kg = 0.0;
    final c = Float64List(3), u = Float64List(3);
    for (var i = 0; i < n; i++) {
      final m = 1 / invMass[i];
      kg += m;
      for (var k = 0; k < 3; k++) {
        c[k] += m * x[i * 3 + k];
        u[k] += m * v[i * 3 + k];
      }
    }
    for (var k = 0; k < 3; k++) {
      c[k] /= kg;
      u[k] /= kg;
    }
    var xx = 0.0, yy = 0.0, zz = 0.0, xy = 0.0, xz = 0.0, yz = 0.0, lx = 0.0, ly = 0.0, lz = 0.0;
    for (var i = 0; i < n; i++) {
      final m = 1 / invMass[i];
      final a = x[i * 3] - c[0], b = x[i * 3 + 1] - c[1], d = x[i * 3 + 2] - c[2];
      final e = v[i * 3] - u[0], f = v[i * 3 + 1] - u[1], g = v[i * 3 + 2] - u[2];
      xx += m * (b * b + d * d);
      yy += m * (a * a + d * d);
      zz += m * (a * a + b * b);
      xy -= m * a * b;
      xz -= m * a * d;
      yz -= m * b * d;
      lx += m * (b * g - d * f);
      ly += m * (d * e - a * g);
      lz += m * (a * f - b * e);
    }
    double det() => xx * (yy * zz - yz * yz) - xy * (xy * zz - yz * xz) + xz * (xy * yz - yy * xz);
    if (det() <= 0.001) {
      xx += 0.001;
      yy += 0.001;
      zz += 0.001;
    }
    final q = 1 / det();
    return RigidMotion(c, u, [
      q * ((yy * zz - yz * yz) * lx + (xz * yz - xy * zz) * ly + (xy * yz - xz * yy) * lz),
      q * ((xz * yz - xy * zz) * lx + (xx * zz - xz * xz) * ly + (xy * xz - xx * yz) * lz),
      q * ((xy * yz - xz * yy) * lx + (xy * xz - xx * yz) * ly + (xx * yy - xy * xy) * lz),
    ]);
  }

  int _solve(List<Contact> contacts, double invH2) {
    final maxIt = p.v('solver.iterations').toInt(), minIt = p.v('solver.minIterations').toInt();
    final tol = p.v('solver.tolerance');
    for (final c in constraints) {
      c.resetLambda();
    }
    for (final t in ties) {
      t.solve(this, invH2);
    }
    final saved = Float64List(x.length);
    for (var it = 0; it < maxIt; it++) {
      final test = it < maxIt - 1 && it >= minIt - 1;
      if (test) saved.setAll(0, x);
      if (!isSet) {
        for (final c in constraints) {
          c.solve(this, invH2);
        }
      }
      for (final t in ties) {
        t.solve(this, invH2);
      }
      for (final c in contacts) {
        c.mover == null ? _solveContact(c) : _solveMover(c, c.mover!);
      }
      if (test) {
        var change = 0.0;
        for (var i = 0; i < x.length; i++) {
          final d = x[i] - saved[i];
          change += d * d;
        }
        if (change <= tol) return it + 1;
      }
    }
    return maxIt;
  }

  void _solveContact(Contact c) {
    final cp = c.cp, b = c.plane, nodes = cp.nodes, weights = cp.weights;
    final nx = b.nx, ny = b.ny, nz = b.nz;
    var ax = 0.0, ay = 0.0, az = 0.0, bx = 0.0, by = 0.0, bz = 0.0;
    for (var k = 0; k < nodes.length; k++) {
      final i = nodes[k] * 3, w = weights[k];
      ax += w * x0[i];
      ay += w * x0[i + 1];
      az += w * x0[i + 2];
      bx += w * x[i];
      by += w * x[i + 1];
      bz += w * x[i + 2];
    }
    final before = nx * ax + ny * ay + nz * az - b.d, after = nx * bx + ny * by + nz * bz - b.d;
    final sunk = before < 0 ? before : 0.0, depth = sunk - after;
    if (sunk == 0 && depth <= 0) return;
    // The start and the end both move out by [sunk]; what is still inside after that is the push.
    var ex = -sunk * nx, ey = -sunk * ny, ez = -sunk * nz;
    final sx = ex, sy = ey, sz = ez;
    if (depth > 0) {
      c.lambda += depth / cp.sum;
      ex += depth * nx;
      ey += depth * ny;
      ez += depth * nz;
      var tx = bx + ex - ax - sx, ty = by + ey - ay - sy, tz = bz + ez - az - sz;
      final along = tx * nx + ty * ny + tz * nz;
      tx -= along * nx;
      ty -= along * ny;
      tz -= along * nz;
      final f = math.min(1.0, depth * b.mu / (math.sqrt(tx * tx + ty * ty + tz * tz) + 1e-12));
      ex -= tx * f;
      ey -= ty * f;
      ez -= tz * f;
    }
    c.mx += (ex - sx) / cp.sum;
    c.my += (ey - sy) / cp.sum;
    c.mz += (ez - sz) / cp.sum;
    for (var k = 0; k < nodes.length; k++) {
      final i = nodes[k] * 3, h = cp.shares[k];
      x0[i] += h * sx;
      x0[i + 1] += h * sy;
      x0[i + 2] += h * sz;
      x[i] += h * ex;
      x[i + 1] += h * ey;
      x[i + 2] += h * ez;
    }
  }

  // Node point against a body of finite weight. Both give way by their share; only the new pose turns.
  void _solveMover(Contact c, Mover m) {
    final cp = c.cp;
    final p0 = blend(cp, x0), q0 = blend(cp, x);
    final pS = [...p0], qF = [...q0];
    final n0 = Mover.rotate(m.turn0, c.facing), s0 = Mover.rotate(m.turn0, c.spot);
    var d = 0.0;
    for (var k = 0; k < 3; k++) {
      d += (p0[k] - m.at0[k] - s0[k]) * n0[k];
    }
    if (d < 0) {
      final j = -d / (cp.sum + m.invMass);
      for (var k = 0; k < 3; k++) {
        pS[k] += j * cp.sum * n0[k];
        qF[k] += j * cp.sum * n0[k];
        m.at0[k] -= j * m.invMass * n0[k];
        m.at[k] -= j * m.invMass * n0[k];
      }
    }
    final n = Mover.rotate(m.turn, c.facing), arm = Mover.rotate(m.turn, c.spot);
    d = 0;
    for (var k = 0; k < 3; k++) {
      d += (qF[k] - m.at[k] - arm[k]) * n[k];
    }
    if (d < 0) {
      final push = -d / (cp.sum + m.give(arm, n[0], n[1], n[2]));
      c.lambda += push;
      for (var k = 0; k < 3; k++) {
        qF[k] += push * cp.sum * n[k];
      }
      m.shove(arm, -push * n[0], -push * n[1], -push * n[2]);
      final moved = Mover.rotate(m.turn, c.spot);
      final slip = [for (var k = 0; k < 3; k++) qF[k] - pS[k] - (m.at[k] + moved[k] - m.at0[k] - s0[k])];
      final along = slip[0] * n[0] + slip[1] * n[1] + slip[2] * n[2];
      for (var k = 0; k < 3; k++) {
        slip[k] -= along * n[k];
      }
      final size = math.sqrt(slip[0] * slip[0] + slip[1] * slip[1] + slip[2] * slip[2]);
      if (size > 1e-6) {
        final give = cp.sum + m.give(arm, slip[0] / size, slip[1] / size, slip[2] / size);
        final j = math.min(c.plane.mu * push, size / give) / size;
        for (var k = 0; k < 3; k++) {
          qF[k] -= j * cp.sum * slip[k];
        }
        m.shove(arm, j * slip[0], j * slip[1], j * slip[2]);
      }
    }
    _place(c, p0, q0, pS, qF);
  }

  void _place(Contact c, List<double> p0, List<double> q0, List<double> pS, List<double> qF) {
    final cp = c.cp;
    c.mx += (qF[0] - q0[0] - pS[0] + p0[0]) / cp.sum;
    c.my += (qF[1] - q0[1] - pS[1] + p0[1]) / cp.sum;
    c.mz += (qF[2] - q0[2] - pS[2] + p0[2]) / cp.sum;
    for (var k = 0; k < cp.nodes.length; k++) {
      final i = cp.nodes[k];
      final sh = cp.shares[k];
      for (var q = 0; q < 3; q++) {
        x0[i * 3 + q] += sh * (pS[q] - p0[q]);
        x[i * 3 + q] += sh * (qF[q] - q0[q]);
      }
    }
  }

  static const _slack = 0.01;

  void _keepOutside(List<Contact> contacts) {
    if (keepCounter < 0) return;
    var any = false;
    for (final c in contacts) {
      if (c.cp.nodes.length != 1 || c.mover != null) continue;
      final i = c.cp.nodes.first;
      final pl = c.plane;
      final d = pl.dist(x[i * 3], x[i * 3 + 1], x[i * 3 + 2]) + _slack;
      if (d < 0) {
        for (final to in [x0, x]) {
          to[i * 3] -= d * pl.nx;
          to[i * 3 + 1] -= d * pl.ny;
          to[i * 3 + 2] -= d * pl.nz;
        }
        any = true;
      }
    }
    if (any) {
      keepCounter++;
      if (keepCounter > p.v('keep.maxSteps')) keepCounter = -1;
    } else if (keepCounter > 0) {
      keepCounter = -1;
    }
  }
}

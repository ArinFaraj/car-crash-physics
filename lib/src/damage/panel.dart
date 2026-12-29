import 'dart:math' as math;
import 'dart:typed_data';

import 'analysis.dart';
import 'cage.dart';
import 'crash_rules.dart';
import 'mount.dart';
import 'params.dart';
import 'solver.dart';

// Four springs along the edges, then two across, each group solved from one set of positions.

class QuadSheet implements Constraint {
  @override
  int get type => 1;
  @override
  final Int32List nodes;
  final Yield y;
  final double compliance;
  final Float64List _inv = Float64List(6), r = Float64List(6), lambda = Float64List(6), _move = Float64List(12);

  static const _springs = [(0, 2), (3, 1), (2, 3), (1, 0), (0, 3), (2, 1)];

  QuadSheet(List<int> nodes, Float64List rest, double size, double young, double youngCap, this.y)
      : nodes = Int32List.fromList(nodes),
        compliance = 4 / (math.min(young, youngCap) * size) {
    for (final (i, (a, b)) in _springs.indexed) {
      _inv[i] = 1 / _gap(rest, a, b);
    }
  }

  double _gap(Float64List x, int a, int b) {
    final i = nodes[a] * 3, j = nodes[b] * 3;
    final dx = x[i] - x[j], dy = x[i + 1] - x[j + 1], dz = x[i + 2] - x[j + 2];
    return math.sqrt(dx * dx + dy * dy + dz * dz);
  }

  double strain(Float64List x, int spring) => _gap(x, _springs[spring].$1, _springs[spring].$2) * _inv[spring] - 1;

  @override
  void resetLambda() => lambda.fillRange(0, 6, 0);

  @override
  void solve(Soft s, double invH2) {
    _solve(s, invH2, 0, 4);
    _solve(s, invH2, 4, 6);
  }

  void _solve(Soft s, double invH2, int from, int to) {
    final x = s.x, w = s.invMass, alpha = math.max(compliance * invH2, 1e-18);
    _move.fillRange(0, 12, 0);
    for (var i = from; i < to; i++) {
      final (a, b) = _springs[i];
      final na = nodes[a], nb = nodes[b], len = _gap(x, a, b);
      final dl = -(len * _inv[i] - 1 - r[i] + alpha * lambda[i]) / ((w[na] + w[nb]) * _inv[i] * _inv[i] + alpha);
      lambda[i] += dl;
      final k = dl * _inv[i] / math.max(len, 1e-6);
      for (var q = 0; q < 3; q++) {
        final d = (x[na * 3 + q] - x[nb * 3 + q]) * k;
        _move[a * 3 + q] += w[na] * d;
        _move[b * 3 + q] -= w[nb] * d;
      }
    }
    for (var i = 0; i < 12; i++) {
      x[nodes[i ~/ 3] * 3 + i % 3] += _move[i];
    }
  }

  @override
  void plastic(Soft s, double dt) {
    for (var i = 0; i < 6; i++) {
      r[i] = y.update(r[i], strain(s.x, i), dt);
    }
  }

  @override
  void adopt(Float64List x) => r.fillRange(0, 6, 0);

  void keep(Float64List x) {
    for (var i = 0; i < 6; i++) {
      r[i] = strain(x, i);
    }
  }

  @override
  double plasticStrain() => [for (final v in r) v.abs()].reduce((a, b) => a + b) / 6;
}

// Holds one diagonal of a quad against the other along the normal.
class QuadTwist implements Constraint {
  @override
  int get type => 6;
  @override
  final Int32List nodes;
  final double size, rest, compliance;
  double r = 0, lambda = 0, value = 0;
  final Float64List _n = Float64List(3);

  static const _yield = Yield(0.05, 100, 10000);
  static const _side = [1.0, -1.0, -1.0, 1.0];

  QuadTwist(List<int> nodes, this.size, this.rest, this.compliance) : nodes = Int32List.fromList(nodes);

  double? measure(Float64List x) {
    final a = nodes[0] * 3, b = nodes[1] * 3, c = nodes[2] * 3, d = nodes[3] * 3;
    final ux = x[d] - x[a], uy = x[d + 1] - x[a + 1], uz = x[d + 2] - x[a + 2];
    final vx = x[b] - x[c], vy = x[b + 1] - x[c + 1], vz = x[b + 2] - x[c + 2];
    _n[0] = uy * vz - uz * vy;
    _n[1] = uz * vx - ux * vz;
    _n[2] = ux * vy - uy * vx;
    final l2 = _n[0] * _n[0] + _n[1] * _n[1] + _n[2] * _n[2];
    if (l2 <= 1e-5) return null;
    var gap = 0.0;
    for (var q = 0; q < 3; q++) {
      _n[q] /= math.sqrt(l2);
      gap += 0.5 * (x[a + q] + x[d + q] - x[b + q] - x[c + q]) * _n[q];
    }
    return (gap - rest) / math.sqrt(size);
  }

  @override
  void resetLambda() => lambda = 0;

  @override
  void solve(Soft s, double invH2) {
    final m = measure(s.x);
    if (m == null) return;
    value = m;
    final w = s.invMass, alpha = math.max(compliance * invH2 / size, 1e-18);
    final sum = w[nodes[0]] + w[nodes[1]] + w[nodes[2]] + w[nodes[3]];
    final dl = (r - m - alpha * lambda) / (alpha + sum / size);
    lambda += dl;
    for (var i = 0; i < 4; i++) {
      final k = _side[i] * 0.5 / math.sqrt(size) * w[nodes[i]] * dl;
      for (var q = 0; q < 3; q++) {
        s.x[nodes[i] * 3 + q] += k * _n[q];
      }
    }
  }

  @override
  void plastic(Soft s, double dt) => r = _yield.update(r, value, dt);

  @override
  void adopt(Float64List x) => r = (measure(x) ?? 0).clamp(-100.0, 100.0).toDouble();

  @override
  double plasticStrain() => 0;
}

class PinRecord {
  final List<int> nodes;
  final List<double> weights, axes, offset, frame;
  final int cell;
  final double give, giveWorn, floor, strength;
  const PinRecord(this.nodes, this.weights, this.axes, this.offset, this.cell, this.frame, this.give, this.giveWorn,
      this.floor, this.strength);
}

// Ties a point and a frame of the panel to a cell of the body. The body feels nothing back.
class SheetPin implements Tie {
  static const _overturned = 5 * math.pi / 6;

  final PinRecord record;
  final Pin wear;
  final List<int> cell;
  final Float64List _lambda = Float64List(3), _turn = Float64List(3);
  final Float64List _own = Float64List(12), _held = Float64List(12), _corners = Float64List(24);
  late final double _k, _inertia;
  late Float64List _from, _to;
  Float64List? _seat;

  SheetPin(this.record, this.cell, Float64List rest, Float64List invMass) : wear = Pin(record.strength, record.floor) {
    var k = 0.0;
    for (final (i, n) in record.nodes.indexed) {
      k += record.weights[i] * record.weights[i] * invMass[n];
    }
    _k = k;
    _inertia = k / (0.4 * _span2(rest));
  }

  // Mean squared edge length per direction, the largest one counts.
  double _span2(Float64List x) {
    final n = record.nodes.length;
    var best = 0.0;
    for (var bit = 1; bit < n; bit <<= 1) {
      var sum = 0.0;
      for (var i = 0; i < n; i++) {
        if (i & bit != 0) continue;
        for (var q = 0; q < 3; q++) {
          final d = x[record.nodes[i] * 3 + q] - x[record.nodes[i | bit] * 3 + q];
          sum += d * d;
        }
      }
      best = math.max(best, sum / (n / 2));
    }
    return best;
  }

  void follow(Float64List from, Float64List to) {
    _from = from;
    _to = to;
  }

  @override
  void aim(double t) {
    for (var i = 0; i < 8; i++) {
      for (var q = 0; q < 3; q++) {
        final n = cell[i] * 3 + q;
        _corners[i * 3 + q] = _from[n] + t * (_to[n] - _from[n]);
      }
    }
    final f = record.frame;
    final u = [f[3], f[7], f[11]];
    _frame(_corners, const [0, 1, 2, 3, 4, 5, 6, 7], u, [f[0], f[1], f[2], f[4], f[5], f[6], f[8], f[9], f[10]], _held);
    if (_seat case final seat?) {
      final base = Float64List.fromList(_held);
      for (var r = 0; r < 12; r += 3) {
        for (var q = 0; q < 3; q++) {
          _held[r + q] =
              seat[r] * base[q] + seat[r + 1] * base[3 + q] + seat[r + 2] * base[6 + q] + (r == 9 ? base[9 + q] : 0);
        }
      }
    }
    _lambda.fillRange(0, 3, 0);
    _turn.fillRange(0, 3, 0);
  }

  // The metal around a pin stays bent: from now on the pin holds the part where it is. Too far out, the pin has torn.
  static const _torn = 0.12;
  void reseat(Float64List x) {
    if (wear.broken) return;
    _seat = null;
    aim(0);
    _readOwn(x);
    final seat = Float64List(12);
    for (var r = 0; r < 12; r += 3) {
      for (var a = 0; a < 9; a += 3) {
        for (var q = 0; q < 3; q++) {
          seat[r + a ~/ 3] += (_own[r + q] - (r == 9 ? _held[9 + q] : 0)) * _held[a + q];
        }
      }
    }
    if (seat[9] * seat[9] + seat[10] * seat[10] + seat[11] * seat[11] > _torn * _torn) return wear.snap();
    _seat = seat;
  }

  // Axes in 0..8 and the point in 9..11. The highest bit of a corner is the first coordinate.
  static void _frame(Float64List x, List<int> nodes, List<double> u, List<double> rows, Float64List out) {
    final n = nodes.length, dims = n == 8 ? 3 : 2;
    final d = _basis..fillRange(0, 9, 0);
    final flat = dims == 2, ua = u[0], ub = u[1], uc = flat ? 0.0 : u[2];
    var px = 0.0, py = 0.0, pz = 0.0;
    for (var i = 0; i < n; i++) {
      final a = (i >> (dims - 1)) & 1 == 1, b = (i >> (dims - 2)) & 1 == 1, c = !flat && i & 1 == 1;
      final wa = a ? ua : 1 - ua, wb = b ? ub : 1 - ub, wc = c ? uc : 1 - uc;
      final da = (a ? 1 : -1) * wb * wc, db = (b ? 1 : -1) * wa * wc, dc = (c ? 1 : -1) * wa * wb, w = wa * wb * wc;
      final o = nodes[i] * 3, x0 = x[o], x1 = x[o + 1], x2 = x[o + 2];
      d[0] += da * x0;
      d[1] += da * x1;
      d[2] += da * x2;
      d[3] += db * x0;
      d[4] += db * x1;
      d[5] += db * x2;
      d[6] += dc * x0;
      d[7] += dc * x1;
      d[8] += dc * x2;
      px += w * x0;
      py += w * x1;
      pz += w * x2;
    }
    out[9] = px;
    out[10] = py;
    out[11] = pz;
    if (dims == 2) {
      d[6] = d[1] * d[5] - d[2] * d[4];
      d[7] = d[2] * d[3] - d[0] * d[5];
      d[8] = d[0] * d[4] - d[1] * d[3];
    }
    for (var r = 0; r < 3; r++) {
      for (var q = 0; q < 3; q++) {
        out[r * 3 + q] = rows[r * 3] * d[q] + rows[r * 3 + 1] * d[3 + q] + rows[r * 3 + 2] * d[6 + q];
      }
    }
    _square(out);
  }

  static final Float64List _basis = Float64List(9);

  // The second axis stays, the third is square to the first two, the first follows from both.
  static void _square(Float64List m) {
    void cross(int a, int b, int to) {
      final x = m[a + 1] * m[b + 2] - m[a + 2] * m[b + 1];
      final y = m[a + 2] * m[b] - m[a] * m[b + 2];
      final z = m[a] * m[b + 1] - m[a + 1] * m[b];
      final l = math.max(math.sqrt(x * x + y * y + z * z), 1e-12);
      m[to] = x / l;
      m[to + 1] = y / l;
      m[to + 2] = z / l;
    }

    cross(0, 3, 6);
    cross(3, 6, 0);
    cross(6, 0, 3);
  }

  void _readOwn(Float64List x) {
    final w = record.weights;
    final u = record.nodes.length == 8
        ? [w[4] + w[5] + w[6] + w[7], w[2] + w[3] + w[6] + w[7], w[1] + w[3] + w[5] + w[7]]
        : [w[2] + w[3], w[1] + w[3]];
    _frame(x, record.nodes, u, record.axes, _own);
    for (var q = 0; q < 3; q++) {
      _own[9 + q] += record.offset[0] * _basis[q] + record.offset[1] * _basis[3 + q] + record.offset[2] * _basis[6 + q];
    }
  }

  // Rotation vector from the frame of the body to the frame of the panel.
  List<double> _twist() {
    final s = [0.0, 0.0, 0.0];
    var trace = 0.0;
    for (var r = 0; r < 9; r += 3) {
      for (var q = 0; q < 3; q++) {
        final a = (q + 1) % 3, b = (q + 2) % 3;
        s[q] += 0.5 * (_held[r + a] * _own[r + b] - _held[r + b] * _own[r + a]);
        trace += _held[r + q] * _own[r + q];
      }
    }
    final sin = math.sqrt(s[0] * s[0] + s[1] * s[1] + s[2] * s[2]);
    final angle = math.atan2(sin, (trace - 1) / 2);
    final k = sin < 1e-9 ? 1.0 : angle / sin;
    return [for (final v in s) v * k];
  }

  (double, double) gapTo(Float64List x) {
    _readOwn(x);
    final e = _twist();
    var gap = 0.0;
    for (var q = 0; q < 3; q++) {
      gap += (_own[9 + q] - _held[9 + q]) * (_own[9 + q] - _held[9 + q]);
    }
    return (math.sqrt(gap), math.sqrt(e[0] * e[0] + e[1] * e[1] + e[2] * e[2]));
  }

  @override
  void solve(Soft s, double invH2) {
    if (wear.broken) return;
    final x = s.x;
    _readOwn(x);
    final left = wear.ratio;
    final c = record.give >= record.giveWorn ? record.give : record.giveWorn + (record.give - record.giveWorn) * left;
    if (record.give >= 0) {
      final e = _twist(), alpha = math.max(c * invH2, 1e-18);
      for (var q = 0; q < 3; q++) {
        final d = -(alpha * _turn[q] + e[q]) / (alpha + _inertia);
        _turn[q] += d;
        e[q] = d * _inertia;
      }
      _rotate(x, e);
      _readOwn(x);
    }
    final most = wear.left / math.sqrt(invH2);
    final next = [for (var q = 0; q < 3; q++) _lambda[q] - (_own[9 + q] - _held[9 + q]) / _k];
    final size = math.sqrt(next[0] * next[0] + next[1] * next[1] + next[2] * next[2]);
    final cut = size > most ? most / size : 1.0;
    for (var q = 0; q < 3; q++) {
      final d = next[q] * cut - _lambda[q];
      _lambda[q] += d;
      for (final (i, n) in record.nodes.indexed) {
        x[n * 3 + q] += d * record.weights[i] * s.invMass[n];
      }
    }
  }

  void _rotate(Float64List x, List<double> by) {
    final angle = math.sqrt(by[0] * by[0] + by[1] * by[1] + by[2] * by[2]);
    if (angle < 1e-12) return;
    final a = by[0] / angle, b = by[1] / angle, c = by[2] / angle, sin = math.sin(angle), cos = 1 - math.cos(angle);
    for (final n in record.nodes) {
      final i = n * 3, px = x[i] - _own[9], py = x[i + 1] - _own[10], pz = x[i + 2] - _own[11];
      final dot = a * px + b * py + c * pz;
      x[i] += sin * (b * pz - c * py) + cos * (a * dot - px);
      x[i + 1] += sin * (c * px - a * pz) + cos * (b * dot - py);
      x[i + 2] += sin * (a * py - b * px) + cos * (c * dot - pz);
    }
  }

  @override
  void settle(Soft s, double h) {
    if (wear.broken) return;
    if (gapTo(s.x).$2 > _overturned) {
      wear.snap();
    } else {
      wear.load(math.sqrt(_lambda[0] * _lambda[0] + _lambda[1] * _lambda[1] + _lambda[2] * _lambda[2]) / h);
    }
  }
}

// The body under a part holds it up, so a bent part folds away from the body and not into it. A part that ended up deep
// in the body is let out slowly, or the push out would bend it long after the hit.
class SheetBed implements Tie {
  static const _sink = 0.004, _ease = 0.002;
  final Float64List _normal, _held;
  final void Function(Float64List body, Float64List out) _place;
  late Float64List _from, _to;
  final Float64List _a, _b, _start;

  SheetBed(this._normal, this._place)
      : _held = Float64List(_normal.length),
        _a = Float64List(_normal.length),
        _b = Float64List(_normal.length),
        _start = Float64List(_normal.length);

  void follow(Float64List from, Float64List to, Float64List x) {
    _from = from;
    _to = to;
    _start.setAll(0, x);
    _place(_from, _a);
    _place(_to, _b);
  }

  @override
  void aim(double t) {
    for (var i = 0; i < _held.length; i++) {
      _held[i] = _a[i] + t * (_b[i] - _a[i]);
    }
    for (var i = 0; i < _held.length; i += 3) {
      final n = _normal, x = _start;
      final deep = (_a[i] - x[i]) * n[i] + (_a[i + 1] - x[i + 1]) * n[i + 1] + (_a[i + 2] - x[i + 2]) * n[i + 2];
      if (deep <= _sink + _ease) continue;
      for (var q = 0; q < 3; q++) {
        _held[i + q] -= (deep - _sink - _ease) * n[i + q];
      }
    }
  }

  @override
  void solve(Soft s, double invH2) {
    final x = s.x, n = _normal;
    for (var i = 0; i < x.length; i += 3) {
      final up = (x[i] - _held[i]) * n[i] + (x[i + 1] - _held[i + 1]) * n[i + 1] + (x[i + 2] - _held[i + 2]) * n[i + 2];
      if (up >= -_sink) continue;
      for (var q = 0; q < 3; q++) {
        x[i + q] -= (up + _sink) * n[i + q];
      }
    }
  }

  @override
  void settle(Soft s, double h) {}
}

class SheetCage extends Cage {
  final List<List<int>> faces;
  @override
  final List<List<Reach>?> skins;
  SheetCage(String name, Float64List rest, this.faces, List<List<int>> cells, List<HexRecord?> records, this.skins)
      : super(
            name,
            0,
            0,
            0,
            rest,
            [
              for (var i = 0; i < rest.length ~/ 3; i++) [i ~/ 64, i % 64, 0]
            ],
            cells,
            [
              for (final _ in cells) const [0, 0, 0]
            ],
            records: records);

  @override
  List<List<int>> outerFaces() => cells.isEmpty ? faces : super.outerFaces();
}

enum PanelState { fixed, soft, gone }

// A bonnet, wing or bumper: its own thin lattice on pins. It moves with the body until it is bent.
class Panel {
  static const _flipLimit = 4, _hinge = 20000.0;

  // Steel springs back from anything that bends it slower than this (m/s).
  static const _givesWay = 1.5;

  final String name;
  final double mass, wearRate, wearSpeed, _diagonal;
  final Soft soft;
  final List<SheetPin> pins;
  SheetBed? bed;
  final List<(NodeBlend, NodeBlend)> _skin;
  final Float64List vel, _skinRest;
  PanelState state = PanelState.fixed;
  final List<bool> _flips = List.filled(8, false);
  int _turn = 0;
  List<double> _going = const [0, 0, 0];

  Panel._(this.name, this.mass, this.wearRate, this.wearSpeed, this.soft, this.pins, this._skin, this._skinRest)
      : vel = Float64List(soft.x.length),
        _diagonal = _diagonalOf(_skinRest);

  static double _diagonalOf(Float64List x) {
    var sum = 0.0;
    for (var a = 0; a < 3; a++) {
      final at = [for (var i = a; i < x.length; i += 3) x[i]];
      final d = at.reduce(math.max) - at.reduce(math.min);
      sum += d * d;
    }
    return math.sqrt(sum);
  }

  static List<Panel> build(DamageData data, String car, Cage body, Params p, double carMass) {
    final by = <String, List<(String, List<String>)>>{};
    for (final (part, kind, f) in data.partRows(car)) {
      (by[part] ??= []).add((kind, f));
    }
    double fileMass(List<(String, List<String>)> rows) => double.parse(rows.firstWhere((r) => r.$1 == 'p').$2[0]);
    final scale = carMass / (body.latticeMassKg ?? carMass);
    double massOf(String part, List<(String, List<String>)> rows) =>
        part == 'mirror_l' || part == 'mirror_r' ? 30 : fileMass(rows) * scale;
    return [for (final e in by.entries) Panel._read(e.key, e.value, body, p, massOf(e.key, e.value))];
  }

  factory Panel._read(String name, List<(String, List<String>)> rows, Cage body, Params p, double mass) {
    Iterable<List<String>> of(String kind) => rows.where((r) => r.$1 == kind).map((r) => r.$2);
    List<int> ints(List<String> f, int from, int n) => [for (var i = from; i < from + n; i++) int.parse(f[i])];
    List<double> nums(List<String> f, int from, int n) => [for (var i = from; i < from + n; i++) double.parse(f[i])];
    final rest = Float64List.fromList([for (final f in of('n')) ...nums(f, 0, 3)]);
    final cap = p.v('hex.youngCap');
    final cells = <List<int>>[], records = <HexRecord?>[];
    for (final f in of('h')) {
      final m = nums(f, 8, 7);
      cells.add(ints(f, 0, 8));
      records.add(HexRecord(m[0], m[1], m[2], m[3], m[4], m[5], m[6]));
    }
    final shell = <Constraint>[];
    for (final f in of('q')) {
      final m = nums(f, 4, 7);
      shell.add(QuadSheet(ints(f, 0, 4), rest, m[0], m[1], cap, Yield(m[4], m[5], m[6])));
    }
    for (final f in of('t')) {
      final m = nums(f, 4, 3);
      shell.add(QuadTwist(ints(f, 0, 4), m[0], m[1], m[2]));
    }
    for (final f in of('f')) {
      final m = nums(f, 6, 6);
      shell.add(Fold(ints(f, 0, 6), m[0], m[1], m[2], Yield(m[3], m[4], m[5])));
    }
    final count = rest.length ~/ 3;
    NodeBlend blend(List<int> at) => NodeBlend(body.blendAt(at));
    NodeBlend inside(int n) {
      final at = bindMount(body.rawCells, body.rest, rest.sublist(n * 3, n * 3 + 3))!;
      return blend([
        at.cell,
        for (final u in [at.at.u, at.at.v, at.at.w]) (u * 65535).round()
      ]);
    }

    final layers = of('d').toList();
    final skin = cells.isEmpty
        ? [for (final f in layers) (blend(ints(f, 5, 4)), blend(ints(f, 9, 4)))]
        : [for (var i = 0; i < count; i++) (inside(i), inside(i))];
    final skinRest = Float64List.fromList([
      for (final (a, b) in skin) ...[...a.at(body.rest), ...b.at(body.rest)]
    ]);
    final quads = [for (final q in shell.whereType<QuadSheet>()) q.nodes];
    List<Reach> layer(int side) => [
          for (var i = 0; i < count; i++)
            Reach.of(quads[int.parse(layers[i][1])], rest,
                [for (var k = 0; k < 3; k++) skinRest[i * 6 + side * 3 + k] - rest[i * 3 + k]])
        ];
    final cage = SheetCage(name, rest, quads, cells, records, cells.isEmpty ? [layer(0), layer(1)] : const [null]);
    cage.nodeMass = Float64List(count)..fillRange(0, count, mass / count);
    final soft = Soft(cage, p, shell: shell)..overlapPush = 0.01;
    final pins = [
      for (final f in of('a'))
        () {
          final n = int.parse(f[0]), g = nums(f, 42, 10);
          return SheetPin(
              PinRecord(ints(f, 1, n), nums(f, 9, n), nums(f, 17, 9), nums(f, 26, 3), int.parse(f[29]), nums(f, 30, 12),
                  g[0], g[1], g[8], g[9]),
              body.rawCells[int.parse(f[29])],
              rest,
              soft.invMass);
        }()
    ];
    soft.ties.addAll(pins);
    final own = of('p').first;
    final panel = Panel._(name, mass, double.parse(own[1]), double.parse(own[2]), soft, pins, skin, skinRest);
    final bed = SheetBed(quads.isEmpty ? _around(rest) : _outward(rest, quads), panel._place);
    panel.bed = bed;
    soft.ties.add(bed);
    return panel;
  }

  // A bumper points along the car, and to the side where it wraps the corner.
  static Float64List _around(Float64List x) {
    final n = Float64List(x.length);
    var wide = 0.0;
    for (var i = 0; i < x.length; i += 3) {
      wide = math.max(wide, x[i].abs());
    }
    for (var i = 0; i < x.length; i += 3) {
      final side = math.max(0.0, (x[i].abs() / wide - 0.75) * 4), l = math.sqrt(side * side + 1);
      n[i] = side / l * x[i].sign;
      n[i + 1] = x[i + 1].sign / l;
    }
    return n;
  }

  static Float64List _outward(Float64List x, List<List<int>> quads) {
    final n = Float64List(x.length);
    for (final q in quads) {
      final [a, b, c, d] = [for (final i in q) i * 3];
      final u = [for (var k = 0; k < 3; k++) x[d + k] - x[a + k]],
          v = [for (var k = 0; k < 3; k++) x[b + k] - x[c + k]];
      final m = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]];
      final out = m[0] * (x[a] + x[d]) + m[1] * (x[a + 1] + x[d + 1]) + m[2] * (x[a + 2] + x[d + 2]) < 0 ? -1.0 : 1.0;
      for (final i in q) {
        for (var k = 0; k < 3; k++) {
          n[i * 3 + k] += out * m[k];
        }
      }
    }
    for (var i = 0; i < n.length; i += 3) {
      final l = math.sqrt(n[i] * n[i] + n[i + 1] * n[i + 1] + n[i + 2] * n[i + 2]);
      for (var k = 0; k < 3; k++) {
        n[i + k] /= math.max(l, 1e-9);
      }
    }
    return n;
  }

  // The hinges of a bonnet are its strongest pins.
  bool get unlatched => _latches.every((p) => p.wear.broken);

  Iterable<SheetPin> get _latches {
    final weak = pins.where((p) => p.record.strength < _hinge);
    return weak.isEmpty ? pins.skip(2) : weak;
  }

  // Opening a bonnet breaks its latch pins.
  void unlatch() {
    for (final p in _latches) {
      p.wear.snap();
    }
  }

  void tearOff() {
    for (final p in pins) {
      p.wear.snap();
    }
  }

  bool get _swings => name.startsWith('bumper') && held < pins.length;

  int get held => pins.where((p) => !p.wear.broken).length;

  void follow(Float64List body) => _place(body, soft.x);

  void _place(Float64List body, Float64List out) {
    out.fillRange(0, out.length, 0);
    for (var i = 0; i < _skin.length; i++) {
      final (a, b) = _skin[i];
      a.addTo(out, i * 3, body, 0.5);
      b.addTo(out, i * 3, body, 0.5);
    }
  }

  // The rigid motion from where the body would hold the part to where it is.
  RigidFit driftFrom(Float64List body) {
    final held = Float64List(soft.x.length);
    _place(body, held);
    return fitToRest(held, soft.x, List.filled(held.length ~/ 3, 1));
  }

  bool bent(Float64List body) {
    final now = Float64List.fromList([
      for (final (a, b) in _skin) ...[...a.at(body), ...b.at(body)]
    ]);
    if ((_spread(_skinRest, now) / _spread(_skinRest, _skinRest) - 1).abs() >= panelBend) return true;
    final fitted = Float64List(now.length);
    fitToRest(_skinRest, now, List.filled(now.length ~/ 3, 1)).undo(now, fitted);
    return math.min(_farthest(fitted), _farthest(now)) / _diagonal >= panelBend;
  }

  double _farthest(Float64List x) {
    var best = 0.0;
    for (var i = 0; i < x.length; i += 3) {
      final a = x[i] - _skinRest[i], b = x[i + 1] - _skinRest[i + 1], c = x[i + 2] - _skinRest[i + 2];
      best = math.max(best, a * a + b * b + c * c);
    }
    return math.sqrt(best);
  }

  static double _spread(Float64List p, Float64List q) {
    final n = p.length ~/ 3, a = Float64List(3), b = Float64List(3), m = Float64List(9);
    for (var i = 0; i < p.length; i++) {
      a[i % 3] += p[i] / n;
      b[i % 3] += q[i] / n;
    }
    for (var i = 0; i < p.length; i += 3) {
      for (var r = 0; r < 3; r++) {
        for (var c = 0; c < 3; c++) {
          m[r * 3 + c] += (p[i + r] - a[r]) * (q[i + c] - b[c]);
        }
      }
    }
    return m[0] * (m[4] * m[8] - m[5] * m[7]) - m[1] * (m[3] * m[8] - m[5] * m[6]) + m[2] * (m[3] * m[7] - m[4] * m[6]);
  }

  void release(Float64List body, Float64List bodyVel) {
    follow(body);
    for (final (i, (a, b)) in _skin.indexed) {
      final p = a.at(bodyVel), q = b.at(bodyVel);
      for (var k = 0; k < 3; k++) {
        vel[i * 3 + k] = (p[k] + q[k]) / 2;
      }
    }
    for (final c in soft.constraints) {
      c.adopt(soft.x);
    }
    state = PanelState.soft;
  }

  // One part step with the body going from [from] to [to]. Speeds are in the frame of the nodes. While the body is still
  // [folding] the part folds with it, after that it keeps the shape it has.
  void step(double dt, double speed, Iterable<Obstacle> near, Float64List from, Float64List to,
      {required bool folding}) {
    if (soft.isSet && folding) {
      for (final c in soft.constraints) {
        c is QuadSheet ? c.keep(soft.x) : c.adopt(soft.x);
      }
    }
    final sets = !soft.isSet && !folding;
    soft
      ..isSet = !folding
      ..overlapPush = folding ? 0.01 : 0.1;
    soft.obstacles
      ..clear()
      ..addAll(near);
    for (final p in pins) {
      p.follow(from, to);
      if (sets) p.reseat(soft.x);
    }
    if (_swings) {
      soft.ties.remove(bed);
      bed = null;
    }
    bed?.follow(from, to, soft.x);
    soft.strike(vel);
    _shape.setAll(0, soft.x);
    soft.glide(vel, dt, speed);
    _stiffen(dt);
    if (held == 0) state = PanelState.gone;
  }

  late final Float64List _shape = Float64List(soft.x.length);
  late final List<double> _even = List.filled(soft.x.length ~/ 3, 1);

  // The part moves as one stiff piece. Only what bends it faster than the metal gives way changes its shape.
  void _stiffen(double dt) {
    final x = soft.x, fit = fitToRest(_shape, x, _even), m = soft.motion(vel);
    final c = m.centre, u = m.velocity, w = m.spin;
    fit.apply(_shape);
    var most = 0.0;
    for (var i = 0; i < x.length; i += 3) {
      final a = x[i] - _shape[i], b = x[i + 1] - _shape[i + 1], d = x[i + 2] - _shape[i + 2];
      most = math.max(most, a * a + b * b + d * d);
    }
    most = math.sqrt(most);
    final keep = soft.isSet || most <= _givesWay * dt ? 0.0 : 1 - _givesWay * dt / most;
    for (var i = 0; i < x.length; i += 3) {
      final a = x[i] - c[0], b = x[i + 1] - c[1], d = x[i + 2] - c[2];
      final whole = [u[0] + w[1] * d - w[2] * b, u[1] + w[2] * a - w[0] * d, u[2] + w[0] * b - w[1] * a];
      for (var q = 0; q < 3; q++) {
        vel[i + q] = whole[q] + keep * (vel[i + q] - whole[q]);
        x[i + q] = _shape[i + q] + keep * (x[i + q] - _shape[i + q]);
      }
    }
  }

  /// Gives the part as a whole the speed [to] and at most the spin [whirl].
  void steer(List<double> to, double whirl) {
    final m = soft.motion(vel), c = m.centre, u = m.velocity, w = m.spin;
    final size = math.sqrt(w[0] * w[0] + w[1] * w[1] + w[2] * w[2]),
        b = math.min(0.0, whirl / math.max(size, 1e-9) - 1);
    for (var i = 0; i < vel.length; i += 3) {
      final x = soft.x[i] - c[0], y = soft.x[i + 1] - c[1], z = soft.x[i + 2] - c[2];
      vel[i] += to[0] - u[0] + b * (w[1] * z - w[2] * y);
      vel[i + 1] += to[1] - u[1] + b * (w[2] * x - w[0] * z);
      vel[i + 2] += to[2] - u[2] + b * (w[0] * y - w[1] * x);
    }
  }

  // Once a pin is gone, the others wear while the part moves against the body.
  void chafe(double dt, double drift2) {
    final left = pins.where((p) => !p.wear.broken).toList();
    if (left.length == pins.length || drift2 < wearSpeed * wearSpeed) return;
    for (final p in left) {
      p.wear.wear(dt * wearRate * drift2 * p.wear.floor / left.length);
    }
  }

  // A part that turns back in more than four of its last eight steps loses its weakest pin.
  void feelShake(List<double> v) {
    if (held < 2) return;
    final changed = [for (var k = 0; k < 3; k++) (v[k] - _going[k]).abs() > 0.001].any((c) => c);
    _flips[_turn] = changed && v[0] * _going[0] + v[1] * _going[1] + v[2] * _going[2] < 0;
    _turn = (_turn + 1) % 8;
    _going = v;
    if (_flips.where((f) => f).length <= _flipLimit) return;
    pins.where((p) => !p.wear.broken).reduce((a, b) => b.wear.left < a.wear.left ? b : a).wear.snap();
    _flips.fillRange(0, 8, false);
    _going = const [0, 0, 0];
  }
}

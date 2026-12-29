import 'dart:math' as math;
import 'dart:typed_data';

import 'bound16.dart';
import 'cage.dart';
import 'params.dart';

const _floatMax = 3.4028234663852886e38;

class Mwc {
  int state;
  Mwc(this.state);

  int nextBits() {
    state = (state & 0xffffffff) * 0x5cdcfaa7 + (state >>> 32);
    return state & 0xffffffff;
  }

  double next() => (nextBits() & 0x7fffff) * 1.1920929e-07;
}

class GlassClass {
  final int fallsOut, crackUntil, randomUntil;
  const GlassClass(this.fallsOut, this.crackUntil, this.randomUntil);
}

const glassClasses = [GlassClass(1, 1, 1), GlassClass(10, 10, 13), GlassClass(10, 12, 15)];

class Measure {
  final double volume, strain, mean;
  const Measure(this.volume, this.strain, this.mean);
}

List<double> _cross(List<double> a, List<double> b) =>
    [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];

double _dot(List<double> a, List<double> b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];

List<double> _unit(List<double> a) {
  final l = math.sqrt(_dot(a, a));
  return l > 0 ? [a[0] / l, a[1] / l, a[2] / l] : [1.0, 0.0, 0.0];
}

double _det(List<List<double>> c) => _dot(c[0], _cross(c[1], c[2]));

List<List<double>> _inverseTranspose(List<List<double>> c, double det) {
  final r0 = _cross(c[1], c[2]);
  final r1 = _cross(c[2], c[0]);
  final r2 = _cross(c[0], c[1]);
  return [
    [r0[0] / det, r0[1] / det, r0[2] / det],
    [r1[0] / det, r1[1] / det, r1[2] / det],
    [r2[0] / det, r2[1] / det, r2[2] / det]
  ];
}

List<List<double>> _newtonPolar(List<List<double>> m) {
  var det = _det(m);
  var r = [
    for (var k = 0; k < 3; k++) [for (var j = 0; j < 3; j++) (m[k][j] + _inverseTranspose(m, det)[k][j]) * 0.5]
  ];
  var diff = 0.0;
  for (var k = 0; k < 3; k++) {
    for (var j = 0; j < 3; j++) {
      final d = m[k][j] - r[k][j];
      diff += d * d;
    }
  }
  if (diff <= 1e-6) return r;
  for (var it = 2; it <= 9; it++) {
    det = _det(r);
    final it2 = _inverseTranspose(r, det);
    final next = [
      for (var k = 0; k < 3; k++) [for (var j = 0; j < 3; j++) (r[k][j] + it2[k][j]) * 0.5]
    ];
    var d2 = 0.0;
    for (var k = 0; k < 3; k++) {
      for (var j = 0; j < 3; j++) {
        final d = r[k][j] - next[k][j];
        d2 += d * d;
      }
    }
    r = next;
    if (it >= 9 || d2 <= 1e-6) break;
  }
  return r;
}

// R = U V^T from a one-sided Jacobi SVD with the third vectors flipped to keep U and V proper.
List<List<double>> _svdRotation(List<List<double>> m) {
  final a = [for (final c in m) List<double>.from(c)];
  final v = [
    [1.0, 0.0, 0.0],
    [0.0, 1.0, 0.0],
    [0.0, 0.0, 1.0]
  ];
  for (var sweep = 0; sweep < 30; sweep++) {
    var off = 0.0;
    for (var p = 0; p < 2; p++) {
      for (var q = p + 1; q < 3; q++) {
        final alpha = _dot(a[p], a[p]), beta = _dot(a[q], a[q]), gamma = _dot(a[p], a[q]);
        off = math.max(off, gamma.abs() / math.max(1e-300, math.sqrt(alpha * beta)));
        if (gamma.abs() < 1e-300) continue;
        final zeta = (beta - alpha) / (2 * gamma);
        final t = (zeta >= 0 ? 1 : -1) / (zeta.abs() + math.sqrt(1 + zeta * zeta));
        final c = 1 / math.sqrt(1 + t * t), s = c * t;
        for (var k = 0; k < 3; k++) {
          final ap = a[p][k], aq = a[q][k];
          a[p][k] = c * ap - s * aq;
          a[q][k] = s * ap + c * aq;
          final vp = v[p][k], vq = v[q][k];
          v[p][k] = c * vp - s * vq;
          v[q][k] = s * vp + c * vq;
        }
      }
    }
    if (off < 1e-15) break;
  }
  final order = [0, 1, 2]..sort((x, y) => _dot(a[y], a[y]).compareTo(_dot(a[x], a[x])));
  final u = <List<double>>[];
  final vv = <List<double>>[];
  for (final i in order) {
    vv.add(v[i]);
    final l = math.sqrt(_dot(a[i], a[i]));
    u.add(l > 1e-12 ? [a[i][0] / l, a[i][1] / l, a[i][2] / l] : [0.0, 0.0, 0.0]);
  }
  if (_dot(u[2], u[2]) == 0) u[2] = _unit(_cross(u[0], u[1]));
  if (_dot(u[1], u[1]) == 0) u[1] = _unit(_cross(u[2], u[0]));
  if (_det(u) < 0) u[2] = [-u[2][0], -u[2][1], -u[2][2]];
  if (_det(vv) < 0) vv[2] = [-vv[2][0], -vv[2][1], -vv[2][2]];
  final out = [
    for (var j = 0; j < 3; j++) [for (var k = 0; k < 3; k++) 0.0]
  ];
  for (var k = 0; k < 3; k++) {
    for (var j = 0; j < 3; j++) {
      for (var i = 0; i < 3; i++) {
        out[j][k] += u[i][k] * vv[i][j];
      }
    }
  }
  return out;
}

// Rotation fit of the cross covariance, columns of the result are the images of the x, y and z axes.
List<List<double>> fitRotation(List<List<double>> m) {
  if (_det(m) > 0.1) {
    final p = _newtonPolar(m);
    final b = _unit(p[1]);
    final n = _unit(_cross(p[0], p[1]));
    final a = _unit(_cross(p[1], _cross(p[0], p[1])));
    return [a, b, n];
  }
  return _svdRotation(m);
}

Measure measureCell(List<List<double>> rest, List<List<double>> cur,
    {required double volumeTrip, required double volumeLimit, required double crack, required double breakAt}) {
  final n = rest.length;
  final diag = _boxDiagonal(rest);
  final crackDist = crack * diag, breakDist = breakAt * diag;
  var sumRaw = 0.0, maxRaw = 0.0;
  final mr = [0.0, 0.0, 0.0], mc = [0.0, 0.0, 0.0];
  for (var i = 0; i < n; i++) {
    var d2 = 0.0;
    for (var k = 0; k < 3; k++) {
      mr[k] += rest[i][k];
      mc[k] += cur[i][k];
      final d = rest[i][k] - cur[i][k];
      d2 += d * d;
    }
    sumRaw += d2;
    maxRaw = math.max(maxRaw, d2);
  }
  for (var k = 0; k < 3; k++) {
    mr[k] /= n;
    mc[k] /= n;
  }
  final cross = [
    for (var a = 0; a < 3; a++) [0.0, 0.0, 0.0]
  ];
  final second = [
    for (var a = 0; a < 3; a++) [0.0, 0.0, 0.0]
  ];
  for (var i = 0; i < n; i++) {
    for (var a = 0; a < 3; a++) {
      final ra = rest[i][a] - mr[a];
      for (var k = 0; k < 3; k++) {
        cross[a][k] += ra * (cur[i][k] - mc[k]);
        second[a][k] += ra * (rest[i][k] - mr[k]);
      }
    }
  }
  var volume = 0.0;
  if (volumeTrip > 0 && volumeLimit > 0) {
    volume = (_det(cross) / _det(second) - 1).abs();
    if (volumeLimit < volume) {
      return Measure(volume, breakAt, breakAt);
    }
  }
  double strain, mean;
  if (crackDist * crackDist < maxRaw) {
    final r = fitRotation(cross);
    final t = [for (var k = 0; k < 3; k++) mc[k] - (r[0][k] * mr[0] + r[1][k] * mr[1] + r[2][k] * mr[2])];
    var maxRes = 0.0, sumRes = 0.0;
    final limit = (n >= 0x21 && breakDist < _floatMax) ? breakDist * breakDist : double.infinity;
    for (var i = 0; i < n; i++) {
      var d2 = 0.0;
      for (var k = 0; k < 3; k++) {
        final p = r[0][k] * rest[i][0] + r[1][k] * rest[i][1] + r[2][k] * rest[i][2] + t[k];
        final d = p - cur[i][k];
        d2 += d * d;
      }
      sumRes += d2;
      maxRes = math.max(maxRes, d2);
      if (limit < d2) break;
    }
    strain = math.sqrt(math.min(maxRes, maxRaw));
    mean = math.sqrt(math.min(sumRes, sumRaw)) / n;
  } else {
    strain = math.sqrt(maxRaw);
    mean = math.sqrt(sumRaw) / n;
  }
  return Measure(volume, strain / diag, mean / diag);
}

double _boxDiagonal(List<List<double>> pts) {
  final lo = [for (var k = 0; k < 3; k++) pts.map((p) => p[k]).reduce(math.min)];
  final hi = [for (var k = 0; k < 3; k++) pts.map((p) => p[k]).reduce(math.max)];
  final d = [for (var k = 0; k < 3; k++) hi[k] - lo[k]];
  return math.sqrt(_dot(d, d));
}

class GlassHit {
  final double strength;
  final List<double>? position;
  final int damageClass;
  final bool collisionFlag;
  const GlassHit(this.strength, this.position, {this.damageClass = 0, this.collisionFlag = false});
}

class GlassWindow {
  final String name;
  final List<int> quad;
  final List<NodeBlend> points;
  Bound16? rest;
  int cell = -1;
  int hits = 0;
  bool destroyed = false;
  bool sphere = false;
  bool smashAll = false;
  bool cracked = false;
  List<double>? centre;

  /// Where something last hit it, in the frame of the car.
  List<double>? struck;
  double radius = 0;
  double? brokeAt;
  double peakStrain = 0;
  final List<String> log = [];

  GlassWindow(this.name, {this.quad = const [], this.points = const []});

  bool get measured => points.isNotEmpty || cell >= 0;

  List<double> middle(Float64List x) {
    final at = points.isNotEmpty
        ? [for (final p in points) p.at(x)]
        : [
            for (final i in quad) [for (var k = 0; k < 3; k++) x[i * 3 + k]]
          ];
    return [for (var k = 0; k < 3; k++) at.map((v) => v[k]).reduce((a, b) => a + b) / at.length];
  }

  String get state => destroyed ? 'destroyed' : (hits > 0 ? 'damaged' : 'intact');
}

class GlassSystem {
  final Params p;
  final Mwc rng;

  final List<(GlassWindow, GlassHit)> queue = [];

  GlassSystem(this.p) : rng = Mwc(p.v('glass.seed').toInt());

  // At most 4 queued hits are applied per frame, in queue order, the rest wait.
  void drain(double t) {
    final budget = p.v('glass.queueBudget').toInt();
    var left = budget;
    final keep = <(GlassWindow, GlassHit)>[];
    for (final e in queue) {
      if (left > 0) {
        left--;
        hit(e.$1, e.$2, t);
      } else {
        keep.add(e);
      }
    }
    queue
      ..clear()
      ..addAll(keep);
  }

  void hit(GlassWindow w, GlassHit h, double t) {
    final strength = h.strength;
    w.struck = h.position ?? w.struck;
    if (h.position == null) {
      w.smashAll = true;
    } else if (w.smashAll) {
      w.log.add('t=${t.toStringAsFixed(3)} ignored, window already smashed');
      return;
    } else if (w.sphere && w.centre != null) {
      final pos = h.position!;
      final c0 = w.centre!;
      final d = math.sqrt([for (var k = 0; k < 3; k++) math.pow(pos[k] - c0[k], 2)].reduce((a, b) => a + b).toDouble());
      if (d <= w.radius) {
        w.log.add('t=${t.toStringAsFixed(3)} ignored, inside the damage sphere');
        return;
      }
    }
    final c = glassClasses[h.damageClass.clamp(0, 2)];
    var crackOnly = false;
    if (!w.sphere) {
      if (w.hits < c.crackUntil) {
        crackOnly = true;
      } else if (w.hits < c.randomUntil && rng.next() > p.v('glass.randomBand')) {
        crackOnly = true;
      }
      if (w.smashAll || strength > p.v('glass.forceShatter')) {
        w.destroyed = true;
        crackOnly = false;
      }
    }
    if (!w.smashAll && h.collisionFlag) w.destroyed = true;
    var action = 'cracks';
    if (!crackOnly) {
      w.sphere = true;
      final r = w.smashAll ? p.v('glass.smashRadius') : strength * p.v('glass.groupRadiusMult');
      _merge(w, h.position ?? [0.0, 0.0, 0.0], r);
      action = w.radius >= p.v('glass.smashRadius')
          ? 'breaks, whole pane'
          : 'breaks, sphere r ${w.radius.toStringAsFixed(3)}';
    }
    w.hits++;
    if (w.hits >= c.fallsOut) w.destroyed = true;
    if (w.destroyed) w.brokeAt ??= t;
    w.log.add('t=${t.toStringAsFixed(3)} hit ${w.hits} s=${strength.toStringAsFixed(2)} $action'
        '${w.destroyed ? ', destroyed' : ''}');
  }

  // Smallest sphere that holds the old and the new one, whole pane from the merge radius up.
  void _merge(GlassWindow w, List<double> pos, double r) {
    final old = w.centre;
    if (old == null) {
      w.centre = pos;
      w.radius = math.max(r, p.v('glass.minRadius'));
    } else {
      final d = [for (var k = 0; k < 3; k++) old[k] - pos[k]];
      final len = math.sqrt(_dot(d, d));
      final unit = len * len >= 1e-5 * 1e-5 ? [for (final x in d) x / len] : [0.0, 0.0, 0.0];
      var cx = [for (var k = 0; k < 3; k++) (pos[k] + old[k] + unit[k] * (w.radius - r)) * 0.5];
      var cr = (r + w.radius + len) * 0.5;
      if (cr < w.radius) {
        cx = old;
        cr = w.radius;
      }
      if (cr < r) {
        cx = pos;
        cr = r;
      }
      w.centre = cx;
      w.radius = cr;
    }
    if (w.radius >= p.v('glass.wholePaneRadius')) w.radius = p.v('glass.smashRadius');
  }

  GlassHit? sensorHit() {
    final low = p.v('glass.hit.min'), high = p.v('glass.hit.max');
    if (low > 1.0) return null;
    return GlassHit(high < 1.0 ? p.v('glass.sensorStrength') : 1.0, null);
  }
}

class GlassSensors {
  final Params p;
  final Cage cage;
  final GlassSystem system;
  final List<GlassWindow> windows;

  GlassSensors(this.p, this.cage, this.windows) : system = GlassSystem(p) {
    for (final w in windows) {
      if (w.points.isNotEmpty) {
        w.rest = Bound16.fromVertices([for (final q in w.points) q.at(cage.rest)]);
      } else if (w.quad.isNotEmpty) {
        w.cell = _bind(w);
      }
    }
  }

  static List<GlassWindow> build(Cage cage, CarInfo car) =>
      cage.real ? [for (final w in car.windows) GlassWindow(w.name, points: w.points)] : _boxed(cage, car);

  static List<GlassWindow> _boxed(Cage cage, CarInfo car) {
    final na = cage.na, nb = cage.nb, nc = cage.nc;
    List<int> quad(List<List<int>> g) => [for (final q in g) cage.nodeAt(q[0], q[1], q[2])!];
    final known = {
      'windscreen': quad([
        [na - 2, 0, nc],
        [na - 2, nb, nc],
        [na - 1, 0, nc],
        [na - 1, nb, nc]
      ]),
      'windscreen_r': quad([
        [0, 0, nc],
        [0, nb, nc],
        [1, 0, nc],
        [1, nb, nc]
      ]),
      'window_lf': quad([
        [na - 3, 0, nc - 1],
        [na - 3, 0, nc],
        [na - 2, 0, nc - 1],
        [na - 2, 0, nc]
      ]),
      'window_rf': quad([
        [na - 3, nb, nc - 1],
        [na - 3, nb, nc],
        [na - 2, nb, nc - 1],
        [na - 2, nb, nc]
      ]),
      'window_lr': quad([
        [1, 0, nc - 1],
        [1, 0, nc],
        [na - 3, 0, nc - 1],
        [na - 3, 0, nc]
      ]),
      'window_rr': quad([
        [1, nb, nc - 1],
        [1, nb, nc],
        [na - 3, nb, nc - 1],
        [na - 3, nb, nc]
      ]),
      'window_quarter_lr': quad([
        [0, 0, nc - 1],
        [0, 0, nc],
        [1, 0, nc - 1],
        [1, 0, nc]
      ]),
      'window_quarter_rr': quad([
        [0, nb, nc - 1],
        [0, nb, nc],
        [1, nb, nc - 1],
        [1, nb, nc]
      ]),
    };
    return [
      for (final w in car.windows)
        if (known[w.name] case final q?) GlassWindow(w.name, quad: q)
    ];
  }

  int _bind(GlassWindow w) {
    var best = -1;
    var bestCount = -1;
    var bestDist = double.infinity;
    final mid = [
      for (var k = 0; k < 3; k++) w.quad.map((i) => cage.rest[i * 3 + k]).reduce((a, b) => a + b) / w.quad.length
    ];
    for (var c = 0; c < cage.cellCount; c++) {
      final nodes = cage.cells[c];
      final shared = w.quad.where(nodes.contains).length;
      final ctr = [
        for (var k = 0; k < 3; k++) nodes.map((i) => cage.rest[i * 3 + k]).reduce((a, b) => a + b) / nodes.length
      ];
      final d =
          math.sqrt([for (var k = 0; k < 3; k++) math.pow(ctr[k] - mid[k], 2)].reduce((a, b) => a + b).toDouble());
      if (shared > bestCount || (shared == bestCount && d < bestDist)) {
        best = c;
        bestCount = shared;
        bestDist = d;
      }
    }
    return best;
  }

  // A collision that pushes on a pane is a hit on it. The pushes of one frame on a pane are one contact.
  void touch(String pane, List<double> now, double push) {
    for (final w in windows) {
      if (w.name == pane && !w.destroyed) _touched[w] = ((_touched[w]?.$1 ?? 0) + push, now);
    }
  }

  void breakWindscreen(double t) {
    for (final w in windows) {
      if (w.name.startsWith('windscreen') && !w.name.startsWith('windscreen_r') && !w.destroyed) {
        system.queue.add((w, GlassHit(p.v('glass.sensorStrength'), null)));
      }
    }
    system.drain(t);
  }

  final Map<GlassWindow, (double, List<double>)> _touched = {};

  void strike(double t) {
    final low = p.v('glass.touch.min'), high = p.v('glass.touch.max');
    for (final MapEntry(key: w, value: (push, at)) in _touched.entries) {
      if (push <= p.v('glass.touch.floor')) continue;
      final strength = ((push - low) / (high - low)).clamp(p.v('glass.touch.least'), 1.0);
      system.queue.add((w, GlassHit(strength, at)));
    }
    _touched.clear();
    system.drain(t);
  }

  // A window that slides down has no lattice binding: its bound never changes, so it is never measured.
  void frame(Float64List x, double t) {
    final crack = p.v('glass.sensor.crack');
    final breakAt = p.v('glass.sensor.break');
    final volumeTrip = p.v('glass.sensor.volume');
    final volumeLimit = p.v('glass.sensor.volumeLimit');
    for (final w in windows) {
      if (w.destroyed || !w.measured) continue;
      final m = _measure(w, x, volumeTrip, volumeLimit, crack, breakAt);
      w.peakStrain = math.max(w.peakStrain, m.strain);
      final tripped = crack <= m.strain || volumeTrip <= m.volume;
      if (!tripped || m.strain < breakAt) {
        final now = crack < m.strain;
        if (now != w.cracked) {
          w.log.add(
              't=${t.toStringAsFixed(3)} ${now ? 'cracked' : 'crack cleared'} strain ${m.strain.toStringAsFixed(4)}');
        }
        w.cracked = now;
      } else {
        w.log.add('t=${t.toStringAsFixed(3)} sensor trips, strain ${m.strain.toStringAsFixed(4)}');
        final h = system.sensorHit();
        if (h != null) system.queue.add((w, h));
      }
    }
  }

  Measure _measure(GlassWindow w, Float64List x, double volumeTrip, double volumeLimit, double crack, double breakAt) {
    if (w.rest case final rest?) {
      final now = Bound16.fromVertices([for (final q in w.points) q.at(x)]);
      return measureBound16(rest, now,
          volumeTrip: volumeTrip, volumeLimit: volumeLimit, crack: crack, breakAt: breakAt)!;
    }
    final nodes = cage.cells[w.cell];
    List<List<double>> at(Float64List a) => [
          for (final i in nodes) [for (var k = 0; k < 3; k++) a[i * 3 + k]]
        ];
    return measureCell(at(cage.rest), at(x),
        volumeTrip: volumeTrip, volumeLimit: volumeLimit, crack: crack, breakAt: breakAt);
  }
}

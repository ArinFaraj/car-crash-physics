import 'dart:math' as math;
import 'dart:typed_data';

import 'bound16.dart' show f32;
import 'cage.dart';
import 'params.dart';
import 'solver.dart';

class RigidFit {
  final List<double> restCentre, centre, quat;
  final List<List<double>> rot;
  const RigidFit(this.restCentre, this.centre, this.quat, this.rot);

  void move(Float64List x, int i) {
    final a = restCentre, b = centre, r = rot;
    final u = x[i] - a[0], v = x[i + 1] - a[1], w = x[i + 2] - a[2];
    for (var q = 0; q < 3; q++) {
      x[i + q] = b[q] + r[q][0] * u + r[q][1] * v + r[q][2] * w;
    }
  }

  void apply(Float64List x) {
    for (var i = 0; i < x.length; i += 3) {
      move(x, i);
    }
  }

  void undo(Float64List cur, Float64List out) {
    for (var i = 0; i < cur.length; i += 3) {
      final d = [cur[i] - centre[0], cur[i + 1] - centre[1], cur[i + 2] - centre[2]];
      for (var a = 0; a < 3; a++) {
        out[i + a] = restCentre[a] + rot[0][a] * d[0] + rot[1][a] * d[1] + rot[2][a] * d[2];
      }
    }
  }
}

RigidFit fitToRest(Float64List rest, Float64List cur, List<double> w) {
  final n = rest.length ~/ 3;
  final cp = [0.0, 0.0, 0.0], cq = [0.0, 0.0, 0.0];
  var ws = 0.0;
  for (var i = 0; i < n; i++) {
    for (var k = 0; k < 3; k++) {
      cp[k] += w[i] * rest[i * 3 + k];
      cq[k] += w[i] * cur[i * 3 + k];
    }
    ws += w[i];
  }
  for (var k = 0; k < 3; k++) {
    cp[k] /= ws;
    cq[k] /= ws;
  }
  final s = List.generate(3, (_) => List<double>.filled(3, 0));
  for (var i = 0; i < n; i++) {
    for (var a = 0; a < 3; a++) {
      for (var b = 0; b < 3; b++) {
        s[a][b] += w[i] * (rest[i * 3 + a] - cp[a]) * (cur[i * 3 + b] - cq[b]);
      }
    }
  }
  final m = [
    [s[0][0] + s[1][1] + s[2][2], s[1][2] - s[2][1], s[2][0] - s[0][2], s[0][1] - s[1][0]],
    [s[1][2] - s[2][1], s[0][0] - s[1][1] - s[2][2], s[0][1] + s[1][0], s[2][0] + s[0][2]],
    [s[2][0] - s[0][2], s[0][1] + s[1][0], -s[0][0] + s[1][1] - s[2][2], s[1][2] + s[2][1]],
    [s[0][1] - s[1][0], s[2][0] + s[0][2], s[1][2] + s[2][1], -s[0][0] - s[1][1] + s[2][2]],
  ];
  final q = _topEigenvector(m);
  return RigidFit(cp, cq, q, _quatToMatrix(q));
}

List<double> dentWeights(Float64List rest, Float64List cur) => [
      for (var i = 0; i < rest.length; i += 3)
        1 /
            (1 +
                (_sq(cur[i] - rest[i]) + _sq(cur[i + 1] - rest[i + 1]) + _sq(cur[i + 2] - rest[i + 2])) / (0.05 * 0.05))
    ];

double _sq(double v) => v * v;

Float64List alignToRest(Float64List rest, Float64List cur, {int rounds = 4}) {
  var w = List<double>.filled(rest.length ~/ 3, 1);
  final out = Float64List.fromList(cur);
  for (var round = 0; round < rounds; round++) {
    fitToRest(rest, cur, w).undo(cur, out);
    w = dentWeights(rest, out);
  }
  return out;
}

List<double> _topEigenvector(List<List<double>> m0) {
  final a = [for (final r in m0) List<double>.from(r)];
  final v = List.generate(4, (i) => List<double>.generate(4, (j) => i == j ? 1.0 : 0.0));
  for (var sweep = 0; sweep < 50; sweep++) {
    var off = 0.0;
    for (var p = 0; p < 4; p++) {
      for (var q = p + 1; q < 4; q++) {
        off += a[p][q] * a[p][q];
      }
    }
    if (off < 1e-20) break;
    for (var p = 0; p < 4; p++) {
      for (var q = p + 1; q < 4; q++) {
        if (a[p][q].abs() < 1e-30) continue;
        final theta = (a[q][q] - a[p][p]) / (2 * a[p][q]);
        final t =
            theta.sign / (theta.abs() + math.sqrt(theta * theta + 1)) * (theta == 0 ? 0 : 1) + (theta == 0 ? 1 : 0);
        final c = 1 / math.sqrt(t * t + 1), s = t * c;
        for (var k = 0; k < 4; k++) {
          final akp = a[k][p], akq = a[k][q];
          a[k][p] = c * akp - s * akq;
          a[k][q] = s * akp + c * akq;
        }
        for (var k = 0; k < 4; k++) {
          final apk = a[p][k], aqk = a[q][k];
          a[p][k] = c * apk - s * aqk;
          a[q][k] = s * apk + c * aqk;
        }
        for (var k = 0; k < 4; k++) {
          final vkp = v[k][p], vkq = v[k][q];
          v[k][p] = c * vkp - s * vkq;
          v[k][q] = s * vkp + c * vkq;
        }
      }
    }
  }
  var best = 0;
  for (var i = 1; i < 4; i++) {
    if (a[i][i] > a[best][best]) best = i;
  }
  return [for (var k = 0; k < 4; k++) v[k][best]];
}

List<List<double>> _quatToMatrix(List<double> q) {
  final w = q[0], x = q[1], y = q[2], z = q[3];
  return [
    [1 - 2 * (y * y + z * z), 2 * (x * y - w * z), 2 * (x * z + w * y)],
    [2 * (x * y + w * z), 1 - 2 * (x * x + z * z), 2 * (y * z - w * x)],
    [2 * (x * z - w * y), 2 * (y * z + w * x), 1 - 2 * (x * x + y * y)],
  ];
}

Float64List displacement(Float64List rest, Float64List aligned) {
  final n = rest.length ~/ 3;
  final d = Float64List(n);
  for (var i = 0; i < n; i++) {
    var s = 0.0;
    for (var k = 0; k < 3; k++) {
      final e = aligned[i * 3 + k] - rest[i * 3 + k];
      s += e * e;
    }
    d[i] = math.sqrt(s);
  }
  return d;
}

const impulseRanges = [
  [500.0, 1.0],
  [2500.0, 501.0],
  [10000.0, 1001.0],
  [20000.0, 2001.0],
  [30000.0, 2501.0],
  [50000.0, 3001.0],
  [100000.0, 3501.0],
  [250000.0, 5001.0],
];

double impulseToDamage(double j) {
  for (final r in impulseRanges) {
    if (j <= r[0]) return r[1];
  }
  return 10001;
}

class EventSelector {
  final Cage cage;
  final double overlap, pad;
  final int maskBits;
  final Set<int> markedCells = {};
  final Set<int> markedNodes = {};

  EventSelector(this.cage, Params p)
      : overlap = p.v('event.overlap'),
        pad = p.v('event.pad'),
        maskBits = p.v('event.maskBits').toInt();

  void select(List<List<double>> pts, Float64List x) {
    if (pts.isEmpty) return;
    final lo = [for (var k = 0; k < 3; k++) pts.map((q) => q[k]).reduce(math.min) - pad];
    final hi = [for (var k = 0; k < 3; k++) pts.map((q) => q[k]).reduce(math.max) + pad];
    final ve = (hi[0] - lo[0]) * (hi[1] - lo[1]) * (hi[2] - lo[2]);
    for (var c = 0; c < cage.cellCount; c++) {
      final cl = [double.infinity, double.infinity, double.infinity];
      final ch = [-double.infinity, -double.infinity, -double.infinity];
      for (final n in cage.cells[c]) {
        for (var k = 0; k < 3; k++) {
          cl[k] = math.min(cl[k], x[n * 3 + k]);
          ch[k] = math.max(ch[k], x[n * 3 + k]);
        }
      }
      var ov = 1.0;
      for (var k = 0; k < 3; k++) {
        ov *= math.max(0, math.min(hi[k], ch[k]) - math.max(lo[k], cl[k]));
      }
      final vc = (ch[0] - cl[0]) * (ch[1] - cl[1]) * (ch[2] - cl[2]);
      if (ov > overlap * math.min(vc, ve)) {
        markedCells.add(c);
        for (final n in cage.cells[c]) {
          if (n < maskBits) markedNodes.add(n);
        }
      }
    }
  }
}

class Part {
  final String name;
  final List<int> cells;
  final double strength;
  double damage = 0;
  double peakImpulse = 0;
  Part(this.name, this.cells, this.strength);
}

List<Part> makeParts(Cage cage, Params p) {
  final na = cage.na, nb = cage.nb, nc = cage.nc;
  List<int> where(bool Function(int a, int b, int c) f) => [
        for (var i = 0; i < cage.cellCount; i++)
          if (f(cage.cellGrid[i][0], cage.cellGrid[i][1], cage.cellGrid[i][2])) i
      ];
  final bump = p.v('panel.strengthBumper'), def = p.v('panel.strengthDefault');
  return [
    Part('bumper_f', where((a, b, c) => a == na - 1 && c == 0), bump),
    Part('bonnet', where((a, b, c) => a == na - 1 && c == nc - 1), def),
    Part('wing_lf', where((a, b, c) => a == na - 1 && b == 0), bump),
    Part('wing_rf', where((a, b, c) => a == na - 1 && b == nb - 1), bump),
    Part('engine', where((a, b, c) => a >= na - 2 && b == nb ~/ 2 && c == 0), def),
    Part('door_dside_f', where((a, b, c) => a == na - 3 && b == 0), def),
    Part('door_pside_f', where((a, b, c) => a == na - 3 && b == nb - 1), def),
    Part('door_dside_r', where((a, b, c) => a == 1 && a != na - 3 && b == 0), def),
    Part('door_pside_r', where((a, b, c) => a == 1 && a != na - 3 && b == nb - 1), def),
    Part('roof', where((a, b, c) => a > 0 && a < na - 1 && c == nc - 1 && b == nb ~/ 2), def),
    Part('boot', where((a, b, c) => a == 0 && c == nc - 1), def),
    Part('bumper_r', where((a, b, c) => a == 0 && c == 0), bump),
  ];
}

class CellStrain {
  final Cage cage;
  final List<List<Constraint>> byCell;

  CellStrain(this.cage, List<Constraint> all) : byCell = List.generate(cage.cellCount, (_) => <Constraint>[]) {
    final hex = all.any((k) => k.type == 2);
    for (var c = 0; c < cage.cellCount; c++) {
      final set = cage.cells[c].toSet();
      for (final k in all) {
        if (k.type >= 5 || (hex && k.type == 3)) continue;
        if (k.nodes.every(set.contains)) byCell[c].add(k);
      }
    }
  }

  double of(int c) {
    final list = byCell[c];
    if (list.isEmpty) return 0;
    return list.fold(0.0, (a, k) => a + k.plasticStrain()) / list.length;
  }
}

// For the player's vehicle each frame, thresholds 1.0, 0.8, 0.6, 0.4, 0.2 are walked in that order for every part; a
// part reports a level when its last reported ratio is below the threshold and its damage over its maximum has reached
// it, and then remembers that ratio, so one frame reports at most the highest crossed level per part.
const damageStepRatios = [1.0, 0.8, 0.6, 0.4, 0.2];
const damageStepLabels = [100, 80, 60, 40, 20];

class DamageStepReport {
  final int part, level;
  const DamageStepReport(this.part, this.level);
}

class DamageSteps {
  final List<double> last;
  DamageSteps(int parts) : last = List.filled(parts, 0.0);

  List<DamageStepReport> update(List<double> damage, List<double> maxima) {
    final out = <DamageStepReport>[];
    for (var s = 0; s < damageStepRatios.length; s++) {
      for (var i = 0; i < last.length; i++) {
        if (maxima[i] <= 0) continue;
        final ratio = f32(damage[i] / maxima[i]);
        if (last[i] < damageStepRatios[s] && f32(damageStepRatios[s]) <= ratio) {
          out.add(DamageStepReport(i, damageStepLabels[s]));
          last[i] = ratio;
        }
      }
    }
    return out;
  }
}

class OffsetPool {
  final int slots, points;
  final List<int?> owner;
  final List<int> priority;

  OffsetPool(this.slots, this.points)
      : owner = List.filled(slots, null),
        priority = List.filled(slots, 0);

  int? allocate(int id, int prio) {
    for (var i = 0; i < slots; i++) {
      if (owner[i] == id) return i;
    }
    for (var i = 0; i < slots; i++) {
      if (owner[i] == null) {
        owner[i] = id;
        priority[i] = prio;
        return i;
      }
    }
    var low = 0;
    for (var i = 1; i < slots; i++) {
      if (priority[i] < priority[low]) low = i;
    }
    if (priority[low] >= prio) return null;
    owner[low] = id;
    priority[low] = prio;
    return low;
  }

  Float32List pack(Float64List cur, Float64List rest, Set<int> maskedNodes) {
    final n = math.min(points, cur.length ~/ 3);
    final out = Float32List(n * 4);
    final bits = ByteData.view(out.buffer);
    for (var i = 0; i < n; i++) {
      for (var k = 0; k < 3; k++) {
        out[i * 4 + k] = cur[i * 3 + k] - rest[i * 3 + k];
      }
      bits.setUint32((i * 4 + 3) * 4, maskedNodes.contains(i) ? 0x80000000 : 0, Endian.little);
    }
    return out;
  }
}

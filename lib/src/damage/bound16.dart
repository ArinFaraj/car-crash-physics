import 'dart:math' as math;
import 'dart:typed_data';

import 'glass.dart';
import 'params.dart';

final _one = Float32List(1);
final _bits = _one.buffer.asUint32List();

double f32(double x) {
  _one[0] = x;
  return _one[0];
}

double _fromBits(int b) {
  _bits[0] = b;
  return _one[0];
}

final double _lattice = _fromBits(0x38000100);
const double _boxPad = 0.001;

// A bound keeps int16 vertices against the centre and half extent of the box of its current vertices (plus the
// margin-grown twin), padded by 0.001 on every side.
class Bound16 {
  final int count;
  final Int16List q;
  final List<double> scale;
  final List<double> offset;
  Bound16._(this.count, this.q, this.scale, this.offset);

  factory Bound16.fromVertices(List<List<double>> verts, {List<List<double>>? twin, double margin = 0}) {
    final n = verts.length;
    final lo = List<double>.filled(3, double.infinity);
    final hi = List<double>.filled(3, double.negativeInfinity);
    for (final v in verts) {
      for (var k = 0; k < 3; k++) {
        final c = f32(v[k]);
        lo[k] = math.min(lo[k], c);
        hi[k] = math.max(hi[k], c);
      }
    }
    if (twin != null) {
      final tlo = List<double>.filled(3, double.infinity);
      final thi = List<double>.filled(3, double.negativeInfinity);
      for (final v in twin) {
        for (var k = 0; k < 3; k++) {
          final c = f32(v[k]);
          tlo[k] = math.min(tlo[k], c);
          thi[k] = math.max(thi[k], c);
        }
      }
      for (var k = 0; k < 3; k++) {
        hi[k] = math.max(hi[k], f32(thi[k] + margin));
        lo[k] = math.min(lo[k], f32(tlo[k] - margin));
      }
    }
    final boxHi = [for (var k = 0; k < 3; k++) f32(hi[k] + f32(_boxPad))];
    final boxLo = [for (var k = 0; k < 3; k++) f32(lo[k] - f32(_boxPad))];
    final centre = [for (var k = 0; k < 3; k++) f32(f32(boxHi[k] + boxLo[k]) * 0.5)];
    final scale = [for (var k = 0; k < 3; k++) f32(f32(boxHi[k] - centre[k]) * _lattice)];
    final q = Int16List(n * 3);
    for (var i = 0; i < n; i++) {
      for (var k = 0; k < 3; k++) {
        q[i * 3 + k] = quantize(verts[i][k], centre[k], scale[k]);
      }
    }
    return Bound16._(n, q, scale, centre);
  }

  // The float result is truncated toward zero after adding 0.5, so a coordinate between -1.5 and
  // -0.5 steps from the centre maps to step 0 and the error on the negative side reaches 1.5 steps.
  static int quantize(double v, double centre, double scale) {
    final d = f32(f32(v) - centre);
    return f32(d * f32(1.0 / scale) + 0.5).truncate();
  }

  // Vertex = int16 x scale + offset in double, stored as float.
  List<double> vertex(int i) => [for (var k = 0; k < 3; k++) f32(scale[k] * q[i * 3 + k] + offset[k])];

  List<List<double>> vertices() => [for (var i = 0; i < count; i++) vertex(i)];
}

// Nothing is measured while the two bounds are the same object or differ in vertex count; the diagonal is that of the
// original bound's decoded vertices.
Measure? measureBound16(Bound16 original, Bound16 current,
    {required double volumeTrip, required double volumeLimit, required double crack, required double breakAt}) {
  if (identical(original, current)) return null;
  if (original.count != current.count || original.count == 0) return null;
  return measureCell(original.vertices(), current.vertices(),
      volumeTrip: volumeTrip, volumeLimit: volumeLimit, crack: crack, breakAt: breakAt);
}

List<List<double>> _pane(double push) {
  final out = <List<double>>[];
  for (var j = 0; j < 7; j++) {
    for (var i = 0; i < 7; i++) {
      final u = i / 6, v = j / 6;
      final bow = 0.06 * math.sin(math.pi * u);
      final dx = u - 0.5, dy = v - 0.5;
      final dent = push * math.exp(-(dx * dx + dy * dy) / 0.08);
      out.add([(u - 0.5) * 1.1 + 0.35, 0.7 + v * 0.5, 1.0 + bow - dent]);
    }
  }
  return out;
}

String boundInputReport(Params p) {
  final crack = p.v('glass.sensor.crack'), breakAt = p.v('glass.sensor.break');
  final volumeTrip = p.v('glass.sensor.volume'), volumeLimit = p.v('glass.sensor.volumeLimit');
  final rest = _pane(0);
  final original = Bound16.fromVertices(rest);
  final t = StringBuffer('push_m\tstrain_float\tstrain_bound16\tdiff\tstate_float\tstate_bound16\n');
  String state(double s) => s < crack ? 'intact' : (s < breakAt ? 'cracked' : 'trips');
  List<List<double>> floats(List<List<double>> a) => [
        for (final v in a) [for (final c in v) f32(c)]
      ];
  for (final push in [0.0, 0.0005, 0.001, 0.002, 0.005, 0.01, 0.02, 0.05, 0.1]) {
    final cur = _pane(push);
    final exact = measureCell(floats(rest), floats(cur),
        volumeTrip: volumeTrip, volumeLimit: volumeLimit, crack: crack, breakAt: breakAt);
    final m = measureBound16(original, Bound16.fromVertices(cur),
        volumeTrip: volumeTrip, volumeLimit: volumeLimit, crack: crack, breakAt: breakAt);
    final a = exact.strain, b = m!.strain;
    t.writeln(
        '$push\t${a.toStringAsFixed(7)}\t${b.toStringAsFixed(7)}\t${(b - a).toStringAsExponential(2)}\t${state(a)}\t${state(b)}');
  }
  return t.toString();
}

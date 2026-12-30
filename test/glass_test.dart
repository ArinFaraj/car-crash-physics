import 'dart:math' as math;
import 'dart:typed_data';

import 'package:car_crash_physics/car_crash_physics.dart';
import 'package:test/test.dart';

import 'support.dart';

const _wide = 1.4, _tall = 0.6;

// A flat window lying in the middle of a box of one cell, two metres wide.
Pane _pane(String name) {
  final at = <double>[], triangles = <int>[];
  for (var i = 0; i <= 14; i++) {
    for (var j = 0; j <= 6; j++) {
      at.addAll([_wide * (i / 14 - 0.5), _tall * (j / 6 - 0.5), 1]);
      if (i == 14 || j == 6) continue;
      final a = i * 7 + j;
      triangles.addAll([a, a + 7, a + 1, a + 1, a + 7, a + 8]);
    }
  }
  return Pane(name, Float64List.fromList(at), triangles);
}

final Float64List _box = Float64List.fromList([
  for (var k = 0; k < 8; k++) ...[k & 4 == 0 ? -1 : 1, k & 2 == 0 ? -1 : 1, k & 1 == 0 ? 0 : 2]
]);
const _cell = [
  [0, 1, 2, 3, 4, 5, 6, 7]
];
final _still = GlassScene(V3.zero, V3.zero, V3.zero, V3.zero, Quat.identity, [], null, null, (V3.zero, V3.zero));

// Pulls one upright edge of the box down.
Float64List _bent(double by) => Float64List.fromList(_box)
  ..[4 * 3 + 2] -= by
  ..[5 * 3 + 2] -= by;

Glazing _hit(String window, double by, {double seconds = 4}) {
  final all = Glazing([GlassPane(_pane(window), null, _cell, _box)]);
  for (var i = 0; i < seconds * 60; i++) {
    final now = _bent(by * math.min(1, i / 6));
    all.update(now, math.min(i, 6), _still, 0, 1 / 60);
  }
  return all;
}

void main() {
  for (final window in ['windscreen', 'window_lf']) {
    test('$window breaks into pieces that fill it and hang together', () {
      final pane = _pane(window), shards = pane.shatter((0.3, -0.1), math.Random(3));
      expect(shards.length, greaterThan(80));
      expect(shards.fold(0.0, (a, s) => a + s.area), near(_wide * _tall, 0.01));
      final seen = <int>{0}, open = [0];
      while (open.isNotEmpty) {
        for (final b in shards[open.removeLast()].beside) {
          expect(shards[b].beside, isNotEmpty);
          if (seen.add(b)) open.add(b);
        }
      }
      expect(seen.length, shards.length);
    });
  }

  test('whole glass stays whole while its frame does', () {
    expect(_hit('window_lf', 0).panes.single.broken, isFalse);
    expect(_hit('window_lf', 0.01).panes.single.broken, isFalse);
  });

  test('a cracked windscreen stays in a frame that is only a little bent', () {
    final pane = _hit('windscreen', 0.4).panes.single;
    expect(pane.broken, isTrue);
    expect(pane.left, greaterThan(pane.pieces * 0.6));
  });

  test('hardened glass falls out, lands flat and stays there', () {
    final all = _hit('window_lf', 0.4), pane = all.panes.single;
    expect(pane.left, lessThan(pane.pieces * 0.5));
    final was = Float32List.fromList(pane.table);
    all.update(_bent(0.4), 6, _still, 0, 1 / 60);
    expect(pane.table, was);
    for (var i = 0; i < pane.shards.length; i++) {
      final row = pane.table.sublist(i * GlassPane.stride, (i + 1) * GlassPane.stride);
      if (row[12] == 0) continue;
      final home = pane.pane.at(pane.shards[i].middle);
      expect(row[8] * home.x + row[9] * home.y + row[10] * home.z + row[11], inInclusiveRange(0, 0.03));
      expect(row[10].abs(), greaterThan(0.95));
    }
  });
}

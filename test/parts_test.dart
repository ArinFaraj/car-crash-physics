import 'dart:math' as math;

import 'package:test/test.dart';

import 'support.dart';

void main() {
  test('glass breaks where the car was hit, not everywhere', () {
    expect(Hit('sedan', 'wall', 20).broken, isEmpty);
    expect(Hit('sedan', 'side', 15).broken, isEmpty);
    final hard = Hit('sedan', 'side', 50).broken;
    expect(hard, contains('window_lf'));
    expect(hard.intersection({'window_rf', 'window_rr', 'windscreen_r'}), isEmpty);
  });

  test('mirrors and lights come off on the side that was hit', () {
    expect(Hit('sedan', 'wall', 12).lost, isEmpty);
    expect(Hit('hatch', 'scrape', 80).lost, {'mirror_r'});
    final corner = Hit('sedan', 'angle', 50).lost;
    expect(corner, contains('headlightcase_lf'));
    expect(corner, isNot(contains('headlightcase_rf')));
  });

  test('what fell off comes to rest on the ground', () {
    final car = Hit('sedan', 'offset', 100, seconds: 6).car;
    expect(car.fallen, isNotEmpty);
    for (final l in car.fallen) {
      expect(l.vel.len, lessThan(0.5), reason: l.name);
      expect([for (var i = 0; i < l.points.length; i++) l.at(i).z].reduce(math.min), near(0, 0.05), reason: l.name);
    }
  });
}

import 'package:test/test.dart';

import 'support.dart';

void main() {
  for (final model in cars) {
    test('$model: a faster wall hit dents more and makes no energy', () {
      final slow = Hit(model, 'wall', 9), mid = Hit(model, 'wall', 50), fast = Hit(model, 'wall', 120);
      expect(slow.car.maxDent, 0);
      expect(mid.car.maxDent, greaterThan(0.05));
      expect(fast.car.maxDent, greaterThan(mid.car.maxDent));
      for (final h in [slow, mid, fast]) {
        expect(h.energy, lessThan(1.02));
      }
    });
  }
}

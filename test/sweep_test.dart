import 'dart:isolate';

import 'package:car_crash_physics/car_crash_physics.dart';
import 'package:test/test.dart';

import '../tool/sweep.dart';
import 'support.dart';

void main() {
  for (final (i, crash) in CrashLot.tests.indexed) {
    test('$crash stays physical from slow to fast', () async {
      final found = await Future.wait([
        for (final (k, kmh) in const [30.0, 60.0, 90.0].indexed)
          () {
            final model = cars[(i + k) % cars.length];
            return Isolate.run(() => [for (final t in troubles(data, damage, model, crash, kmh)) '$model $kmh: $t']);
          }()
      ]);
      expect(found.expand((f) => f), isEmpty);
    });
  }
}

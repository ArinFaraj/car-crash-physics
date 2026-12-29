import 'package:car_crash_physics/car_crash_physics.dart';
import 'package:car_crash_physics/damage.dart' show PanelState;
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test('the bonnet opens only after its latch pin broke', () {
    expect(Hit('sedan', 'wall', 10).car.doors.firstWhere((d) => d.name == 'bonnet').hinge.latched, isTrue);
    for (final kmh in [50.0, 100.0, 140.0]) {
      final car = Hit('sedan', 'wall', kmh).car;
      if (car.doors.firstWhere((d) => d.name == 'bonnet').hinge.angle == 0) continue;
      expect(car.panels.where((p) => p.name == 'bonnet' && !p.unlatched && p.state != PanelState.gone), isEmpty);
    }
  });

  for (final test_ in ['car side', 'car rear']) {
    test('$test_: both cars dent and no momentum appears', () {
      final hit = Hit('sedan', test_, 100);
      expect(hit.car.maxDent, greaterThan(0.05));
      expect(hit.parked.maxDent, greaterThan(0.05));
      expect(hit.after / hit.before, inInclusiveRange(0.6, 1));
    });
  }

  test('a crash keeps the wheels on, explosions do not', () {
    final hit = Hit('sedan', 'wheel', 120);
    expect(hit.car.hubs.where((w) => w.detached), isEmpty);
    for (var i = 0; i < 6; i++) {
      hit.car.blast();
    }
    expect(hit.car.hubs.where((w) => w.detached), isNotEmpty);
  });

  test('the engine takes damage and dies at the end', () {
    Wreck wall(double kmh) => Hit('sedan', 'wall', kmh, seconds: 1.5).car;
    final slow = wall(30), fast = wall(90);
    expect(fast.engine!.damage, greaterThan(slow.engine!.damage));
    slow.engine!.damage = 1000;
    slow.step(step);
    expect(slow.car.engineCut, isTrue);
  });
}

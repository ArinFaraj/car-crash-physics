import 'package:car_crash_physics/car_crash_physics.dart';
import 'package:car_crash_physics/io.dart';
import 'package:test/test.dart';

const step = 1 / 120;
const cars = ['sedan', 'hatch', 'suv'];

final data = loadCarData('data');
final damage = loadDamageData('data');

Car fresh(String model) => Car(data.car(model)!)..settle(1);

Car rolling(String model, double speed) {
  final car = fresh(model);
  car.vel = car.forward * speed;
  for (final w in car.wheels) {
    w.roll(speed);
  }
  return car;
}

void run(Car car, double seconds) {
  for (var i = 0; i < seconds / step; i++) {
    car.step(step);
  }
}

Matcher near(num want, [double within = 1e-9]) => closeTo(want, within);

class Hit {
  final CrashLot lot = CrashLot();
  late final Wreck car, parked;
  double before = 0, after = 0, energy = 0;

  Hit(String model, String test, double kmh, {double seconds = 3}) {
    car = Wreck(fresh(model), damage, lot.solids);
    parked = Wreck(fresh(model), damage, lot.solids)..parked = true;
    lot.park(parked.car);
    lot.start(car.car, test, kmh, parked: parked.car);
    var touched = -1, start = 0.0;
    for (var i = 0; i < seconds / step; i++) {
      if (touched < 0) {
        before = momentum;
        start = car.energy + parked.energy;
      }
      Wreck.stepAll([car, parked], step);
      if (touched < 0 && car.impulse > 0) touched = i;
      if (touched < 0) continue;
      final now = (car.energy + parked.energy) / start;
      if (now > energy) energy = now;
      if (i == touched + 12) after = momentum;
    }
  }

  double get momentum => car.car.vel.y * car.car.spec.mass + parked.car.vel.y * parked.car.spec.mass;

  Set<String> get lost => {
        for (final s in car.small)
          if (s.off) s.name
      };

  Set<String> get broken => {
        for (final g in car.glass.windows)
          if (g.state != 'intact') g.name
      };
}

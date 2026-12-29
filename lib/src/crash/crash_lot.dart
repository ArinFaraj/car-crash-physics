import '../drive/car.dart';
import 'solids.dart';
import '../drive/vec.dart';

class CrashLot {
  static const tests = ['wall', 'offset', 'pole', 'side', 'angle', 'scrape', 'wheel', 'car side', 'car rear'];
  static const parkedAt = V3(8, 60, 0);
  static const _runUpTime = 0.3, _slideIn = 1.0;

  final BoxSolid wall = BoxSolid(const V3(0, 160, 1.5), const V3(12, 0.6, 1.5));
  final BoxSolid block = BoxSolid(const V3(-24, 160, 0.7), const V3(1.5, 1.5, 0.7));
  final BoxSolid angled = BoxSolid(const V3(30, 160, 1.5), const V3(9, 0.6, 1.5), yaw: 45 * deg);
  final BoxSolid barrier = BoxSolid(const V3(22, 40, 0.5), const V3(0.3, 70, 0.5));
  final PoleSolid pole = PoleSolid(-36, 160, 0.15, 6);
  late final List<Solid> solids = [
    wall,
    block,
    angled,
    barrier,
    pole,
    for (var i = 0; i < 5; i++) PoleSolid(-10, 20.0 + i * 24, 0.12, 5),
    BoxSolid(const V3(-24, 60, 0.7), const V3(1.5, 1.5, 0.7), yaw: 20 * deg),
    BoxSolid(const V3(-30, 100, 0.7), const V3(1.5, 1.5, 0.7), yaw: -35 * deg),
  ];

  void place(Car car, V3 at, double heading, V3 velocity) {
    car.pos = V3(at.x, at.y, car.pos.z);
    car.rot = Quat.axisAngle(V3.uz, -heading);
    car.vel = velocity;
    final along = velocity.dot(car.forward);
    for (final w in car.wheels) {
      w.roll(along);
    }
  }

  void park(Car car, {bool broadside = true}) {
    place(car, parkedAt, broadside ? 90 * deg : 0, V3.zero);
    car.input.handbrake = 1;
  }

  void start(Car car, String test, double kmh, {Car? parked}) {
    final v = kmh / 3.6;
    final half = car.spec.box * 0.5;
    final gap = half.y + v * _runUpTime;
    final ahead = V3.uy * v;
    switch (test) {
      case 'offset':
        final x = block.centre.x - block.half.x - half.x + 0.8 * half.x;
        place(car, V3(x, block.centre.y - block.half.y - gap, 0), 0, ahead);
      case 'pole':
        place(car, V3(pole.x, pole.y - gap, 0), 0, ahead);
      case 'wheel':
        final front = car.wheels.firstWhere((w) => w.geom.front && w.geom.left);
        place(car, V3(pole.x - front.geom.pos.y, pole.y - half.x - _slideIn, 0), 90 * deg, ahead);
      case 'car side' || 'car rear':
        final other = (parked ?? car).spec.box * 0.5;
        if (parked != null) park(parked, broadside: test == 'car side');
        place(car, V3(parkedAt.x, parkedAt.y - (test == 'car side' ? other.x : other.y) - gap, 0), 0, ahead);
      case 'side':
        place(car, V3(pole.x - 0.3, pole.y - half.x - _slideIn, 0), 90 * deg, ahead);
      case 'angle':
        place(car, V3(angled.centre.x, angled.centre.y - gap - 1, 0), 0, ahead);
      case 'scrape':
        final h = 10 * deg;
        final dir = Quat.axisAngle(V3.uz, -h).rotate(V3.uy);
        final x = barrier.centre.x - barrier.half.x - half.x - 1.5;
        place(car, V3(x, barrier.centre.y - 40, 0), h, dir * v);
      default:
        place(car, V3(wall.centre.x, wall.centre.y - wall.half.y - gap, 0), 0, ahead);
    }
  }
}

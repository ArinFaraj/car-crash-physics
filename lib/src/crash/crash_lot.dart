import 'dart:math' as math;

import '../drive/car.dart';
import 'loose_body.dart';
import 'solids.dart';
import '../drive/vec.dart';

class CrashLot {
  /// The walled ground the games are played on, instead of the test lot.
  final bool arena;
  CrashLot({this.arena = false});

  static const middle = V3(0, 40, 0);
  static const half = 32.0;

  /// Where the two players start, and which way they face.
  static const spawns = [(V3(-24, 40, 0), 90 * deg), (V3(24, 40, 0), -90 * deg)];

  /// Places in the arena with room to leave things.
  static const spots = [
    V3(0, 40, 0), V3(-10, 40, 0), V3(10, 40, 0), V3(0, 22, 0), V3(0, 58, 0), V3(-20, 20, 0), V3(20, 60, 0), //
    V3(-20, 60, 0), V3(20, 20, 0), V3(-6, 50, 0), V3(6, 30, 0), V3(-26, 40, 0), V3(26, 40, 0), V3(-12, 14, 0), //
    V3(12, 66, 0), V3(-12, 66, 0), V3(12, 14, 0), V3(-26, 54, 0), V3(26, 26, 0),
  ];

  static const _rampLong = 7.0;
  late final List<Solid> _arenaSolids = [
    for (final s in const [-1.0, 1.0]) ...[
      BoxSolid(V3(middle.x + s * (half + 0.5), middle.y, 0.6), const V3(0.5, half + 1, 0.6)),
      BoxSolid(V3(middle.x, middle.y + s * (half + 0.5), 0.6), const V3(half + 1, 0.5, 0.6)),
    ],
    for (final x in const [-15.0, 15.0])
      for (final y in const [29.0, 51.0]) PoleSolid(x, y, 0.7, 1.4),
    HillSolid(-7, 27, 2.2, _rampLong / 2, (_, y) => 1.1 * math.pow(y / _rampLong + 0.5, 1.7)),
    HillSolid(7, 53, 2.2, _rampLong / 2, (_, y) => 1.1 * math.pow(0.5 - y / _rampLong, 1.7)),
    BoxSolid(const V3(0, 8.6, 0.45), const V3(4, 0.6, 0.45)),
    BoxSolid(const V3(0, 71.4, 0.45), const V3(4, 0.6, 0.45)),
  ];

  static const tests = [
    'wall',
    'offset',
    'pole',
    'side',
    'angle',
    'scrape',
    'wheel',
    'car side',
    'car rear',
    'corner',
    'reverse',
    'head on',
    'roll',
    'drop'
  ];

  /// Each with the speed (km/h) it works best at.
  static const stunts = {'jump': 70.0, 'barrel roll': 115.0, 'bumps': 45.0, 'bowling': 80.0, 'half pipe': 60.0};
  static const parkedAt = V3(8, 60, 0);
  static const _open = V3(0, 60, 0);
  static const _runUpTime = 0.3, _slideIn = 1.0;

  final BoxSolid wall = BoxSolid(const V3(0, 160, 1.5), const V3(12, 0.6, 1.5));
  final BoxSolid block = BoxSolid(const V3(-24, 160, 0.7), const V3(1.5, 1.5, 0.7));
  final BoxSolid angled = BoxSolid(const V3(30, 160, 1.5), const V3(9, 0.6, 1.5), yaw: 45 * deg);
  final BoxSolid barrier = BoxSolid(const V3(22, 40, 0.5), const V3(0.3, 70, 0.5));
  final PoleSolid pole = PoleSolid(-36, 160, 0.15, 6);
  // A curved kicker, and a long slope to land on behind the gap.
  static const _jumpTop = 1.7, _kick = 13.0, _gap = 13.0, _land = 20.0;
  final HillSolid kicker = HillSolid(62, 60, 2.3, _kick / 2, (_, y) => _jumpTop * math.pow(y / _kick + 0.5, 1.9));
  final HillSolid landing = HillSolid(62, 60 + _kick / 2 + _gap + _land / 2, 3.2, _land / 2,
      (_, y) => (_jumpTop - 0.2) * (0.5 - y / _land) * smoothstep(1.4 - 2 * y / _land));

  // Climbs and twists by 50 degrees. At 115 km/h a car turns over once and lands on its wheels.
  static const _twistTop = 4.4, _twistLong = 18.0;
  final HillSolid twist = HillSolid(77, 60, 2, _twistLong / 2, (x, y) {
    final k = y / _twistLong + 0.5;
    return math.max(0, _twistTop * k * k + x * math.tan(50 * deg * math.pow(k, 3.4)));
  });

  static const _bumpLong = 7.0;
  final HillSolid bumps = HillSolid(92, 80, 2.6, _bumpLong * 3, (x, y) {
    final wave = math.sin(math.pi * y / _bumpLong), side = smoothstep(x / 1.2 + 0.5);
    return 0.34 * (math.max(0, wave) * side + math.max(0, -wave) * (1 - side));
  });

  final HillSolid pipe = HillSolid(112, 90, 9, 45, (x, y) {
    final out = math.max(0, x.abs() - 2.2) / 6.8;
    return 3.6 * out * out * smoothstep((45 - y.abs()) / 9);
  });

  late final List<LooseBody> props = arena
      ? [
          for (final c in const [V3(-28, 12, 0), V3(28, 68, 0), V3(-28, 68, 0), V3(28, 12, 0)])
            for (final o in const [V3.zero, V3(0.8, 0, 0), V3(0.4, 0.7, 0)]) barrel(c + o),
        ]
      : [
          for (var row = 0; row < 4; row++)
            for (var i = 0; i <= row; i++) barrel(V3(46 + (i - row / 2) * 0.95, 60 + row * 0.9, 0)),
        ];

  static LooseBody barrel(V3 foot) {
    const radius = 0.29, tall = 0.88;
    final skin = [
      for (final z in const [0.0, 0.25, 0.5, 0.75, 1.0])
        for (var i = 0; i < 12; i++)
          V3(radius * math.cos(math.pi * i / 6), radius * math.sin(math.pi * i / 6), (z - 0.5) * tall)
    ];
    return LooseBody('barrel', 14, skin, foot + V3.uz * (tall / 2), Quat.identity, V3.zero, V3.zero,
        bounce: 0.25, lumps: const [(V3(0, 0, -0.17), 0.3), (V3(0, 0, 0.17), 0.3)])
      ..sleep();
  }

  late final List<Solid> solids = arena ? _arenaSolids : _lotSolids;
  late final List<Solid> _lotSolids = [
    wall,
    block,
    angled,
    barrier,
    pole,
    kicker,
    landing,
    twist,
    bumps,
    pipe,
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
      case 'corner':
        final x = block.centre.x - block.half.x - half.x + 0.5 * half.x;
        place(car, V3(x, block.centre.y - block.half.y - gap, 0), 0, ahead);
      case 'reverse':
        place(car, V3(wall.centre.x, wall.centre.y - wall.half.y - gap, 0), 180 * deg, ahead);
      case 'head on':
        final other = (parked ?? car).spec.box * 0.5;
        if (parked != null) {
          place(parked, V3(parkedAt.x + 0.5 * half.x, parkedAt.y, 0), 180 * deg, -ahead);
          parked.input.handbrake = 0;
        }
        place(car, V3(parkedAt.x, parkedAt.y - other.y - gap - v * _runUpTime, 0), 0, ahead);
      case 'roll':
        place(car, _open, 90 * deg, ahead);
        car.pos = car.pos + V3.uz * 0.9;
        car.angVel = car.forward * (0.35 * v);
      case 'drop':
        place(car, _open, 0, V3.zero);
        car.pos = car.pos + V3.uz * (half.y * 0.5 + v * _runUpTime);
        car.vel = -V3.uz * v;
        car.rot = (car.rot * Quat.axisAngle(V3.ux, -25 * deg)).normalized;
      case 'jump':
        if (parked != null) {
          place(parked, V3(kicker.x, kicker.y + _kick / 2 + _gap / 2, 0), 90 * deg, V3.zero);
          parked.input.handbrake = 1;
        }
        place(car, V3(kicker.x, kicker.y - _kick / 2 - gap - 2, 0), 0, ahead);
      case 'barrel roll':
        place(car, V3(twist.x, twist.y - _twistLong / 2 - gap - 2, 0), 0, ahead);
      case 'bumps':
        place(car, V3(bumps.x, bumps.y - bumps.halfY - gap - 1, 0), 0, ahead);
      case 'half pipe':
        place(
            car, V3(pipe.x, pipe.y - pipe.halfY - half.y, 0), 8 * deg, V3(math.sin(8 * deg), math.cos(8 * deg), 0) * v);
      case 'bowling':
        place(car, V3(46.1, 60 - gap - 1, 0), 0, ahead);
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

import 'package:car_crash_physics/car_crash_physics.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  List<Wreck> two(CrashLot lot, double kmh) => [
        for (final (at, heading, speed) in [(const V3(-12, 40, 0), 90 * deg, kmh), (const V3(0, 40, 0), 0.0, 0.0)])
          () {
            final car = fresh('sedan');
            lot.place(car, at, heading, V3(1, 0, 0) * (speed / 3.6));
            return Wreck(car, damage, lot.solids);
          }()
      ];

  void run(Match m, List<Wreck> cars, CrashLot lot, double seconds) {
    for (var i = 0; i < seconds / step; i++) {
      m.before(cars, step);
      Wreck.stepAll(cars, step, props: lot.props);
      m.after(cars, step);
    }
  }

  test('the car that is rammed loses more health than the one that rams', () {
    final lot = CrashLot(arena: true), m = Match('derby', const [])..countdown = 0;
    final cars = two(lot, 40);
    run(m, cars, lot, 2);
    final [rammer, rammed] = m.fighters;
    expect(rammed.health, lessThan(rammer.health));
    expect(rammed.health, inInclusiveRange(50, 95));
    expect(rammer.health, greaterThan(70));
  });

  test('standing still costs nothing and time ends the game', () {
    final lot = CrashLot(arena: true), m = Match('derby', const [])..countdown = 0;
    final cars = two(lot, 0);
    run(m, cars, lot, 3);
    expect(m.fighters[0].health, equals(100));
    m.time = 0.01;
    run(m, cars, lot, 0.1);
    expect(m.winner, equals(Match.draw));
  });

  test('one crash, however fast, does not end a derby', () {
    final lot = CrashLot(arena: true), m = Match('derby', const [])..countdown = 0;
    run(m, two(lot, 150), lot, 2);
    expect(m.fighters[1].health, greaterThan(55));
    expect(m.over, isFalse);
  });

  test('a star counts, a mine costs one and the tenth wins', () {
    final lot = CrashLot(arena: true), cars = two(lot, 0);
    final m = Match('hunt', const [])..countdown = 0;
    m.items.add(Item('star', cars[0].car.pos));
    run(m, cars, lot, 0.1);
    expect(m.fighters[0].score, equals(1));
    m.items.add(Item('mine', cars[0].car.pos));
    run(m, cars, lot, 0.05);
    expect(m.fighters[0].score, equals(0));
    m.fighters[1].score = Match.huntGoal;
    run(m, cars, lot, 0.05);
    expect(m.winner, equals(1));
  });
}

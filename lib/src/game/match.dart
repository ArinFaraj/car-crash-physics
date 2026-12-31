import 'dart:math' as math;

import '../crash/wreck.dart';
import '../drive/vec.dart';

/// Something lying in the arena. It is gone for [wait] seconds after a car touched it.
class Item {
  String kind;
  V3 at;
  double wait = 0;
  Item(this.kind, this.at);
  bool get live => wait <= 0;
}

class Fighter {
  double health = 100;
  int score = 0;
  double boost = 0, shield = 0, stuck = 0, sore = 0;
}

/// The rules of a game for two cars.
///
/// derby: crashes and hazards take health, the last car running wins, or the healthier one when time is up.
/// hunt: the first to [huntGoal] stars wins, or the one with more when time is up. Hazards cost a star.
/// team: both collect [teamGoal] stars before time is up. Hazards cost seconds.
class Match {
  static const modes = ['derby', 'hunt', 'team'];
  static const huntGoal = 10, teamGoal = 20;
  static const draw = -1, teamWon = 2, teamLost = 3;
  static const _reach = 2.2, _countdown = 3.0;
  // Speed lost in one step (m/s) that is only a car resting or leaning on something, and health lost per m/s above it.
  static const _leaning = 0.12, _hurt = 2.0, _worst = 30.0;

  final String mode;
  final math.Random _random;
  final List<Fighter> fighters = [Fighter(), Fighter()];
  final List<Item> items = [];

  /// What happened since it was last read, for sounds and pictures.
  final List<Map<String, Object>> events = [];

  /// Players whose car has to be put back whole.
  final Set<int> respawns = {};

  double countdown = _countdown;
  double time;
  int? winner;

  /// [spots]: free places in the arena.
  Match(this.mode, List<V3> spots, {int seed = 1})
      : time = mode == 'team' ? 100 : 150,
        _random = math.Random(seed) {
    final free = [...spots]..shuffle(_random);
    final kinds = [
      if (mode != 'derby') ...['star', 'star', 'star', 'star', 'star'],
      'repair',
      if (mode == 'derby') 'repair',
      'boost',
      'boost',
      'shield',
      'mine',
      'mine',
      'mine',
      'tnt',
      'tnt',
      'oil',
      'oil',
    ];
    for (final (i, kind) in kinds.indexed) {
      if (i < free.length) items.add(Item(kind, free[i]));
    }
  }

  bool get started => countdown <= 0;
  bool get over => winner != null;

  final List<V3> _was = [V3.zero, V3.zero];

  /// Before a step of the physics: pushes from what the cars carry with them.
  void before(List<Wreck> cars, double dt) {
    for (final (i, w) in cars.indexed) {
      _was[i] = w.car.vel;
      final f = fighters[i], car = w.car;
      if (f.boost > 0 && car.input.throttle > 0 && car.speed < 40) car.vel = car.vel + car.forward * (9 * dt);
    }
  }

  /// After a step of the physics: harm from crashes, things picked up, and who has won.
  void after(List<Wreck> cars, double dt) {
    // Runs a second past zero, for as long as the screen says go.
    final waiting = !started;
    if (countdown > -1) countdown -= dt;
    if (waiting) return;
    if (over) return;
    time = math.max(0, time - dt);
    final away = cars[1].car.pos - cars[0].car.pos;
    final between = away.len > 0.01 ? away.norm : V3.uy;
    final closing = [math.max(0.0, _was[0].dot(between)), math.max(0.0, -_was[1].dot(between))];
    final touching = away.len < 6;
    for (final (i, w) in cars.indexed) {
      final f = fighters[i];
      f.boost = math.max(0, f.boost - dt);
      f.shield = math.max(0, f.shield - dt);
      f.sore = math.max(0, f.sore - _worst / 2 * dt);
      final lost = w.impulse / w.car.spec.mass - _leaning;
      if (mode == 'derby' && lost > 0) {
        // Who drives into whom matters: the one that was hit takes more than the one that did the hitting.
        final total = closing[0] + closing[1];
        final share = touching && total > 0.5 ? 0.3 + 1.4 * closing[1 - i] / total : 0.6;
        // A shield softens a crash but does not stop it, else it would be a free ram.
        _harm(i, lost * _hurt * share * (f.shield > 0 ? 0.5 : 1));
      }
      for (final item in items) {
        if (!item.live) continue;
        final d = w.car.pos - item.at;
        if (d.x * d.x + d.y * d.y < _reach * _reach && d.z.abs() < 2.5) _take(i, w, item);
      }
      final beaten = w.car.up.z < 0.35 || (w.engine?.isDead ?? false) || w.car.wheels.any((q) => q.gone);
      f.stuck = beaten ? f.stuck + dt : 0;
      if (f.stuck > 2.5) {
        f.stuck = 0;
        ask(i);
      }
    }
    for (final item in items) {
      if (item.wait > 0 && (item.wait -= dt) <= 0) _move(item, cars);
    }
    _judge();
  }

  /// Puts the car of player [i] back whole, which costs some health in a derby.
  void ask(int i) {
    if (!started || over || respawns.contains(i)) return;
    respawns.add(i);
    if (mode == 'derby') fighters[i].health = math.max(0, fighters[i].health - 8);
    fighters[i].shield = 2;
  }

  // No single crash takes more than [_worst], so a derby is never over in one or two hits.
  void _harm(int i, double by) {
    final f = fighters[i], real = math.min(by, _worst - f.sore);
    if (real <= 0) return;
    f.sore += real;
    f.health = math.max(0, f.health - real);
  }

  void _take(int i, Wreck w, Item item) {
    final f = fighters[i], car = w.car;
    events.add({
      'kind': item.kind,
      'player': i,
      'at': [item.at.x, item.at.y, item.at.z]
    });
    item.wait = item.kind == 'star' ? 1.5 : 9;
    switch (item.kind) {
      case 'star':
        f.score++;
      case 'repair':
        f.health = math.min(100, f.health + 30);
        respawns.add(i);
      case 'boost':
        f.boost = 4;
      case 'shield':
        f.shield = 7;
      case 'oil':
        if (f.shield <= 0) car.angVel = car.angVel + V3.uz * (_random.nextBool() ? 3.2 : -3.2);
      case 'mine' || 'tnt':
        if (f.shield > 0) return;
        final big = item.kind == 'tnt';
        final out = V3(car.pos.x - item.at.x, car.pos.y - item.at.y, 0);
        car.vel = car.vel * 0.5 + V3.uz * (big ? 5.5 : 3.5) + (out.len > 0.01 ? out.norm * (big ? 4.0 : 1.5) : V3.zero);
        car.angVel = car.angVel + car.forward * (_random.nextDouble() - 0.5) * (big ? 2.0 : 1.0);
        if (mode == 'derby') _harm(i, big ? 18 : 11);
        if (mode == 'hunt') f.score = math.max(0, f.score - 1);
        if (mode == 'team') time = math.max(0, time - (big ? 6 : 4));
    }
  }

  // Stars and hazards come back somewhere else, clear of both cars.
  void _move(Item item, List<Wreck> cars) {
    if (const ['repair', 'boost', 'shield'].contains(item.kind)) return;
    final spots = [for (final other in items) other.at];
    for (var tries = 0; tries < 20; tries++) {
      final p = V3(-26 + 52 * _random.nextDouble(), 14 + 52 * _random.nextDouble(), 0);
      final free = !cars.first.solids.any((s) => s.near(p + V3.uz * 0.5, 1.5));
      if (free && spots.every((s) => (s - p).len > 5) && cars.every((w) => (w.car.pos - p).len > 9)) {
        item.at = p;
        return;
      }
    }
  }

  void _judge() {
    final [a, b] = fighters;
    int ahead(num x, num y) => x > y ? 0 : (y > x ? 1 : draw);
    switch (mode) {
      case 'derby':
        if (a.health <= 0 || b.health <= 0 || time <= 0) winner = ahead(a.health, b.health);
      case 'hunt':
        if (a.score >= huntGoal || b.score >= huntGoal || time <= 0) winner = ahead(a.score, b.score);
      case 'team':
        if (a.score + b.score >= teamGoal) {
          winner = teamWon;
        } else if (time <= 0) {
          winner = teamLost;
        }
    }
    if (over) events.add({'kind': 'over'});
  }
}

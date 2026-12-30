import 'dart:math' as math;

import '../drive/tuning.dart';
import '../drive/vec.dart';

class Wall {
  final V3 normal;
  final double offset;
  final double friction;
  const Wall(this.normal, this.offset, {this.friction = 1.0});
  double distance(V3 p) => p.dot(normal) - offset;
}

class CrashContact {
  final V3 offset;
  final Wall wall;
  final double penetration;
  double jn = 0;
  double jt = 0;
  V3 push = V3.zero;

  /// How fast the wall itself moves there.
  final V3 speed;
  CrashContact(this.offset, this.wall, this.penetration, {this.speed = V3.zero});
}

class CrashBody {
  V3 vel;
  V3 angVel;
  final double invMass;
  final V3 Function(V3 torqueWorld) invInertia;
  final double turnBudget;
  V3 move = V3.zero, turn = V3.zero;
  CrashBody(this.vel, this.angVel, this.invMass, this.invInertia, {this.turnBudget = maxTurnBudget});

  V3 pointVel(V3 r) => vel + angVel.cross(r);

  void apply(V3 r, V3 j) {
    vel = vel + j * invMass;
    angVel = angVel + invInertia(r.cross(j));
  }

  // A push from a lattice may not bring the body past these speeds; the spin limit cuts the whole push.
  void applyCapped(V3 r, V3 j) {
    double share(double before, double after, double most) =>
        after <= most ? 1 : math.min(1, ((most - before) / (after - before)).abs());
    final cut = j * share(vel.len, (vel + j * invMass).len, 100.566);
    apply(r, cut * share(angVel.len, (angVel + invInertia(r.cross(cut))).len, 2 * math.pi));
  }

  double effMass(V3 r, V3 n) {
    final k = invMass + n.dot(invInertia(r.cross(n)).cross(r));
    return k > 0 ? 1 / k : 0;
  }
}

class CrashReport {
  int sweeps = 0;
  double impulse = 0;
}

double highSpeedFriction(double mu, double speed) {
  if (speed <= 16.67) return mu;
  final boosted = 0.75 + 1.25 * math.min(1.0, 0.0360101 * speed - 0.600288);
  final cap = Tuning.v('crashFrictionCap');
  return math.max(mu, cap > 0 ? math.min(boosted, cap) : boosted);
}

// Min(7 mm, 0.05 x the smallest side of either shape), 7 mm for a car against anything of its size.
const contactSkin = 0.007;
const maxTurnBudget = 0.05, turnBudgetRefill = 0.01;

// A negative depth is a gap, which the bodies may close within the step.
double contactTarget(double depth, double vn, double restitution, double dt) {
  const unit = contactSkin / 7;
  final gap = math.min(depth + 2 * unit, 0.0) / dt;
  final push = 0.05 * clamp(depth - unit, 0, 3 * unit) / dt +
      (clamp(depth, 3 * unit, contactSkin) - 3 * unit) * math.min(720 * dt, 1 / dt);
  final bounce = -restitution * math.min(vn, 0.0);
  return gap < 0 ? gap + bounce : math.max(push, bounce);
}

// Overlap past the skin is solved as a displacement of its own, so it never becomes speed.
void unsink(List<({CrashBody a, CrashBody? b, V3 ra, V3 rb, V3 normal, double depth})> rows, double dt) {
  final deepest = rows.fold(0.0, (m, r) => math.max(m, r.depth));
  if (deepest <= contactSkin) return;
  final bodies = {
    for (final r in rows) ...[r.a, if (r.b case final b?) b]
  };
  final solved = [
    for (final r in rows)
      () {
        final b = r.b, ta = r.a.invInertia(r.ra.cross(r.normal));
        final tb = b?.invInertia(r.rb.cross(r.normal)) ?? V3.zero;
        final k = r.a.invMass +
            (b?.invMass ?? 0) +
            r.normal.dot(ta.cross(r.ra)) +
            (b == null ? 0 : r.normal.dot(tb.cross(r.rb)));
        final lever = math.max(ta.len, tb.len);
        final budget = math.min(r.a.turnBudget, b?.turnBudget ?? double.infinity);
        return (
          row: r,
          ta: ta,
          tb: tb,
          mass: k > 0 ? 1 / k : 0.0,
          most: lever < 1e-12 ? double.infinity : budget / lever
        );
      }()
  ];
  final pushed = List.filled(rows.length, 0.0);
  final maxMove = math.max(40 * dt, deepest), maxTurn = 25 * dt;
  V3 within(V3 v, double most) => v.len > most ? v * (most / v.len) : v;
  for (var sweep = 0; sweep < 16; sweep++) {
    var change = 0.0;
    for (final (i, s) in solved.indexed) {
      final r = s.row, a = r.a, b = r.b, n = r.normal;
      final moved = a.move + a.turn.cross(r.ra) - (b == null ? V3.zero : b.move + b.turn.cross(r.rb));
      final old = pushed[i];
      pushed[i] = clamp(old + s.mass * (r.depth - contactSkin - moved.dot(n)), 0, old + s.most);
      final d = pushed[i] - old;
      a.move = a.move + n * (d * a.invMass);
      a.turn = a.turn + s.ta * d;
      if (b != null) {
        b.move = b.move - n * (d * b.invMass);
        b.turn = b.turn - s.tb * d;
      }
      change = math.max(change, d.abs() * (a.invMass + (b?.invMass ?? 0)));
    }
    for (final b in bodies) {
      b.move = within(b.move, maxMove);
      b.turn = within(b.turn, maxTurn);
    }
    if (sweep >= 2 && change < 3.162e-4) break;
  }
}

void unsinkFromWalls(CrashBody body, List<CrashContact> contacts, double dt) => unsink([
      for (final c in contacts)
        (a: body, b: null, ra: c.offset, rb: V3.zero, normal: c.wall.normal, depth: c.penetration)
    ], dt);

void unsinkPairs(List<PairContact> contacts, double dt) => unsink(
    [for (final c in contacts) (a: c.a, b: c.b, ra: c.ra, rb: c.rb, normal: c.normal, depth: c.penetration)], dt);

CrashReport solveCrash(CrashBody body, List<CrashContact> contacts, double dt, double speed, {double? restitution}) {
  final report = CrashReport();
  if (contacts.isEmpty) return report;
  final maxSweeps = Tuning.v('crashSweeps').round();
  final bounce = restitution ?? Tuning.v('crashRestitution');
  final targets = [
    for (final c in contacts)
      contactTarget(c.penetration, (body.pointVel(c.offset) - c.speed).dot(c.wall.normal), bounce, dt)
  ];
  for (var s = 0; s < maxSweeps; s++) {
    var change = 0.0;
    for (var i = 0; i < contacts.length; i++) {
      final c = contacts[i];
      final n = c.wall.normal;
      final vn = (body.pointVel(c.offset) - c.speed).dot(n);
      final mn = body.effMass(c.offset, n);
      final old = c.jn;
      c.jn = math.max(0.0, c.jn + mn * (targets[i] - vn));
      final dj = c.jn - old;
      c.push = c.push + n * dj;
      if (dj != 0) body.apply(c.offset, n * dj);

      final pv = body.pointVel(c.offset) - c.speed;
      final vt = pv - n * pv.dot(n);
      final vtl = vt.len;
      if (vtl > 1e-5) {
        final t = vt * (1 / vtl);
        final mt = body.effMass(c.offset, t);
        final mu = highSpeedFriction(c.wall.friction, speed);
        final want = -mt * vtl;
        final oldT = c.jt;
        c.jt = clamp(c.jt + want, -mu * c.jn, mu * c.jn);
        final djt = c.jt - oldT;
        if (djt != 0) body.apply(c.offset, t * djt);
        c.push = c.push + t * djt;
        change = math.max(change, djt.abs() * body.invMass);
      }
      change = math.max(change, dj.abs() * body.invMass);
    }
    report.sweeps = s + 1;
    if (change < 3.162e-4) break;
  }
  unsinkFromWalls(body, contacts, dt);
  report.impulse = contacts.fold(0.0, (a, c) => a + c.jn);
  return report;
}

class PairContact {
  final CrashBody a;
  final CrashBody b;
  final V3 ra;
  final V3 rb;
  final V3 normal;
  final double penetration;
  final double friction;
  final double restitution;
  double jn = 0;
  double jt = 0;
  V3 push = V3.zero;
  PairContact(this.a, this.b, this.ra, this.rb, this.normal, this.penetration, this.friction, this.restitution);

  V3 relVel() => a.pointVel(ra) - b.pointVel(rb);

  double effMass(V3 d) {
    final k =
        a.invMass + b.invMass + d.dot(a.invInertia(ra.cross(d)).cross(ra)) + d.dot(b.invInertia(rb.cross(d)).cross(rb));
    return k > 0 ? 1 / k : 0;
  }

  void apply(V3 j) {
    a.apply(ra, j);
    b.apply(rb, -j);
  }
}

double combineFriction(double a, double b) => a * b;
double combineRestitution(double a, double b) => math.min(a * b, 0.9);

double grabFriction(double mu, double closing, double cap) {
  if (closing <= 16.7) return mu;
  return math.max(mu, math.min(cap, 0.75 + 1.25 * clamp((closing - 16.7) / 27.8, 0, 1)));
}

int solvePairs(List<PairContact> contacts, double dt) {
  if (contacts.isEmpty) return 0;
  final targets = [for (final c in contacts) contactTarget(c.penetration, c.relVel().dot(c.normal), c.restitution, dt)];
  final maxSweeps = Tuning.v('crashSweeps').round();
  var sweeps = 0;
  for (var s = 0; s < maxSweeps; s++) {
    var change = 0.0;
    for (var i = 0; i < contacts.length; i++) {
      final c = contacts[i];
      final n = c.normal;
      final vn = c.relVel().dot(n);
      final old = c.jn;
      c.jn = math.max(0.0, c.jn + c.effMass(n) * (targets[i] - vn));
      final dj = c.jn - old;
      c.push = c.push + n * dj;
      if (dj != 0) c.apply(n * dj);
      final rv = c.relVel();
      final vt = rv - n * rv.dot(n);
      final vtl = vt.len;
      if (vtl > 1e-5) {
        final t = vt * (1 / vtl);
        final oldT = c.jt;
        c.jt = clamp(c.jt - c.effMass(t) * vtl, -c.friction * c.jn, c.friction * c.jn);
        final djt = c.jt - oldT;
        if (djt != 0) c.apply(t * djt);
        c.push = c.push + t * djt;
        change = math.max(change, djt.abs() * (c.a.invMass + c.b.invMass));
      }
      change = math.max(change, dj.abs() * (c.a.invMass + c.b.invMass));
    }
    sweeps = s + 1;
    if (change < 3.162e-4) break;
  }
  unsinkPairs(contacts, dt);
  return sweeps;
}

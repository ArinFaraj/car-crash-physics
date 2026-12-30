import 'dart:math' as math;

import '../damage/damage.dart' show RigidFit;

import 'crash.dart';
import 'solids.dart';
import '../drive/vec.dart';

// Where a part of the car has gone: takes a point p of the car body to [to] + [turn] (p - [from]).
class PartDrift {
  final V3 from, to;
  final Quat turn;
  const PartDrift(this.from, this.to, this.turn);

  V3 at(V3 p) => to + turn.rotate(p - from);

  factory PartDrift.of(RigidFit f) {
    V3 v(List<double> a) => V3(a[0], a[1], a[2]);
    return PartDrift(v(f.restCentre), v(f.centre), Quat(f.quat[0], f.quat[1], f.quat[2], f.quat[3]).normalized);
  }
}

/// What a loose body can run into that moves: a car.
abstract class Bumper {
  bool nearBody(V3 centre, double reach);

  /// The surface of the car next to a point, how far off it is, and how fast it moves there.
  ({V3 normal, double gap, V3 speed})? surface(V3 p, double enough);

  /// What the body gave the car back.
  void shove(V3 at, V3 push);
}

/// A rigid thing that flies and rolls on its own: a bonnet or a wheel that came off, or a barrel in the way.
class LooseBody {
  static const _rest = 0.05, _settle = 0.5, _slow = 0.4, _damping = 8.0, _deepest = 0.3, _sink = 0.012;
  static const _rolls = 0.6, _held = 0.06;
  static const _air = 0.5 * 1.2 * 1.1, _fastest = 60.0, _whirl = 30.0;

  final String name;
  final double mass, friction, bounce;

  /// Points of its outside from the centre of mass, and round lumps for contact with other bodies.
  final List<V3> points;
  final List<(V3, double)> lumps;
  late final double reach = points.map((p) => p.len).reduce(math.max);

  // How much wind each side catches (m2).
  late final V3 _sail;
  final List<V3> _inertia;
  late final List<V3> _inverse = _invert(_inertia);
  V3 pos, vel, spin;
  Quat rot;
  double _still = 0, _shut = 0;

  /// [solid]: every bit of the body with its weight, to work out how it turns. The outside where there is none.
  LooseBody(this.name, this.mass, this.points, this.pos, this.rot, this.vel, this.spin,
      {this.friction = 0.6, this.bounce = 0.1, this.lumps = const [], List<V3>? solid, double fill = 1})
      : _inertia = _inertiaOf(solid ?? points, mass) {
    var lo = points.first, hi = lo;
    for (final p in points) {
      lo = V3(math.min(lo.x, p.x), math.min(lo.y, p.y), math.min(lo.z, p.z));
      hi = V3(math.max(hi.x, p.x), math.max(hi.y, p.y), math.max(hi.z, p.z));
    }
    final s = hi - lo;
    _sail = V3(s.y * s.z, s.x * s.z, s.x * s.y) * (_air * fill);
  }

  /// A body in the shape of [cloud], points spread evenly over something that weighs [mass]. [middle] of [cloud] ends
  /// up in the centre of mass.
  static (V3 middle, List<V3> all, List<V3> outside) shape(List<V3> cloud) {
    final middle = cloud.reduce((a, b) => a + b) * (1 / cloud.length);
    final all = [for (final p in cloud) p - middle];
    return (middle, all, _outside(all));
  }

  // The furthest points in many directions, then the ones furthest from those.
  static List<V3> _outside(List<V3> all) {
    if (all.length <= 48) return all;
    const ways = 40, most = 56;
    final picked = <V3>{};
    for (var i = 0; i < ways; i++) {
      final z = 1 - (2 * i + 1) / ways, r = math.sqrt(1 - z * z), a = i * 2.39996323;
      final d = V3(r * math.cos(a), r * math.sin(a), z);
      picked.add(all.reduce((p, q) => p.dot(d) >= q.dot(d) ? p : q));
    }
    final gap = [for (final p in all) picked.map((q) => (p - q).len).reduce(math.min)];
    while (picked.length < most) {
      var far = 0;
      for (var i = 1; i < all.length; i++) {
        if (gap[i] > gap[far]) far = i;
      }
      if (gap[far] < 0.02) break;
      picked.add(all[far]);
      for (var i = 0; i < all.length; i++) {
        gap[i] = math.min(gap[i], (all[i] - all[far]).len);
      }
    }
    return picked.toList();
  }

  bool get resting => _still >= _settle;

  void sleep() => _still = _settle;

  V3 at(int i) => pos + rot.rotate(points[i]);

  double get height => points.map((p) => (pos + rot.rotate(p)).z).reduce(math.min);

  static List<V3> _inertiaOf(List<V3> bits, double mass) {
    final kg = mass / bits.length, least = mass * 2e-4;
    var xx = least, yy = least, zz = least, xy = 0.0, xz = 0.0, yz = 0.0;
    for (final p in bits) {
      xx += kg * (p.y * p.y + p.z * p.z);
      yy += kg * (p.x * p.x + p.z * p.z);
      zz += kg * (p.x * p.x + p.y * p.y);
      xy -= kg * p.x * p.y;
      xz -= kg * p.x * p.z;
      yz -= kg * p.y * p.z;
    }
    return [V3(xx, xy, xz), V3(xy, yy, yz), V3(xz, yz, zz)];
  }

  static List<V3> _invert(List<V3> m) {
    final a = m[1].cross(m[2]), b = m[2].cross(m[0]), c = m[0].cross(m[1]), k = 1 / m[0].dot(a);
    return [a * k, b * k, c * k];
  }

  V3 _by(List<V3> m, V3 v) {
    final t = rot.unrotate(v);
    return rot.rotate(V3(m[0].dot(t), m[1].dot(t), m[2].dot(t)));
  }

  V3 _turnedBy(V3 torque) => _by(_inverse, torque);

  void _glide(double dt) {
    vel = vel - V3.uz * (g * dt);
    final v = rot.unrotate(vel), k = v.len * dt / mass;
    V3 drag(double x, double y, double z) => V3(v.x * (math.exp(-_sail.x * k * x) - 1),
        v.y * (math.exp(-_sail.y * k * y) - 1), v.z * (math.exp(-_sail.z * k * z) - 1));
    vel = vel + rot.rotate(drag(1, 1, 1));
    if (vel.len > _fastest) vel = vel.norm * _fastest;
    spin = spin * math.exp(-0.2 * dt);
  }

  void step(double dt, List<Solid> solids, {Iterable<Bumper> cars = const []}) {
    final close = [
      for (final c in cars)
        if (c.nearBody(pos, reach + 0.3)) c
    ];
    if (resting) {
      if (!close.any((c) => points.any((p) => _pushes(c.surface(pos + rot.rotate(p), 0.03))))) return;
      _still = 0;
    }
    _glide(dt);
    final body = CrashBody(vel, spin, 1 / mass, _turnedBy);
    var deepest = 0.0;
    final contacts = <CrashContact>[], struck = <(Bumper, CrashContact)>[];
    for (final s in [PlaneSolid(V3.uz, 0), ...solids]) {
      if (!s.near(pos, reach + vel.len * dt)) continue;
      for (final p in points) {
        final r = rot.rotate(p), f = s.face(pos + r), gap = f.distance(pos + r);
        if (gap < -_deepest || gap + body.pointVel(r).dot(f.normal) * dt >= 0) continue;
        contacts.add(CrashContact(r, Wall(f.normal, f.offset, friction: friction), -gap));
      }
    }
    for (final c in close) {
      for (final p in points) {
        final r = rot.rotate(p), f = c.surface(pos + r, 0.6);
        if (f != null) deepest = math.min(deepest, f.gap);
        if (f == null || f.gap < -_deepest || f.gap + (body.pointVel(r) - f.speed).dot(f.normal) * dt >= 0) continue;
        final hit = CrashContact(
            r, Wall(f.normal, f.normal.dot(pos + r) - f.gap, friction: friction), math.min(-f.gap, contactSkin + _sink),
            speed: f.speed);
        contacts.add(hit);
        struck.add((c, hit));
      }
    }
    solveCrash(body, contacts, dt, 0, restitution: vel.len + reach * spin.len < 2 * _slow ? 0 : bounce);
    for (final (c, hit) in struck) {
      if (hit.jn > 0) c.shove(pos + hit.offset, -hit.push);
    }
    vel = body.vel;
    spin = body.angVel.len > _whirl ? body.angVel.norm * _whirl : body.angVel;
    final turning = _by(_inertia, spin);
    if (contacts.isNotEmpty) spin = spin * math.exp(-_rolls * dt);
    if (contacts.isNotEmpty && vel.len < _slow && spin.len < 4 * _slow) {
      vel = vel * (1 - _damping * dt);
      spin = spin * (1 - _damping * dt);
    }
    pos = pos + vel * dt + body.move;
    rot = rot.integrate(spin, dt).integrate(body.turn, 1);
    // A free body keeps its angular momentum, not its spin.
    if (contacts.isEmpty) spin = _by(_inverse, turning);
    _still = vel.len < _rest && spin.len < 6 * _rest ? _still + dt : 0;
    // The wreck has closed around it.
    _shut = deepest < -_held ? _shut + dt : 0;
    if (_shut > _settle) sleep();
  }

  static bool _pushes(({V3 normal, double gap, V3 speed})? s) =>
      s != null && s.gap < 0.02 && s.speed.dot(s.normal) > _rest;

  /// Keeps bodies with round lumps out of each other.
  static void part(List<LooseBody> bodies) {
    for (var i = 0; i < bodies.length; i++) {
      for (var j = 0; j < i; j++) {
        final a = bodies[i], b = bodies[j];
        if (a.resting && b.resting || a.lumps.isEmpty || b.lumps.isEmpty) continue;
        if ((a.pos - b.pos).len > a.reach + b.reach) continue;
        a._bump(b);
      }
    }
  }

  void _bump(LooseBody o) {
    var deep = 0.0;
    late V3 n, at;
    for (final (p, r) in lumps) {
      for (final (q, s) in o.lumps) {
        final a = pos + rot.rotate(p), b = o.pos + o.rot.rotate(q), d = a - b, in_ = r + s - d.len;
        if (in_ <= deep || d.len < 1e-6) continue;
        (deep, n, at) = (in_, d.norm, b + d.norm * (s - in_ / 2));
      }
    }
    if (deep <= 0) return;
    final ra = at - pos, rb = at - o.pos, a = CrashBody(vel, spin, 1 / mass, _turnedBy);
    final b = CrashBody(o.vel, o.spin, 1 / o.mass, o._turnedBy);
    final into = (a.pointVel(ra) - b.pointVel(rb)).dot(n);
    final share = o.mass / (mass + o.mass);
    pos = pos + n * (deep * share * 0.5);
    o.pos = o.pos - n * (deep * (1 - share) * 0.5);
    if (into >= 0) return;
    if (o.resting && into < -_rest) o._still = 0;
    if (resting && into < -_rest) _still = 0;
    final j = n * (-1.3 * into / (1 / a.effMass(ra, n) + 1 / b.effMass(rb, n)));
    a.apply(ra, j);
    b.apply(rb, -j);
    vel = a.vel;
    spin = a.angVel;
    o.vel = b.vel;
    o.spin = b.angVel;
  }
}

/// A part of the body that fell. It keeps its bent shape.
class LoosePart extends LooseBody {
  /// Where the part was in the frame of the car when it fell: as built, and as it hung bent.
  final PartDrift drift;
  final V3 middle;

  LoosePart(super.name, super.mass, super.points, super.pos, super.rot, super.vel, super.spin, this.drift, this.middle,
      {super.solid});

  /// Takes a point of the part as it was when it fell, in the frame of the car, to where it is in the world.
  PartDrift get flown => PartDrift(middle, pos, rot);

  PartDrift get placed => PartDrift(drift.from, pos + rot.rotate(drift.to), rot * drift.turn);
}

class LooseWheel extends LooseBody {
  static const _kg = 19.0, _around = 26;
  final int index;

  LooseWheel(this.index, double radius, double width, V3 pos, Quat rot, V3 vel, V3 spin)
      : super('wheel', _kg, _rim(radius, width), pos, rot, vel, spin,
            bounce: 0.35, friction: 0.8, solid: _rim(radius * 0.8, width), fill: 0.8);

  // A tyre has round shoulders, on a square one the wheel could stand for ever.
  static List<V3> _rim(double radius, double width) => [
        for (final (side, share) in const [(-0.5, 0.88), (-0.2, 1.0), (0.2, 1.0), (0.5, 0.88)])
          for (var i = 0; i < _around; i++)
            V3(side * width, share * radius * math.cos(2 * math.pi * (i + side) / _around),
                share * radius * math.sin(2 * math.pi * (i + side) / _around))
      ];
}

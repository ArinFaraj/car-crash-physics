import 'dart:math' as math;

import '../damage/damage.dart' show RigidFit;

import 'crash.dart';
import 'solids.dart';
import '../drive/vec.dart';

// A bonnet, wing or bumper after its last pin is gone. It keeps its bent shape and falls as one body.
// Takes a point p of the car body to [to] + [turn] (p - [from]).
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

class LoosePanel {
  static const _friction = 0.6, _rest = 0.05, _settle = 0.5, _slow = 0.4, _damping = 8.0;

  final String name;
  final double mass;
  final List<V3> points;
  late final double _reach = points.map((p) => p.len).reduce(math.max);
  late final List<V3> _inverse = _invert();
  V3 pos, vel, spin;
  Quat rot;
  double _still = 0;

  final PartDrift drift;

  // The middle of the part in the frame of the car it fell from.
  final V3 middle;
  LoosePanel(this.name, this.mass, this.points, this.pos, this.rot, this.vel, this.spin, this.drift, this.middle);

  /// Takes a point of the part as it was when it fell, in the frame of the car, to where it is in the world.
  PartDrift get flown => PartDrift(middle, pos, rot);

  PartDrift get placed => PartDrift(drift.from, pos + rot.rotate(drift.to), rot * drift.turn);

  bool get resting => _still >= _settle;

  V3 at(int i) => pos + rot.rotate(points[i]);

  List<V3> _invert() {
    final kg = mass / points.length;
    var xx = 1e-3, yy = 1e-3, zz = 1e-3, xy = 0.0, xz = 0.0, yz = 0.0;
    for (final p in points) {
      xx += kg * (p.y * p.y + p.z * p.z);
      yy += kg * (p.x * p.x + p.z * p.z);
      zz += kg * (p.x * p.x + p.y * p.y);
      xy -= kg * p.x * p.y;
      xz -= kg * p.x * p.z;
      yz -= kg * p.y * p.z;
    }
    final a = V3(yy * zz - yz * yz, xz * yz - xy * zz, xy * yz - xz * yy);
    final k = 1 / (xx * a.x + xy * a.y + xz * a.z);
    return [
      a * k,
      V3(a.y, xx * zz - xz * xz, xy * xz - xx * yz) * k,
      V3(a.z, xy * xz - xx * yz, xx * yy - xy * xy) * k,
    ];
  }

  V3 _turnedBy(V3 torque) {
    final t = rot.unrotate(torque);
    return rot.rotate(V3(_inverse[0].dot(t), _inverse[1].dot(t), _inverse[2].dot(t)));
  }

  void step(double dt, List<Solid> solids) {
    if (resting) return;
    final body = CrashBody(vel - V3.uz * (g * dt), spin, 1 / mass, _turnedBy);
    final near = [
      PlaneSolid(V3.uz, 0, friction: _friction),
      for (final s in solids)
        if (s.near(pos, _reach + vel.len * dt)) s
    ];
    final contacts = <CrashContact>[];
    for (var i = 0; i < points.length; i++) {
      final r = rot.rotate(points[i]);
      for (final s in near) {
        final f = s.face(pos + r), gap = f.distance(pos + r);
        if (gap + body.pointVel(r).dot(f.normal) * dt < 0) {
          contacts.add(CrashContact(r, Wall(f.normal, f.offset, friction: _friction), -gap));
        }
      }
    }
    solveCrash(body, contacts, dt, 0);
    vel = body.vel;
    spin = body.angVel;
    if (contacts.isNotEmpty && vel.len < _slow && spin.len < 4 * _slow) {
      vel = vel * (1 - _damping * dt);
      spin = spin * (1 - _damping * dt);
    }
    pos = pos + vel * dt + body.move;
    rot = rot.integrate(spin, dt).integrate(body.turn, 1);
    _still = vel.len < _rest && spin.len < 6 * _rest ? _still + dt : 0;
  }
}

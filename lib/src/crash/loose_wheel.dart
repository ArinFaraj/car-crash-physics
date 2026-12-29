import 'dart:math' as math;

import 'solids.dart';
import '../drive/vec.dart';

class LooseWheel {
  static const _bounce = 0.45, _rollingDrag = 0.6, _sideGrip = 6.0, _tipSpeed = 2.5;

  final int index;
  final double radius, width;
  V3 pos, vel;
  double heading, spin, turned = 0, lean = 0, _leanRate = 0;

  LooseWheel(this.index, this.radius, this.width, this.pos, this.vel, this.heading, this.spin);

  bool get resting => lean >= math.pi / 2 && vel.len < 0.05;

  void step(double dt, List<Solid> solids) {
    if (resting) return;
    vel = vel - V3.uz * (g * dt);
    for (final s in solids) {
      if (!s.near(pos, radius)) continue;
      final f = s.face(pos);
      final into = vel.dot(f.normal);
      if (f.distance(pos) < width / 2 && into < 0) vel = vel - f.normal * ((1 + _bounce) * into);
    }
    pos = pos + vel * dt;
    turned += spin * dt;
    final floor = radius * math.cos(lean) + width / 2 * math.sin(lean);
    if (pos.z > floor) return;
    pos = V3(pos.x, pos.y, floor);
    if (vel.z < 0) vel = V3(vel.x, vel.y, vel.z < -0.6 ? -vel.z * _bounce : 0);
    final along = V3(math.sin(heading), math.cos(heading), 0);
    final flat = V3(vel.x, vel.y, 0);
    final roll = flat.dot(along);
    final slid = (flat - along * roll) * math.exp(-_sideGrip * dt);
    final slowed = roll.sign * math.max(0, roll.abs() - (lean > 0.8 ? 5 : _rollingDrag) * dt);
    vel = along * slowed + slid + V3(0, 0, vel.z);
    spin = slowed / radius;
    if (slowed.abs() > _tipSpeed && lean < 0.5) return;
    _leanRate += g / radius * math.sin(math.max(lean, 0.05)) * dt * 0.5;
    lean = math.min(math.pi / 2, lean + _leanRate * dt);
  }
}

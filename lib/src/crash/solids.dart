import 'dart:math' as math;

import '../drive/vec.dart';

class Face {
  final V3 normal;
  final double offset;
  const Face(this.normal, this.offset);
  double distance(V3 p) => p.dot(normal) - offset;
}

/// Something a car can drive on besides the flat ground.
abstract class Road implements Solid {
  /// The surface a wheel with its hub at [p] would touch, null where there is none.
  Face? under(V3 p);

  /// How high the surface is above the flat ground, 0 where there is none.
  double heightAt(double x, double y);
}

abstract class Solid {
  double get friction;
  bool get round;
  Face face(V3 p);
  Face? faceAlong(V3 normal, V3 p);
  bool near(V3 centre, double reach);
}

class BoxSolid implements Solid {
  final V3 centre, half;
  final double yaw;
  @override
  final double friction;
  @override
  bool get round => false;
  late final V3 _x = V3(math.cos(yaw), math.sin(yaw), 0);
  late final V3 _y = V3(-math.sin(yaw), math.cos(yaw), 0);
  late final double _reach = half.len;

  BoxSolid(this.centre, this.half, {this.yaw = 0, this.friction = 1});

  @override
  Face face(V3 p) {
    final d = p - centre;
    final x = d.dot(_x), y = d.dot(_y);
    final ox = x.abs() - half.x, oy = y.abs() - half.y, oz = d.z.abs() - half.z;
    final V3 n;
    final double h;
    if (ox >= oy && ox >= oz) {
      n = x >= 0 ? _x : -_x;
      h = half.x;
    } else if (oy >= oz) {
      n = y >= 0 ? _y : -_y;
      h = half.y;
    } else {
      n = V3(0, 0, d.z >= 0 ? 1 : -1);
      h = half.z;
    }
    return Face(n, n.dot(centre) + h);
  }

  @override
  Face? faceAlong(V3 normal, V3 p) {
    final d = p - centre;
    final nx = normal.dot(_x).abs(), ny = normal.dot(_y).abs();
    if (nx < 0.5 && d.dot(_x).abs() > half.x || ny < 0.5 && d.dot(_y).abs() > half.y) return null;
    if (normal.z.abs() < 0.5 && (d.z > half.z || d.z < -half.z && centre.z > half.z)) return null;
    final h = nx > 0.5 ? half.x : (ny > 0.5 ? half.y : half.z);
    return Face(normal, normal.dot(centre) + h);
  }

  @override
  bool near(V3 c, double reach) {
    final d = c - centre;
    if (d.len > reach + _reach) return false;
    return d.dot(_x).abs() < half.x + reach && d.dot(_y).abs() < half.y + reach && d.z.abs() < half.z + reach;
  }
}

class PoleSolid implements Solid {
  final double x, y, radius, height;
  @override
  final double friction;
  @override
  bool get round => true;
  PoleSolid(this.x, this.y, this.radius, this.height, {this.friction = 1});

  @override
  Face face(V3 p) {
    final dx = p.x - x, dy = p.y - y;
    final l = math.sqrt(dx * dx + dy * dy);
    if (p.z - height > l - radius) return Face(V3.uz, height);
    final n = l > 1e-9 ? V3(dx / l, dy / l, 0) : V3.ux;
    return Face(n, n.x * x + n.y * y + radius);
  }

  @override
  Face? faceAlong(V3 normal, V3 p) => face(p);

  @override
  bool near(V3 c, double reach) {
    final dx = c.x - x, dy = c.y - y;
    final r = reach + radius;
    return dx * dx + dy * dy < r * r && c.z < height + reach;
  }
}

class PlaneSolid implements Solid {
  final V3 normal;
  final double offset;
  @override
  final double friction;
  @override
  bool get round => false;
  PlaneSolid(this.normal, this.offset, {this.friction = 1});

  @override
  Face face(V3 p) => Face(normal, offset);

  @override
  Face? faceAlong(V3 normal, V3 p) => face(p);

  @override
  bool near(V3 c, double reach) => normal.dot(c) - offset < reach;
}

/// A ramp or a bump: a height over a rectangle of ground, with upright sides. [height] gets metres from the middle,
/// across and along, before the turn by [yaw].
class HillSolid implements Road {
  // An edge lower than this (m) is no wall, it is where one drives on.
  static const _wall = 0.12, _tiny = 0.01;

  final double x, y, halfX, halfY, yaw;
  final double Function(double x, double y) height;
  @override
  final double friction;
  @override
  bool get round => false;
  late final V3 _x = V3(math.cos(yaw), math.sin(yaw), 0);
  late final V3 _y = V3(-math.sin(yaw), math.cos(yaw), 0);
  late final double top = _highest();

  HillSolid(this.x, this.y, this.halfX, this.halfY, this.height, {this.yaw = 0, this.friction = 0.7});

  double _highest() {
    var most = 0.0;
    for (var i = 0; i <= 16; i++) {
      for (var j = 0; j <= 64; j++) {
        most = math.max(most, height(halfX * (i / 8 - 1), halfY * (j / 32 - 1)));
      }
    }
    return most;
  }

  (double, double) _own(double wx, double wy) {
    final dx = wx - x, dy = wy - y;
    return (dx * _x.x + dy * _x.y, dx * _y.x + dy * _y.y);
  }

  V3 _world(double a, double b, double z) => V3(x + _x.x * a + _y.x * b, y + _x.y * a + _y.y * b, z);

  bool _over(double a, double b) => a.abs() <= halfX && b.abs() <= halfY;

  Face _top(double a, double b) {
    final u = clamp(a, -halfX, halfX), v = clamp(b, -halfY, halfY);
    double slope(double Function(double) f, double at, double half) {
      final lo = math.max(-half, at - _tiny), hi = math.min(half, at + _tiny);
      return (f(hi) - f(lo)) / (hi - lo);
    }

    final sx = slope((q) => height(q, v), u, halfX), sy = slope((q) => height(u, q), v, halfY);
    final n = (V3.uz - _x * sx - _y * sy).norm;
    return Face(n, n.dot(_world(u, v, height(u, v))));
  }

  @override
  double heightAt(double x, double y) {
    final (a, b) = _own(x, y);
    return _over(a, b) ? height(a, b) : 0;
  }

  @override
  Face? under(V3 p) {
    final (a, b) = _own(p.x, p.y);
    var f = _top(a, b);
    for (var i = 0; i < 2; i++) {
      final foot = p - f.normal * f.distance(p);
      final (u, v) = _own(foot.x, foot.y);
      if (!_over(u, v)) return null;
      f = _top(u, v);
    }
    return f;
  }

  @override
  Face face(V3 p) {
    final (a, b) = _own(p.x, p.y);
    var best = _top(a, b), gap = best.distance(p);
    void side(V3 n, double half, double out, double edge) {
      final d = out - half;
      if (d <= gap || edge < _wall) return;
      gap = d;
      best = Face(n, n.x * x + n.y * y + half);
    }

    final u = clamp(a, -halfX, halfX), v = clamp(b, -halfY, halfY), sa = a < 0 ? -1.0 : 1.0, sb = b < 0 ? -1.0 : 1.0;
    side(_x * sa, halfX, a.abs(), height(sa * halfX, v));
    side(_y * sb, halfY, b.abs(), height(u, sb * halfY));
    return best;
  }

  @override
  Face? faceAlong(V3 normal, V3 p) {
    final (a, b) = _own(p.x, p.y);
    if (normal.z > 0.3) {
      return _over(a, b) ? Face(normal, normal.dot(_world(a, b, height(a, b)))) : null;
    }
    final across = normal.dot(_x).abs() > 0.5, u = clamp(a, -halfX, halfX), v = clamp(b, -halfY, halfY);
    if (across ? b.abs() > halfY : a.abs() > halfX) return null;
    if (p.z > height(u, v)) return null;
    return Face(normal, normal.x * x + normal.y * y + (across ? halfX : halfY));
  }

  @override
  bool near(V3 c, double reach) {
    final (a, b) = _own(c.x, c.y);
    return a.abs() < halfX + reach && b.abs() < halfY + reach && c.z < top + reach;
  }
}

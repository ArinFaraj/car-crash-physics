import 'dart:math' as math;

import '../drive/vec.dart';

class Face {
  final V3 normal;
  final double offset;
  const Face(this.normal, this.offset);
  double distance(V3 p) => p.dot(normal) - offset;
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

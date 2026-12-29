import 'dart:math' as math;

class V3 {
  final double x, y, z;
  const V3(this.x, this.y, this.z);
  static const zero = V3(0, 0, 0);
  static const ux = V3(1, 0, 0);
  static const uy = V3(0, 1, 0);
  static const uz = V3(0, 0, 1);

  V3 operator +(V3 o) => V3(x + o.x, y + o.y, z + o.z);
  V3 operator -(V3 o) => V3(x - o.x, y - o.y, z - o.z);
  V3 operator *(double s) => V3(x * s, y * s, z * s);
  V3 operator -() => V3(-x, -y, -z);
  List<double> get xyz => [x, y, z];
  double dot(V3 o) => x * o.x + y * o.y + z * o.z;
  V3 cross(V3 o) => V3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);
  double get len => math.sqrt(x * x + y * y + z * z);
  V3 get norm {
    final l = len;
    return l > 1e-12 ? this * (1 / l) : V3.zero;
  }

  V3 mul(V3 o) => V3(x * o.x, y * o.y, z * o.z);

  @override
  String toString() => '(${x.toStringAsFixed(3)}, ${y.toStringAsFixed(3)}, ${z.toStringAsFixed(3)})';
}

class Quat {
  final double w, x, y, z;
  const Quat(this.w, this.x, this.y, this.z);
  static const identity = Quat(1, 0, 0, 0);

  factory Quat.axisAngle(V3 axis, double angle) {
    final a = axis.norm;
    final s = math.sin(angle / 2);
    return Quat(math.cos(angle / 2), a.x * s, a.y * s, a.z * s);
  }

  Quat operator *(Quat o) => Quat(
        w * o.w - x * o.x - y * o.y - z * o.z,
        w * o.x + x * o.w + y * o.z - z * o.y,
        w * o.y - x * o.z + y * o.w + z * o.x,
        w * o.z + x * o.y - y * o.x + z * o.w,
      );

  Quat get normalized {
    final l = math.sqrt(w * w + x * x + y * y + z * z);
    return Quat(w / l, x / l, y / l, z / l);
  }

  Quat get conj => Quat(w, -x, -y, -z);

  V3 rotate(V3 v) {
    final qv = V3(x, y, z);
    final t = qv.cross(v) * 2;
    return v + t * w + qv.cross(t);
  }

  V3 unrotate(V3 v) => conj.rotate(v);

  Quat integrate(V3 omega, double dt) {
    final angle = omega.len * dt;
    if (angle < 1e-12) return this;
    return (Quat.axisAngle(omega, angle) * this).normalized;
  }
}

double clamp(double v, double lo, double hi) => v < lo ? lo : (v > hi ? hi : v);
double lerp(double a, double b, double t) => a + (b - a) * t;
double smoothstep(double t) {
  final c = clamp(t, 0, 1);
  return c * c * (3 - 2 * c);
}

double sgn(double v) => v > 0 ? 1 : (v < 0 ? -1 : 0);

const double deg = math.pi / 180;
const double g = 9.8;
const double radsToRpm = 60 / (2 * math.pi);

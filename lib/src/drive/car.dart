import 'dart:math' as math;

import 'tuning.dart';
import '../crash/crash.dart';
import '../crash/solids.dart';
import 'curve.dart';
import 'data.dart';
import 'powertrain.dart';
import 'tyre.dart';
import 'vec.dart';

class Inputs {
  double throttle = 0;
  double brake = 0;
  double handbrake = 0;
  double steer = 0;

  bool burnout = false;

  double airX = 0;
  double airY = 0;
}

class Wheel {
  final WheelGeom geom;
  V3 mount;
  final double travel, sag, cornerLoad, cornerMass, k, compDamp, reboundDamp;
  final TyreModel tyre;
  final double inertia;
  double spin = 0;
  bool holdPrev = false, holdNext = false;
  V3 bend = V3.zero;

  V3 get seat => mount + bend;

  void roll(double speed) {
    spin = speed / radius;
    holdNext = false;
  }

  double diffLoad = 0;
  double compression = 0;
  double suspForce = 0;
  double steerAngle = 0;
  bool contact = false, gone = false;
  TyreResult last = TyreResult.none;
  final Abs abs = Abs();
  double fz = 0;
  double health = 1;

  bool burnoutSpin = false, burnoutHold = false;
  double deflateRate = 0;
  bool burst = false;
  double upReach = 0;
  SpringCurve? curve;
  double progression = 1, fastBump = 0, fastRebound = 0, fastBumpSpeed = 0, fastReboundSpeed = 0;
  V3 suspPush = V3.zero;
  V3 contactOffset = V3.zero;

  /// Which way is up on the road under this wheel.
  V3 road = V3.uz;
  double extLo = 1, extHi = 2;
  double unitX = 0, compressionRate = 0;
  V3? hit, hitPrev;

  double get radius {
    final rim = geom.radius * geom.rimRatio;
    if (burst) return rim;
    return geom.radius - (1 - health) * (geom.radius - rim - Tuning.v('tyreRadiusFloor'));
  }

  void puncture(double rate) {
    if (!burst && deflateRate == 0) deflateRate = rate;
  }

  void burstTyre() {
    burst = true;
    health = 0;
    deflateRate = 0;
  }

  void deflate(double dt) {
    if (deflateRate <= 0 || burst) return;
    health = math.max(0, health - (0.5 * health + deflateRate) * dt);
  }

  Wheel({
    required this.geom,
    required this.mount,
    required this.travel,
    required this.sag,
    required this.cornerLoad,
    required this.k,
    required this.compDamp,
    required this.reboundDamp,
    required this.tyre,
    required this.inertia,
  }) : cornerMass = cornerLoad / g;
}

class Car {
  // A rubber bump stop gives back this share of its push.
  static const _bumpReturn = 0.2;

  final CarSpec spec;
  final Engine engine;
  bool engineCut = false;
  final Gearbox gearbox;
  final List<Wheel> wheels = [];
  final Inputs input = Inputs();

  V3 pos = V3.zero;
  Quat rot = Quat.identity;
  V3 vel = V3.zero;
  V3 angVel = V3.zero;
  late V3 invInertia;

  /// Typical inertia of a car over that of its solid box.
  static const _partsOverBox = V3(1.002, 0.782, 1.025);

  /// The centre of mass in the frame of the body. [pos] is where it is in the world.
  late V3 com;
  double time = 0;
  double postRatio = 0;
  V3 lastAccel = V3.zero;
  bool bodyContact = false;
  bool springGround = true;
  double turnBudget = maxTurnBudget;
  double handbrakeHeld = 0;
  int _stepIndex = 0;
  bool coastHeld = false;
  int _coastHoldStartMs = 0, _coastHoldMs = 0;
  double boxCentreZ = 0;
  double get bellyZ => boxCentreZ - spec.box.z / 2 + 0.15;
  double trackFront = 1.5, trackRear = 1.5;
  double wheelbase = 2.6;

  static bool _on(String k) => Tuning.v(k) > 0;

  Map<Wheel, double> get dataShares {
    final axleValues = spec.driveAxleValues;
    var sum = 0.0;
    for (final w in wheels) {
      final value = axleValues[w.geom.front ? 0 : 1];
      if (value > 0) sum = f32(sum + value);
    }
    final shares = <Wheel, double>{};
    if (sum <= 0) return shares;
    final inv = f32(1 / sum);
    for (final w in wheels) {
      final share = f32(axleValues[w.geom.front ? 0 : 1] * inv);
      if (share > 0) shares[w] = share;
    }
    return shares;
  }

  /// Only the shaft speed reads it, the drive torque keeps [dataShares].
  Map<Wheel, double> shaftShares(double brake) {
    final axleValues = spec.driveAxleValues;
    final braking = brake > 0 && !spec.detail.brakeKeepsDrive;
    final raw = <Wheel, double>{};
    var sum = 0.0;
    for (final w in wheels) {
      final value = axleValues[w.geom.front ? 0 : 1];
      final keep = !braking || (value > 0 && (!w.geom.front || axleValues[1] < f32(0.1)));
      raw[w] = keep && !w.burnoutHold ? value : 0.0;
      sum = f32(sum + raw[w]!);
    }
    if (sum <= 0) return raw;
    final inv = f32(1 / sum);
    return {for (final e in raw.entries) e.key: f32(inv * e.value)};
  }

  void updateBurnoutFlags() {
    final speed2 = vel.dot(vel);
    final driven = dataShares;
    final rearValue = spec.driveAxleValues[1];
    for (final w in wheels) {
      if (!input.burnout || spec.detail.noBurnout || (speed2 >= 20.25 && !w.burnoutSpin && !w.burnoutHold)) {
        w.burnoutSpin = false;
        w.burnoutHold = false;
      } else if (driven.containsKey(w) && (!w.geom.front || rearValue < f32(0.1))) {
        w.burnoutSpin = true;
      } else {
        w.burnoutHold = true;
      }
    }
  }

  late final Driveline driveline;

  Car(this.spec)
      : engine = Engine(spec),
        gearbox = Gearbox(spec) {
    final mode = spec.detail.gearboxMode == 0 ? 0 : (Tuning.v('gearboxMode') >= 2 ? 2 : spec.detail.gearboxMode);
    driveline = Driveline(spec, engine, gearbox,
        shiftSequence: _on('shiftSequence'),
        limits: _on('engineLimits'),
        mode: mode,
        shapeFirst: _on('clutchModel') && _on('shiftSequence') && _on('throttleBeforeClutch'),
        gateOn: spec.detail.engineDecoupled);
    gearbox.readRatio = _on('clutchModel') && _on('shiftSequence');
    com = spec.comOffset + V3(0, 0, Tuning.v('comZShift'));
    boxCentreZ = spec.boxCentreZ;
    final m = spec.mass;
    final b = spec.box;
    final boxInertia = V3(b.y * b.y + b.z * b.z, b.x * b.x + b.z * b.z, b.x * b.x + b.y * b.y) * (m / 12);
    final parts = spec.bike == null && _on('partInertia');
    final i = parts ? spec.partInertia ?? boxInertia.mul(_partsOverBox) : boxInertia.mul(spec.inertiaMult);
    invInertia = V3(1 / i.x, 1 / i.y, 1 / i.z);

    final front = spec.wheels.where((w) => w.front).toList();
    final rear = spec.wheels.where((w) => !w.front).toList();
    final yF = front.map((w) => w.pos.y).reduce((a, b) => a + b) / front.length;
    final yR = rear.map((w) => w.pos.y).reduce((a, b) => a + b) / rear.length;
    final shareFront = clamp((com.y - yR) / (yF - yR), 0.05, 0.95);
    final weight = spec.mass * g;

    final readSusp = _on('curvedSprings');
    final shareRaw = <double>[];
    for (final wg in spec.wheels) {
      final axle = wg.front ? spec.detail.front : spec.detail.rear;
      final lever = (wg.front ? shareFront : 1 - shareFront) / (wg.front ? front.length : rear.length);
      shareRaw.add(readSusp && axle.share > 0 ? axle.share : lever);
    }
    final shareSum = shareRaw.fold(0.0, (a, b) => a + b);
    for (var i = 0; i < spec.wheels.length; i++) {
      final wg = spec.wheels[i];
      final s = wg.front ? spec.suspF : spec.suspR;
      final axle = wg.front ? spec.detail.front : spec.detail.rear;
      final tyre = TyreModel(
        wg.front ? spec.tyreFront : spec.tyreRear,
        wg.front ? spec.roadPeakF : spec.roadPeakR,
        wg.front ? spec.roadSlideF : spec.roadSlideR,
      );
      final inertia = spec.wheelMass * wg.radius * wg.radius * Tuning.v('wheelInertiaFactor');
      if (readSusp) {
        final load = weight * math.max(0.01, shareRaw[i] / shareSum);
        final f = math.min(s.lower + s.raise, -0.001);
        final upReach = math.max(0.001, s.upper + math.max(-s.upper, s.raise));
        final x0 = -f;
        wheels.add(Wheel(
          geom: wg,
          mount: wg.pos - com - V3(0, 0, x0),
          travel: upReach - f,
          sag: x0,
          cornerLoad: load,
          k: load / x0,
          compDamp: s.compDamp,
          reboundDamp: s.reboundDamp,
          tyre: tyre,
          inertia: inertia,
        )
          ..upReach = upReach
          ..curve = axle.curve
          ..progression = axle.progression
          ..fastBump = axle.fastBump
          ..fastRebound = axle.fastRebound
          ..fastBumpSpeed = axle.fastBumpSpeed
          ..fastReboundSpeed = axle.fastReboundSpeed
          ..extLo = axle.extLo
          ..extHi = axle.extHi);
        continue;
      }
      final load = weight * (wg.front ? shareFront : 1 - shareFront) / (wg.front ? front.length : rear.length);
      final sag = Tuning.v('sagIsLowerLimit') > 0 ? s.lower.abs() : 0.6 * (s.upper + s.lower.abs());
      final travel = math.max(0.001, s.upper + s.lower.abs() + s.raise);
      final k = load / math.max(0.01, sag);
      wheels.add(Wheel(
        geom: wg,
        mount: wg.pos - com - V3(0, 0, sag + s.raise),
        travel: travel,
        sag: sag,
        cornerLoad: load,
        k: k,
        compDamp: s.compDamp,
        reboundDamp: s.reboundDamp,
        tyre: tyre,
        inertia: inertia,
      ));
    }
    if (front.length == 2) {
      trackFront = (front[0].pos.x - front[1].pos.x).abs();
    }
    if (rear.length == 2) {
      trackRear = (rear[0].pos.x - rear[1].pos.x).abs();
    }
    wheelbase = math.max(0.5, yF - yR);
    final groundZ = spec.wheels.map((w) => w.pos.z - w.radius).reduce(math.min);
    pos = V3(0, 0, com.z - groundZ);
  }

  V3 get forward => rot.rotate(V3.uy);
  V3 get right => rot.rotate(V3.ux);
  V3 get up => rot.rotate(V3.uz);
  double get speed => vel.dot(forward);

  /// Moves the centre of mass inside the body, which stays where it is.
  void moveCentre(V3 to) {
    final by = to - com, off = rot.rotate(by);
    vel = pointVel(off);
    pos = pos + off;
    com = to;
    for (final w in wheels) {
      w.mount = w.mount - by;
    }
  }

  V3 pointVel(V3 worldOffset) => vel + angVel.cross(worldOffset);

  V3 _tyreTorque(Wheel w, V3 offset, V3 fTyre) {
    final s = w.geom.front ? spec.suspF : spec.suspR;
    final r = rot.unrotate(offset);
    final f = rot.unrotate(fTyre);
    final armHeight = Tuning.v('tyreArmHeightRef') >= 2
        ? -(r.z + com.z)
        : Tuning.v('tyreArmHeightRef') > 0
            ? w.radius - w.geom.pos.z
            : w.radius;
    final hRoll = s.rollArmMult > 0 ? s.rollArmMult * armHeight : s.rollCentreHeight;
    final hPitch = s.pitchArmMult > 0 ? s.pitchArmMult * armHeight : 0.75 * s.rollCentreHeight;
    final rRoll = V3(r.x, r.y, math.min(0, r.z + hRoll));
    final rPitch = V3(r.x, r.y, math.min(0, r.z + hPitch));
    return rot.rotate(V3(rPitch.cross(f).x, rRoll.cross(f).y, r.cross(f).z));
  }

  final List<Wall> walls = [];

  /// Ramps and bumps under the wheels. The flat ground is always there.
  List<Road> roads = const [];
  CrashReport lastCrash = CrashReport();
  double crashImpulseTotal = 0;
  double peakCrashImpulse = 0;

  void _solveWalls(double dt) {
    final b = spec.box * 0.5;
    final contacts = <CrashContact>[];
    for (final w in walls) {
      for (final sx in [-1.0, 1.0]) {
        for (final sy in [-1.0, 1.0]) {
          for (final sz in [-1.0, 1.0]) {
            final local = V3(sx * b.x, sy * b.y, sz * b.z + boxCentreZ + (sz < 0 ? 0.15 : 0)) - com;
            final off = rot.rotate(local);
            final d = w.distance(pos + off);
            if (d >= 0) continue;
            contacts.add(CrashContact(off, w, -d));
          }
        }
      }
    }
    if (contacts.isEmpty) return;
    final body = crashBody();
    lastCrash = solveCrash(body, contacts, dt, vel.len);
    takeCrashBody(body);
    crashImpulseTotal += lastCrash.impulse;
    peakCrashImpulse = math.max(peakCrashImpulse, lastCrash.impulse);
  }

  double bikeLean = 0;

  double get bikeLeanRef => 0.4 * gearboxSpeedRemap(spec.gearboxMaxSpeed);

  V3 _bikeLeanTorque(BikeSpec b, double dt) {
    final steer = input.steer;
    final v = speed.abs();
    final target = math.atan(steer * b.stickLeanMult * math.min(1.0, v / math.max(1e-3, bikeLeanRef)));
    final f = math.pow(b.leanReturnFrac, dt).toDouble();
    var k = f;
    if (bikeLean.abs() < target.abs() && bikeLean.sign == target.sign && b.maxBank > 0) {
      final x = math.min(b.maxBank, bikeLean.abs()) / b.maxBank;
      final c = x >= 1 ? 0.0 : math.cos(x * math.pi / 2);
      k = (1 - c) * (1 - f) + f;
    } else if (steer.abs() < 0.01) {
      k = 0.97 * f;
    }
    bikeLean = clamp(target + k * (bikeLean - target), -b.maxBank, b.maxBank);

    final fwd = forward;
    final r = right;
    final lean = -math.atan2(r.z, math.sqrt(r.x * r.x + r.y * r.y));
    var err = bikeLean - lean;
    if (up.z < 0) err = -err;
    final rollRate = angVel.dot(fwd);
    const maxAccel = 130.0;
    final a = clamp(2 * (err - dt * rollRate) / (dt * dt), -maxAccel, maxAccel);
    return fwd * (a / invInertia.y);
  }

  V3 _bikeBalanceTorque(BikeSpec b) {
    final front = wheels.firstWhere((w) => w.geom.front);
    final rear = wheels.firstWhere((w) => !w.geom.front);
    final v = speed;
    if (v <= 1 || front.contact == rear.contact) return V3.zero;
    final speedFactor = math.min(1.0, v * 0.1);
    final pitch = math.asin(clamp(forward.z, -1, 1));
    final iPitch = 1 / invInertia.x;
    if (front.contact) {
      final d = pitch - b.stoppieBalancePoint;
      var t = V3.zero;
      if (d < -0.05) {
        final f = clamp((-d - 0.05) / 1.95, 0, 1);
        t = right * (f * speedFactor * b.frontBalanceMult * iPitch);
      }
      if (input.brake > 0) {
        final rearW = pos + rot.rotate(rear.seat);
        final vLat = pointVel(rearW - pos).dot(right);
        final s = vLat >= 0 ? math.sqrt(vLat) : -math.sqrt(-vLat);
        final yaw = clamp(-10 * s / invInertia.z, -1000, 1000);
        t = t + up * yaw;
      }
      return t;
    }
    final d = pitch - b.wheelieBalancePoint;
    if (d <= 0.05) return V3.zero;
    final f = math.min(1.0, (d - 0.05) / 1.95);
    final a = f * speedFactor * b.rearBalanceMult * (b.wheelieSpeedTerm >= 0 ? b.wheelieSpeedTerm / v : 1);
    return right * (-a * iPitch);
  }

  ({double deflection, double residual, double compression}) contactSplit(Wheel w, double d, double latZ, double upz,
      [double? unitX]) {
    final detail = spec.detail;
    final r = w.geom.radius, rim = r * w.geom.rimRatio;
    final sidewall = r - rim;
    final dMax = w.burst
        ? 0.0
        : math.min(sidewall, detail.tyreSquash * sidewall + (1 - w.health) * (r - (Tuning.v('tyreRadiusFloor') + rim)));
    final soft = w.burst ? 0.0 : sidewall * detail.tyreSoft;
    final d0 = clamp(1 - latZ.abs() * detail.tyreSideLoss, 0, 1) * dMax;
    final e = d0 + w.sag;
    double t;
    if (e <= d) {
      final d1 = math.max(d0, soft);
      final s = (d - e) / ((w.travel - e) + d1);
      t = (s < 0 ? 0.0 : math.min(1.0, s)) * (d1 - d0) + d0;
    } else if (e < 1e-6) {
      t = 0;
    } else {
      t = d0 * clamp(d / e, 0, 1);
    }
    t = math.max(0.0, math.min(d - 0.01, t * math.max(0.0, upz)));
    final residual = d - t < 0 ? 0.0 : math.min(w.travel, d - t);
    final x = unitX ?? residual;
    final tyrePart = math.max(0.0, residual - x + t);
    final extra = tyrePart > 0 ? detail.tyreOverload * math.max(0.0, tyrePart - dMax) : 0.0;
    return (deflection: t, residual: residual, compression: x + math.min(extra, math.max(0.0, w.travel - x)));
  }

  double extensionLimit(Wheel w, double xNew, double dt, V3 upv) {
    final xPrev = w.unitX;
    final rate = w.extLo + (w.extHi - w.extLo) * clamp(xPrev / w.travel, 0, 1);
    final dx = xNew - xPrev;
    if (!(dx * (1 / dt) < 0)) return xNew;
    final prevNone = w.hitPrev == null;
    final hit = w.hit ?? V3.zero, prev = w.hitPrev ?? V3.zero;
    final away = (hit.x - prev.x) * upv.x + (hit.y - prev.y) * upv.y + (hit.z - prev.z) * upv.z;
    if (dx <= -rate * dt || prevNone || rate < 0) {
      if (rate >= 0 && (away < 0 || prevNone || xNew == 0)) return xPrev + math.max(dx, -rate * dt);
      return xNew;
    }
    return away < 0 || xNew == 0 ? xPrev + dx : xNew;
  }

  V3 _inAirTorque() {
    final detail = spec.detail;
    final base = detail.inAirBase;
    final x = clamp(input.airX, -1, 1), y = clamp(input.airY, -1, 1);
    final handbrake = input.handbrake > 0;
    final upz = up.z;
    var torque = V3.zero;
    if (upz > 0.7) {
      torque = torque + _airAxis(right, 1 / invInertia.x, base * detail.inAirPitch, detail.inAirPitchCap, 0.5, y);
    }
    if (detail.inAirRollCap > 0.0001 && handbrake) {
      final fwd = forward;
      final w = fwd.dot(angVel);
      final cap = detail.inAirRollCap;
      final k = w > 0 && x < 0 ? w * 0.8 / cap + 0.8 : (w < 0 && x > 0 ? 0.8 - w * 0.8 / cap : 0.8);
      if (k != 0 && !(cap <= w.abs() && sgn(x) == sgn(w))) {
        torque = torque + fwd * (detail.inAirRoll * x * k * base / invInertia.y);
      }
    }
    if (upz > 0.3) {
      torque =
          torque + _airAxis(up, 1 / invInertia.z, detail.inAirYaw * base, detail.inAirYawCap, handbrake ? 0 : -0.6, x);
    }
    return torque;
  }

  /// No torque above the rate cap or with the stick within 0.1 of centre, more gain against the spin, none at the cap
  /// with the stick along it; torque = stick x rate x gain x the body inertia on that axis.
  V3 _airAxis(V3 axis, double inertia, double rate, double cap, double gain, double stick) {
    final w = axis.dot(angVel);
    if (w.abs() > cap) return V3.zero;
    if (stick < 0 && w > 0) {
      gain *= w / cap + 1;
    } else if (stick > 0 && w < 0) {
      gain *= 1 - w / cap;
    }
    if (stick.abs() <= 0.1) return V3.zero;
    if (cap <= w.abs() && sgn(stick) == sgn(w)) return V3.zero;
    return axis * (stick * rate * gain * inertia);
  }

  V3 _applyInvInertia(V3 torqueWorld) {
    final tb = rot.unrotate(torqueWorld);
    return rot.rotate(tb.mul(invInertia));
  }

  void settle([double seconds = 2]) {
    input
      ..throttle = 0
      ..brake = 1
      ..handbrake = 1
      ..steer = 0;
    final steps = (seconds * 120).round();
    for (var i = 0; i < steps; i++) {
      step(1 / 120);
    }
    time = 0;
    input
      ..brake = 0
      ..handbrake = 0;
    gearbox
      ..current = 1
      ..target = 1;
  }

  double steerAngleFor(double steer) => steer * spec.steerLockDeg * deg;

  bool _seq = false;
  V3 _fAcc = V3.zero, _tAcc = V3.zero, _fSum = V3.zero;

  void _push(V3 force, V3 torque, double dt) {
    _fSum = _fSum + force;
    if (_seq) {
      vel = vel + force * (dt / spec.mass);
      angVel = angVel + _applyInvInertia(torque) * dt;
    } else {
      _fAcc = _fAcc + force;
      _tAcc = _tAcc + torque;
    }
  }

  double dragCut = 0, dragGain = 0, dragScale = 0;

  V3 _dragForce(double dt) {
    final localVel = rot.unrotate(vel);
    final sp = localVel.len;
    if (sp <= 1e-6) return V3.zero;
    double axis(double vi, double c, double v1, double v2) {
      var a = c * vi / sp + v1 * vi + v2 * vi * sp;
      if (_on('speedCaps') && a.abs() > vi.abs() / dt) a = vi.abs() / dt * sgn(a);
      return a;
    }

    var v2 = 0.9 * spec.dragCoeff;
    if (dragScale > 0) v2 = math.max(v2, dragScale * v2);
    double scaled(double x) {
      final cut = x - dragCut * x;
      return dragGain * cut + cut;
    }

    final c = scaled(spec.linearC), v1 = scaled(spec.linearV);
    v2 = scaled(v2);
    final damp = V3(
      axis(localVel.x, c, v1, v2),
      axis(localVel.y, c, v1, v2),
      axis(localVel.z, c, v1, v2),
    );
    return -rot.rotate(damp) * spec.mass;
  }

  void _downforce(double dt, bool anyContact) {
    final read = _on('perCarDownforce');
    final detail = spec.detail;
    final k1 = read ? detail.downforceK1 : 0.665;
    final k2 = read ? detail.downforceK2 : 0.035;
    final dfMin = read ? detail.downforceMin : spec.downforceMinScale;
    final dfMax = spec.downforceMaxScale;
    final inAir = !anyContact;
    if (inAir && !read) return;
    final sp = inAir ? vel.len : speed.abs();
    final xq = math.min(1.0, sp / (k1 * spec.downforceMaxSpeed));
    final q = xq * xq;
    var val = q < k2 ? q / k2 * dfMin : dfMin + (dfMax - dfMin) * (q - k2) / (1 - k2);
    if (inAir) val *= detail.downforceAir;
    final down = math.max(0.0, val) * spec.mass;
    if (down <= 0) return;
    final dir = inAir ? const V3(0, 0, -1) : -up;
    final yF = wheels.where((w) => w.geom.front).first.geom.pos.y - com.y;
    final yR = wheels.where((w) => !w.geom.front).first.geom.pos.y - com.y;
    final arm = spec.downforceBias * yF + (1 - spec.downforceBias) * yR;
    _push(dir * down, rot.rotate(V3(0, arm, 0)).cross(dir * down), dt);
  }

  double _ackermann(Wheel w, double delta) {
    final mag = delta.abs();
    if (mag < 1e-6) return delta;
    final inner = (delta > 0) != w.geom.left;
    final outsideOnly = Tuning.v('ackermannOutsideOnly') > 0;
    if (outsideOnly && inner) return delta;
    final side = (inner ? -1 : 1) * (w.geom.front ? trackFront : trackRear) / wheelbase;
    final den = side + 1 / math.tan(mag);
    final a = den <= 1e-6 ? math.pi / 2 : math.atan(1 / den);
    return sgn(delta) * lerp(mag, a, spec.detail.ackermann);
  }

  bool steered(Wheel w) {
    if (spec.bike != null) return w.geom.front;
    final d = spec.detail;
    if (d.steersNone) return false;
    return w.geom.front ? !d.steersRear : d.steersRear || d.steersAll;
  }

  double _slideHelp(double s, double lock) {
    if (lock <= 0 || spec.detail.steersRear) return s;
    final local = rot.unrotate(vel);
    final u = local.y;
    if (u < 0) return s;
    final detail = spec.detail;
    final a = lock * s;
    final beta = math.atan2(local.x, u.abs());
    final fade = clamp((u.abs() - 0.5) / 1.5, 0, 1);
    final bf = beta * fade;
    final q = Tuning.v('slideHelpQ') > 0 ? s : 0.0;
    double out;
    if (a * bf <= 0) {
      final c0 = detail.slideCap < 0 ? 0.2618 : detail.slideCap;
      final c1 = detail.slideCapFull < 0 ? c0 : detail.slideCapFull;
      final cap = lerp(c0, c1, clamp((q.abs() - 0.05) / 0.95, 0, 1));
      out = a + clamp(bf, -cap, cap);
    } else {
      final yawRate = -angVel.dot(up);
      final span = math.max(1e-6, detail.slideHiDeg - detail.slideLoDeg);
      final wf = lerp(detail.slideFloor, 1, clamp((beta.abs() / deg - detail.slideLoDeg) / span, 0, 1));
      final gg = math.max(wf, detail.slideYawGate > sgn(a) * yawRate ? detail.slideFloor : 1.0);
      final a1 = a + sgn(bf) * math.max(0, bf.abs() - lock);
      out = (a != 0 && q != 0) ? a1 + gg * sgn(q) * math.min((q - a).abs(), (bf * detail.slideSlipGain).abs()) : a1;
    }
    return clamp(out, -lock, lock) / lock;
  }

  void holdCoast(int ms) {
    coastHeld = true;
    _coastHoldStartMs = (time * 1000).round();
    _coastHoldMs = ms;
  }

  /// A held handbrake fades to half unless it is a firm one. Untouched, it holds a car that stands on a slope.
  double _handbrake(bool grounded) {
    if (input.handbrake > 0) {
      return input.handbrake * (spec.detail.firmHandbrake ? 1 : 0.5 + 0.5 * math.exp(-handbrakeHeld / 0.4));
    }
    if (!grounded || input.throttle != 0 || vel.dot(vel) >= 2) return 0;
    final slope = math.atan2(forward.z.abs(), math.max(1e-6, math.sqrt(1 - math.min(1.0, forward.z * forward.z))));
    return clamp(slope / 0.19 - 0.01 / 0.19, 0, 1);
  }

  void beginFrame() => _stepIndex = 0;

  void _latchHold(double throttle) {
    _frameThrottle = throttle;
    for (final w in wheels) {
      w.holdPrev = w.holdNext;
      w.holdNext = false;
    }
  }

  final _heldInput = [0.0, 0.0, 0.0, 0.0];
  double _frameThrottle = 0;
  bool _wholeFrame = false;

  void stepFrame(double dt, int n) {
    final to = [input.throttle, input.brake, input.handbrake, input.steer];
    void feed(double t) {
      final v = [for (var i = 0; i < 4; i++) _heldInput[i] + (to[i] - _heldInput[i]) * t];
      input
        ..throttle = v[0]
        ..brake = v[1]
        ..handbrake = v[2]
        ..steer = v[3];
    }

    beginFrame();
    _latchHold(to[0]);
    _wholeFrame = true;
    for (var s = 1; s <= n; s++) {
      feed(s / n);
      step(dt);
    }
    _wholeFrame = false;
    feed(1);
    _heldInput.setAll(0, to);
  }

  void stepVelocity(double dt) {
    final detail = spec.detail;
    final frameHz = Tuning.v('steerFrameHz');
    final stepsPerFrame = frameHz > 0 ? math.max(1, (1 / (frameHz * dt)).round()) : 1;
    final frameStart = _stepIndex % stepsPerFrame == 0;
    _stepIndex++;
    if (frameStart && !_wholeFrame) _latchHold(input.throttle);
    if (frameStart && coastHeld && (time * 1000).round() - _coastHoldStartMs > _coastHoldMs) coastHeld = false;
    final seq = _on('sequentialStep');
    final readSusp = _on('curvedSprings');
    final clutchModel = _on('clutchModel');
    final lockedInertia = _on('lockedInertia');
    final spinRead = _on('spinFalsePosition');
    final upv = up;
    bodyContact = false;
    _seq = seq;
    _fAcc = V3.zero;
    _tAcc = V3.zero;
    _fSum = V3.zero;
    final m = spec.mass;
    final anyContactPrev = wheels.any((w) => w.contact);

    _push(V3(0, 0, -m * g), V3.zero, dt);
    final dragTimes = _on('dragTwice') ? 2 : 1;
    for (var i = 0; i < dragTimes; i++) {
      _push(_dragForce(dt), V3.zero, dt);
    }
    _downforce(dt, anyContactPrev);
    if (!anyContactPrev && spec.bike == null) _push(V3.zero, _inAirTorque(), dt);

    final v = speed;
    final groundNormal = spec.bike != null && Tuning.v('bikeContactNormal') > 0;
    final lock = spec.steerLockDeg * deg;
    var steerCmd = input.steer;
    if (_on('slideHelp') && spec.bike == null) steerCmd = _slideHelp(steerCmd, lock);
    final angle = steerCmd * lock;
    for (final w in wheels) {
      w.deflate(dt);
    }
    for (final w in wheels) {
      final turns = steered(w);
      var target = turns ? (w.geom.front ? angle : -angle) : 0.0;
      if (_on('ackermannSteering') && turns && spec.bike == null) {
        target = _ackermann(w, target);
        final mx = 10 * (frameHz > 0 ? 1 / frameHz : dt);
        target = clamp(target, w.steerAngle - mx, w.steerAngle + mx);
      }
      w.steerAngle = target;
    }

    final rollRate = angVel.dot(forward);
    for (final w in wheels) {
      final mountW = pos + rot.rotate(w.seat);
      var n = V3.uz, off = mountW.z, upz = upv.z;
      var depth = upz > 0.2 ? (w.radius - off) / upz : -1.0;
      for (final r in roads) {
        if (!r.near(mountW, w.radius)) continue;
        final f = r.under(mountW);
        if (f == null) continue;
        final d = f.distance(mountW), up = upv.dot(f.normal), deep = up > 0.2 ? (w.radius - d) / up : -1.0;
        if (deep <= math.max(depth, 0) || d < -w.radius) continue;
        (n, off, upz, depth) = (f.normal, d, up, deep);
      }
      if (w.gone) depth = -1;
      if (frameStart) {
        if (depth > 0) w.hit = mountW - upv * (off / upz);
        w.hitPrev = w.hit;
      }
      w.road = n;
      w.contactOffset = mountW - n * off - pos;
      final latZ = rot.rotate(V3(math.cos(w.steerAngle), -math.sin(w.steerAngle), 0)).dot(n);
      final d = math.max(0.0, depth);
      final open = contactSplit(w, d, latZ, upz);
      w.unitX = extensionLimit(w, open.residual, dt, upv);
      final split = contactSplit(w, d, latZ, upz, w.unitX);
      final tyrePart = math.max(0.0, split.residual - w.unitX + split.deflection);
      w.compressionRate = (split.compression - w.compression) * (1 / dt);
      w.compression = split.compression;
      w.contact = split.residual != 0 && split.residual + tyrePart >= w.unitX;
      if (!w.contact) {
        w.suspForce = 0;
        continue;
      }
      var bump = 0.0;
      if (d - split.deflection > w.travel) {
        final rising = pointVel(mountW - pos).dot(n) > 0;
        bump = (d - split.deflection - w.travel) * w.k * 20 * (rising ? _bumpReturn : 1);
      }
      final x = split.compression;
      final xdot = w.compressionRate;
      double fs;
      var ratio = xdot > 0 ? w.compDamp : w.reboundDamp;
      if (readSusp) {
        double shape;
        final c = w.curve;
        if (c != null) {
          final t = x >= w.sag ? (x - w.sag) / w.upReach : (x - w.sag) / w.sag;
          shape = math.max(0, c.at(t));
        } else {
          shape = math.max(0, 1 + (x - w.sag) * (w.progression - 1) / math.max(1e-3, w.travel - w.sag));
        }
        if (rollRate.abs() > 4) shape *= 0.05;
        fs = w.k * x * shape;
        if (x > w.sag) fs = math.max(fs, w.cornerLoad);
        var fast = 0.0;
        if (w.fastBumpSpeed > 0 && xdot > w.fastBumpSpeed) {
          fast = w.fastBump;
        } else if (xdot < -w.fastReboundSpeed) {
          fast = w.fastRebound;
        }
        ratio *= 1 + fast;
      } else {
        fs = w.k * x;
        if (x > w.sag) fs = math.max(fs, w.cornerLoad);
      }
      final c = clamp(ratio, 0, 10) * 2 * math.sqrt(w.k * w.cornerMass);
      var fd = c * xdot;
      if (fd < -fs) fd = -fs;
      w.suspForce = math.max(0, fs + fd + bump);
    }

    for (var i = 0; i < wheels.length; i++) {
      for (var j = 0; j < i; j++) {
        final a = wheels[i], b = wheels[j];
        if (a.geom.front != b.geom.front || a.geom.left == b.geom.left) continue;
        final kArb = (a.geom.front ? spec.suspF : spec.suspR).arb;
        if (kArb <= 0) continue;
        final mm = math.min(a.suspForce, b.suspForce);
        final t = clamp(kArb * (a.suspForce - b.suspForce), -mm, mm);
        a.suspForce = math.max(0, a.suspForce + t);
        b.suspForce = math.max(0, b.suspForce - t);
      }
    }

    final readLoad = _on('staticLoadRef');
    for (final w in wheels) {
      if (!w.contact) {
        w.fz = 0;
        continue;
      }
      final xw = w.geom.front ? 1.0 : -1.0;
      final nDotA = groundNormal ? 1.0 : math.max(0.0, upv.dot(w.road));
      final fzTarget = w.suspForce * nDotA * (1 + clamp((2 * spec.tractionBias - 1) * xw, -1, 1));
      final tau = w.tyre.spec.loadStability;
      if (readLoad) {
        w.fz = math.max(0, w.fz + (fzTarget - w.fz) * math.min(1, dt / math.max(tau, dt)));
      } else {
        w.fz = tau > 0 ? w.fz + (fzTarget - w.fz) * math.min(1, dt / tau) : fzTarget;
      }
      final V3 fSusp;
      final V3 at;
      if (readSusp && !groundNormal) {
        fSusp = w.road * (w.suspForce * math.max(0.0, upv.dot(w.road)));
        at = w.contactOffset;
      } else {
        fSusp = (groundNormal ? w.road : upv) * w.suspForce;
        at = pos + rot.rotate(w.seat) - pos;
      }
      _push(fSusp, at.cross(fSusp), dt);
    }

    updateBurnoutFlags();
    final driven = dataShares;
    final shaftShare = shaftShares(input.brake);
    final front = wheels.where((w) => w.geom.front).toList();
    final rear = wheels.where((w) => !w.geom.front).toList();

    double drivenSpinNow() {
      if (driven.isEmpty) return 0.0;
      if (detail.engineDecoupled) return driven.keys.fold(0.0, (a, w) => a + w.spin * shaftShare[w]!);
      return driven.keys.fold(0.0, (a, w) => a + w.spin) / driven.length;
    }

    final drivenSpin = drivenSpinNow();
    final drivenR = driven.isEmpty ? 0.33 : driven.keys.fold(0.0, (a, w) => a + w.radius) / driven.length;
    void updateGearbox(double spinNow, double vNow) {
      if (gearbox.shapeFirst) {
        var gripPeak = 0.0, slipSum = 0.0, noContact = 0;
        for (final w in driven.keys) {
          gripPeak = math.max(gripPeak, w.tyre.peakLongMu(health: w.health, burst: w.burst));
          slipSum += w.last.slipRatio;
          if (!w.contact) noContact++;
        }
        final n = math.max(1, driven.length);
        gearbox.updatePerCar(
          dt: dt,
          pedal: engineCut ? 0 : input.throttle,
          brake: input.brake,
          handbrake: input.handbrake,
          wheelSpeed: spinNow,
          groundSpeed: vNow / drivenR,
          idle: engine.idle,
          max: engine.max,
          engineSpeed: engine.speed,
          gripPeak: gripPeak,
          slipAvg: slipSum / n,
          noContactShare: noContact / n,
          settled: driveline.settled,
          timerRuns: !(clutchModel && _on('shiftSequence')) || driveline.e <= 0 || driveline.gateOpen,
        );
        return;
      }
      gearbox.update(
        dt: dt,
        throttle: engineCut ? 0 : input.throttle,
        brake: input.brake,
        handbrake: input.handbrake,
        wheelSpeed: spinNow,
        groundSpeed: vNow / drivenR,
        idle: engine.idle,
        max: engine.max,
        wheelGroundSpeedMs: vNow.abs(),
        timerRuns: !(clutchModel && _on('shiftSequence') && driveline.mode == 1) || driveline.e <= 0,
        settled: driveline.settled,
        engineSpeed: engine.speed,
      );
    }

    if (!seq) updateGearbox(drivenSpin, v);
    final ratio = gearbox.ratio;
    final throttle = engineCut ? 0.0 : input.throttle;
    if (input.handbrake > 0.1) {
      handbrakeHeld += dt;
    } else {
      handbrakeHeld = 0;
    }
    final hand = _handbrake(anyContactPrev);
    final weight = spec.mass * g;

    var clutchT = 0.0;
    var crankThrottle = 0.0;
    if (clutchModel) {
      clutchT = driveline.gather(
        dt: dt,
        throttle: throttle,
        nw: drivenSpin * ratio,
        ng: v / drivenR * ratio,
        anyContact: anyContactPrev,
        handbrake: input.handbrake,
      );
      if (!_on('shiftSequence') &&
          gearbox.shifting &&
          gearbox.target > gearbox.current &&
          Tuning.v('torqueCutDuringShift') > 0) {
        clutchT = 0;
      }
    } else {
      final shared = drivenSpin * ratio;
      engine.speed = engine.crankSpeed(shared);
      final cut = gearbox.shifting && gearbox.target > gearbox.current && Tuning.v('torqueCutDuringShift') > 0;
      crankThrottle = cut ? 0.0 : engine.effectiveThrottle(engine.speed, throttle.abs());
      engine.fuelCut = crankThrottle == 0 && throttle != 0;
    }

    double driveAt(Wheel w, double spin) {
      final share = driven[w] ?? 0;
      if (share <= 0) return 0;
      if (!clutchModel) {
        return engine.torque(engine.crankSpeed(spin * ratio), crankThrottle) * ratio * share;
      }
      if (detail.engineDecoupled) return clutchT * ratio * share;
      return driveline.torqueAt(spin * ratio, dt) * ratio * share;
    }

    final readLsd = _on('limitedSlip');
    final groups = <List<Wheel>>[];
    for (final axle in [front, rear]) {
      final d = identical(axle, front) ? detail.frontDiff : detail.rearDiff;
      if (readLsd && spinRead && d.forceLocked && axle.length == 2) {
        groups.add(List.of(axle));
      } else {
        for (final w in axle) {
          groups.add([w]);
        }
      }
    }

    final readCoast = _on('coastBrake');
    final readCut = _on('launchControl');
    final readSlip = _on('signedSideSlip');
    final readCamber = _on('camberGrip');
    final rollRes = _on('rollingResistance');
    final coastS = clamp((81 - v * v) / (81 - 9), 0, 1);
    final coastK = v.abs() < 1 ? 0.13 : 0.10;
    final pitchAngle = math.asin(clamp(forward.z, -1, 1)).abs();

    final contexts = <List<_WheelStep>>[];
    final diffGroups = <_DiffGroup>[];
    for (final grp in groups) {
      final groupLoaded = grp.any((w) => w.fz > 0);
      final ctx = <_WheelStep>[];
      for (final w in grp) {
        final offset = w.contactOffset;
        final pv = pointVel(offset);
        final wf0 = rot.rotate(V3(math.sin(-w.steerAngle) * -1, math.cos(w.steerAngle), 0));
        final wf = (wf0 - w.road * wf0.dot(w.road)).norm;
        final wl = w.road.cross(wf);
        final vLong = pv.dot(wf);
        final vLat = pv.dot(wl) * -1;
        final xw = w.geom.front ? 1.0 : -1.0;
        final fz = w.fz;
        final share = driven[w] ?? 0;
        final brakeShare = w.geom.front ? spec.brakeBias : 1 - spec.brakeBias;
        var tb = math.max(0.0, 2 * spec.brakeForce * input.brake * brakeShare * weight * w.radius);
        if (Tuning.v('absEnabled') > 0) {
          tb = w.abs.update(
            dt: dt,
            torque: tb,
            slip: w.last.slipRatio,
            peak: w.tyre.spec.road.peakRatio,
            speed: v.abs(),
            pedal: input.brake,
            strength: 2 * (w.geom.front ? spec.absBias : 1 - spec.absBias) * spec.absStrength,
          );
        }
        if (readCoast && !coastHeld) {
          if (throttle == 0 && input.handbrake <= 0 && !groupLoaded) {
            tb = math.max(tb, 2 * weight * brakeShare * detail.coastFlat * w.radius);
          } else if (throttle == 0 && input.handbrake <= 0) {
            final vv = vel.len;
            final lo = detail.coastFull, hi = detail.coastZero;
            final f = hi > lo ? clamp(1 - (vv * vv - lo * lo) / (hi * hi - lo * lo), 0, 1) : (vv <= lo ? 1.0 : 0.0);
            final sf = detail.coastSteer < 1 ? clamp(1 - input.steer.abs() / detail.coastSteer, 0, 1) : 1.0;
            final k = vv < detail.coastSplit ? detail.coastKLo : detail.coastKHi;
            tb = math.max(tb, 2 * weight * brakeShare * math.max(0.01, f) * sf * k * w.radius);
          }
        } else if (!readCoast && throttle == 0 && fz > 0) {
          tb = math.max(tb, 2 * weight * brakeShare * math.max(0.01, coastS) * coastK * w.radius);
        }
        if (!w.geom.front) tb += hand * spec.handbrakeForce * weight * w.radius;

        var gripCut = 1.0;
        if (readCut) {
          final lw = spec.lowSpeedTractionLoss * (1 - 0.5 * ((2 * detail.launchAxle - 1) - xw).abs());
          if (share > 0 && throttle >= 0.8) {
            final a = lw > 0.25 ? 0.25 / lw : 1.0;
            final b = lw > 0.08 ? 0.08 / lw : 1.0;
            final kk = detail.launchGain;
            final vh = math.sqrt(vLong * vLong + vLat * vLat);
            final c = math.min(1 - a, b * kk * vh);
            final p = 1 + math.max(0, detail.launchPitch) * pitchAngle / math.pi;
            final sf = 1 + math.max(0, detail.launchSurf) * (1 - math.min(w.tyre.surfacePeak, w.tyre.surfaceSlide));
            final r = math.min(1.0, p * (a + c) * sf);
            gripCut = 1 + (r - 1) * clamp(5 * throttle - 4, 0, 1);
          }
        }
        var camber = 1.0;
        if (readCamber && w.tyre.surfacePeak >= 0.95) {
          final axleDir = rot.rotate(V3(math.cos(w.steerAngle), -math.sin(w.steerAngle), 0));
          final x = math.asin(clamp(axleDir.dot(w.road).abs(), 0, 1));
          camber = math.max(0.001, 1 - 3.2 * math.min(5.0, 1 - math.cos(x)));
        }
        var tConst = 0.0;
        if (rollRes && fz > 0) {
          final pBar = math.max(1.0, 0.0689476 * 30);
          final vs = 0.036 * w.radius * w.spin;
          final f = w.tyre.rolling + 0.005 + (w.burst ? 2.4 : 0) + (0.01 + 0.0095 * vs * vs) / pBar;
          final cap = w.inertia * w.spin.abs() / dt;
          tConst -= sgn(w.spin) * math.min(f * fz * w.radius, cap);
        }
        final fzRef = readLoad ? w.cornerLoad : w.cornerLoad * (1 + clamp((2 * spec.tractionBias - 1) * xw, -1, 1));
        final grip = gripCut * camber;
        final latGrip = w.burnoutSpin || !w.burnoutHold ? grip : 2 * grip;
        final longGrip = w.burnoutSpin ? grip * f32(0.3) : latGrip;
        ctx.add(_WheelStep(w, wf, wl, vLong, vLat, fz, fzRef, latGrip, longGrip, tb, tConst, share));
      }
      contexts.add(ctx);
    }

    double tyreLongAt(_WheelStep c, double spin) => c.w.tyre
        .force(
          fz: c.fz,
          fzRef: c.fzRef,
          vLong: c.vLong,
          vLat: c.vLat,
          surfaceSpeed: spin * c.w.radius,
          latFactor: c.latGrip,
          longFactor: c.longGrip,
          health: c.w.health,
          burst: c.w.burst,
          readSlip: readSlip,
        )
        .fLong;

    double groupInertia(List<_WheelStep> ctx) {
      var inertia = 0.0;
      for (final c in ctx) {
        inertia += c.w.inertia;
        if (!clutchModel && c.share > 0) inertia += spec.engineInertia * ratio * ratio * c.share;
        if (clutchModel && lockedInertia && c.share > 0) {
          final ie = driveline.slipping ? 0.0 : spec.engineInertia;
          inertia += c.share * (ratio * ratio * (detail.clutchSideInertia + ie) + detail.diffInertia);
        }
      }
      return inertia;
    }

    double brakeSum(List<_WheelStep> ctx) => ctx.fold(0.0, (s, c) => s + c.tb);
    double meanSpin(List<_WheelStep> ctx) => ctx.fold(0.0, (s, c) => s + c.w.spin) / ctx.length;

    (double, double) withoutTyres(List<_WheelStep> ctx) {
      final inertia = groupInertia(ctx);
      final turning =
          ctx.fold(0.0, (s, c) => s + c.tConst + (clutchModel ? clutchT * ratio * c.share : driveAt(c.w, c.w.spin)));
      final free = meanSpin(ctx) + turning * dt / inertia;
      final applied = math.min(brakeSum(ctx), free.abs() * inertia / dt);
      return (free - sgn(free) * applied * dt / inertia, applied);
    }

    final extraT = <Wheel, double>{for (final w in wheels) w: 0.0};
    if (readLsd && driven.isNotEmpty) {
      // Every diff compares the spins the wheels are about to have, brakes included.
      final ahead = {
        for (final ctx in contexts)
          for (final c in ctx) c.w: _on('diffLooksAhead') ? withoutTyres(ctx).$1 : c.w.spin
      };
      final tEng = clutchModel ? clutchT : engine.torque(engine.speed, crankThrottle);
      final r = ratio.abs();
      final tPeak = spec.peakTorque;
      double capacity(RampDiff d, double tin) {
        if (d.forceLocked) return double.infinity;
        if (r < 1e-6) return d.preload * tPeak;
        if (tin >= 0) {
          final x = clamp(tin / (r * tPeak), 0, 1);
          return r * tPeak * (d.preload + math.min(d.maxRamp, x * d.ramp * d.accelRamp));
        }
        final x = clamp(-tin / (r * math.max(1e-3, spec.engineBraking)), 0, 1);
        return r * tPeak * (d.preload + math.min(d.maxRamp, x * d.ramp * d.decelRamp));
      }

      // Each side weighs its wheels plus its share of the clutch side, engine and diff.
      final shaft = _on('diffSideInertia') && clutchModel && _on('lockedInertia')
          ? ratio * ratio * (detail.clutchSideInertia + (driveline.slipping ? 0.0 : spec.engineInertia)) +
              detail.diffInertia
          : 0.0;
      double sideInertia(List<Wheel> side) => side.fold(0.0, (s, w) => s + w.inertia + (driven[w] ?? 0) * shaft);

      void lockPair(List<Wheel> a, List<Wheel> b, double cap) {
        if (cap <= 0) return;
        final ia = sideInertia(a), ib = sideInertia(b);
        final wa = a.fold(0.0, (s, w) => s + ahead[w]!) / a.length,
            wb = b.fold(0.0, (s, w) => s + ahead[w]!) / b.length;
        final t = clamp((wb - wa) / ((1 / ia + 1 / ib) * dt), -cap, cap);
        for (final w in a) {
          extraT[w] = extraT[w]! + t / a.length;
        }
        for (final w in b) {
          extraT[w] = extraT[w]! - t / b.length;
        }
      }

      // A side's load torque beyond the unused lock capacity is matched by extra torque on the other side.
      void axleDiff(Wheel a, Wheel b, double cap) {
        final ia = sideInertia([a]), ib = sideInertia([b]);
        final t = clamp((ahead[b]! - ahead[a]!) / ((1 / ia + 1 / ib) * dt), -cap, cap);
        final rem = math.max(0.0, cap - t.abs());
        double excess(double x) => sgn(x) * math.max(0.0, x.abs() - rem);
        final ea = excess(a.diffLoad), eb = excess(b.diffLoad);
        final ka = math.min(1.0, ia / ib), kb = math.min(1.0, ib / ia);
        var ca = 0.0, cb = 0.0;
        if (a.diffLoad.abs() < (b.diffLoad * ka).abs()) {
          ca = -sgn(eb) * math.max(0.0, (eb * ka).abs() - ea.abs());
        } else if (b.diffLoad.abs() < (a.diffLoad * kb).abs()) {
          cb = -sgn(ea) * math.max(0.0, (ea * kb).abs() - eb.abs());
        }
        double side(double lsd, double c) {
          final from = (lsd - c) * lsd >= 0 ? lsd : lsd - c;
          return c + sgn(from) * math.min(lsd.abs(), (lsd - c).abs());
        }

        extraT[a] = extraT[a]! + side(t, ca);
        extraT[b] = extraT[b]! + side(-t, cb);
      }

      final fShare = spec.driveBiasFront;
      if (front.length == 2 && driven.containsKey(front[0]) && !detail.frontDiff.forceLocked) {
        axleDiff(front[0], front[1], capacity(detail.frontDiff, tEng * r * fShare));
      }
      if (rear.length == 2 && driven.containsKey(rear[0]) && !detail.rearDiff.forceLocked) {
        axleDiff(rear[0], rear[1], capacity(detail.rearDiff, tEng * r * (1 - fShare)));
      }
      if (fShare > 0 && fShare < 1 && front.isNotEmpty && rear.isNotEmpty) {
        lockPair(front, rear, capacity(detail.centreDiff, tEng * r));
      }
    }
    for (final c in contexts.expand((ctx) => ctx)) {
      c.tConst += extraT[c.w]!;
    }

    double solveCtx(List<_WheelStep> ctx) {
      final inertia = groupInertia(ctx);
      var brakeB = 0.0;
      var tConst = 0.0;
      for (final c in ctx) {
        brakeB += c.tb;
        tConst += c.tConst;
      }
      final w0 = ctx.fold(0.0, (s, c) => s + c.w.spin) / ctx.length;
      final constDrive = clutchModel && detail.engineDecoupled;
      final driveConst = constDrive ? ctx.fold(0.0, (s, c) => s + driveAt(c.w, 0)) : 0.0;

      double residual(double spin) {
        var r = inertia * (spin - w0) / dt;
        for (final c in ctx) {
          r += tyreLongAt(c, spin) * c.w.radius;
          if (!constDrive) r -= driveAt(c.w, spin);
        }
        r -= driveConst + tConst;
        if (brakeB > 0) r += brakeB * clamp(spin / 1e-3, -1, 1);
        return r;
      }

      if (spinRead) {
        final loaded = ctx.where((c) => c.fz > 0).toList();
        final wa = loaded.isEmpty ? w0 : loaded.fold(0.0, (s, c) => s + c.vLong / c.w.radius) / loaded.length;
        var wb =
            w0 + (tConst + (constDrive ? driveConst : ctx.fold(0.0, (s, c) => s + driveAt(c.w, w0)))) * dt / inertia;
        if (brakeB > 0) {
          final stop = brakeB * dt / inertia;
          wb = wb.abs() <= stop ? 0 : wb - sgn(wb) * stop;
        }
        if (loaded.isEmpty) return wb;
        return _falsePosition(residual, wa, wb);
      }
      var lo = math.min(w0, ctx.first.vLong / ctx.first.w.radius) - 50;
      var hi = math.max(w0, ctx.first.vLong / ctx.first.w.radius) + 50;
      var rLo = residual(lo), rHi = residual(hi);
      var tries = 0;
      while (rLo > 0 && tries++ < 8) {
        lo -= 200;
        rLo = residual(lo);
      }
      tries = 0;
      while (rHi < 0 && tries++ < 8) {
        hi += 200;
        rHi = residual(hi);
      }
      if (!(rLo <= 0 && rHi >= 0)) return w0;
      for (var it = 0; it < 40; it++) {
        final mid = 0.5 * (lo + hi);
        if (residual(mid) > 0) {
          hi = mid;
        } else {
          lo = mid;
        }
      }
      return 0.5 * (lo + hi);
    }

    final spins = List<double>.filled(contexts.length, 0);
    final forceSpins = List<double>.filled(contexts.length, 0);
    for (var i = 0; i < contexts.length; i++) {
      final ctx = contexts[i];
      final solved = solveCtx(ctx);
      final held = ctx.any((c) => c.w.holdPrev);
      forceSpins[i] = held ? 0 : solved;
      spins[i] = held ? 0 : _capSpin(ctx, solved, clutchModel ? driveline.spinCap / ratio : double.infinity);
      _holdAtRest(ctx, clutchT);
      if (clutchModel && ctx.any((c) => c.share > 0)) {
        final w0 = ctx.fold(0.0, (s, c) => s + c.w.spin) / ctx.length;
        final drive = ctx.fold(0.0, (s, c) => s + driveAt(c.w, c.w.spin));
        diffGroups.add(_DiffGroup(ctx.first.w.geom.front, ctx.first.w.geom.left, ctx.length,
            ctx.fold(0.0, (s, c) => s + c.w.inertia), w0 + drive / groupInertia(ctx) * dt, spins[i]));
      }
    }

    final stopCap = Tuning.v('sideStopCap') > 0;
    final fzSum = stopCap ? wheels.fold(0.0, (a, w) => a + math.max(0.0, w.fz)) : 0.0;
    for (var i = 0; i < contexts.length; i++) {
      final spin = forceSpins[i];
      var longCap = double.nan;
      final held = contexts[i].any((c) => c.w.holdPrev);
      if (stopCap && spinRead) {
        final ctx = contexts[i];
        final tTyre = -ctx.fold(0.0, (s, c) => s + tyreLongAt(c, spin) * c.w.radius);
        final (free, applied) = withoutTyres(ctx);
        longCap = groupInertia(ctx) * (free - spin) / dt - sgn(tTyre) * (brakeSum(ctx) - applied);
      }
      for (final c in contexts[i]) {
        final w = c.w;
        w.spin = spins[i];
        final res = w.tyre.force(
          fz: c.fz,
          fzRef: c.fzRef,
          vLong: c.vLong,
          vLat: c.vLat,
          surfaceSpeed: spin * w.radius,
          latFactor: c.latGrip,
          longFactor: c.longGrip,
          health: w.health,
          burst: w.burst,
          readSlip: readSlip,
        );
        var fLat = res.fLat;
        var fLong = res.fLong;
        if (stopCap) {
          final rn = w.contactOffset.cross(c.wl);
          final kLat = 1 / spec.mass + _applyInvInertia(rn).dot(rn);
          final share = fzSum > 0 ? math.max(0.0, c.fz) / fzSum : 0.0;
          final capLat = -share * c.vLat / (kLat * dt);
          fLat = clamp(fLat, math.min(0.0, capLat), math.max(0.0, capLat));
          if (!longCap.isNaN) {
            var l = longCap / w.radius;
            if (held) {
              final rf = w.contactOffset.cross(c.wf);
              final kLong = 1 / spec.mass + _applyInvInertia(rf).dot(rf);
              final stop = -share * c.vLong / (kLong * dt);
              l = clamp(0.0, math.min(l, stop), math.max(l, stop));
            }
            fLong = clamp(fLong, math.min(0.0, l), math.max(0.0, l));
          }
        } else if (Tuning.v('lateralForceStabilize') > 0) {
          final capLat = w.cornerMass * 2 * c.vLat.abs() / dt;
          fLat = clamp(fLat, -capLat, capLat);
          final capLong = w.cornerMass * 2 * (c.vLong - spin * w.radius).abs() / dt;
          fLong = clamp(fLong, -capLong, capLong);
        }
        w.last = TyreResult(fLong, fLat, res.mu, res.slipRatio, res.slipLat, res.x, res.xp);
        w.diffLoad = c.tConst - extraT[w]! - sgn(spin) * c.tb - fLong * w.radius;
        final fTyre = c.wf * fLong - c.wl * fLat;
        _push(fTyre, _tyreTorque(w, w.contactOffset, fTyre), dt);
      }
    }

    if (driven.isNotEmpty && !readLsd) {
      for (final axle in [front, rear]) {
        final d = identical(axle, front) ? spec.frontDiff : spec.rearDiff;
        if (d.locked && axle.length == 2 && axle.every((w) => driven.containsKey(w))) {
          final avg = (axle[0].spin + axle[1].spin) / 2;
          axle[0].spin = avg;
          axle[1].spin = avg;
        }
      }
    }

    if (seq) updateGearbox(drivenSpinNow(), speed);
    if (clutchModel) {
      final ratioPost = gearbox.ratio;
      postRatio = ratioPost;
      final lock = _diffLock(
          diffGroups, spec, detail, ratio, ratioPost, dt, lockedInertia, driveline.slipping, driveline.gateOn);
      driveline.post(dt, drivenSpinNow() * ratioPost,
          sideInertia: lock.sideInertia, shaftPred: lock.shaftPred, dOverRatio: lock.dOverRatio);
    }

    var force = V3.zero, torque = V3.zero;
    final b = spec.box * 0.5;
    for (final sx in [-1.0, 1.0]) {
      for (final sy in [-1.0, 1.0]) {
        for (final sz in [-1.0, 1.0]) {
          final local = V3(sx * b.x, sy * b.y, sz * b.z + boxCentreZ + (sz < 0 ? 0.15 : 0)) - com;
          final off = rot.rotate(local);
          final p = pos + off;
          if (!springGround || p.z >= 0) continue;
          final pv = pointVel(off);
          final kb = spec.mass * g * 40;
          final cb = 2 * math.sqrt(kb * spec.mass / 4);
          final n = math.max(0.0, -p.z * kb - pv.z * cb);
          final tang = V3(pv.x, pv.y, 0);
          final fr = tang.len > 1e-4 ? tang.norm * (-0.6 * n) : V3.zero;
          final f = V3(0, 0, n) + fr;
          force = force + f;
          torque = torque + off.cross(f);
          bodyContact = true;
        }
      }
    }

    final bike = spec.bike;
    if (wheels.length == 2 && bike != null && Tuning.v('bikeLeanControl') > 0) {
      torque = torque + _bikeLeanTorque(bike, dt) + _bikeBalanceTorque(bike);
    }
    _push(force, torque, dt);

    if (!seq) {
      vel = vel + _fAcc * (dt / m);
      angVel = angVel + _applyInvInertia(_tAcc) * dt;
    }
    if (_on('speedCaps')) {
      if (vel.len > 150) vel = vel.norm * 150;
      if (angVel.len > 2 * math.pi) angVel = angVel.norm * (2 * math.pi);
    }
    lastAccel = _fSum * (1 / m) + V3(0, 0, g);
    if (walls.isNotEmpty) _solveWalls(dt);
  }

  /// A spin change in the direction of the slip gap cannot exceed it.
  double _capSpin(List<_WheelStep> ctx, double solved, double cap) {
    final w0 = ctx.fold(0.0, (s, c) => s + c.w.spin) / ctx.length;
    final dw = solved - w0;
    return dw * cap > 0 && dw.abs() > cap.abs() ? w0 + cap : solved;
  }

  /// After each group solve: hold the group for the next frame while the car is nearly at rest.
  void _holdAtRest(List<_WheelStep> ctx, double drive) {
    var speed = 0.0, surface = 0.0;
    for (final c in ctx) {
      speed = math.max(speed, math.min(pointVel(c.w.contactOffset).len, vel.len));
      surface = math.max(surface, (c.w.spin * c.w.radius).abs());
    }
    if (speed > 1 || !ctx.any((c) => c.fz > 0)) return;
    final k = ctx.any((c) => c.w.holdPrev) ? 5.0 : 1.0;
    if (speed >= 0.3 * k || math.max(speed, surface) >= 0.1 * k) return;
    final driven = ctx.any((c) => c.share > 0);
    if (_frameThrottle != 0 && (!driven || (input.handbrake == 0 && drive != 0))) return;
    for (final c in ctx) {
      c.w.holdNext = true;
    }
  }

  static double _falsePosition(double Function(double) f, double a, double b) {
    const tol = 100.0;
    var ra = f(a), rb = f(b);
    var evals = 2;
    if (sgn(ra) == sgn(rb)) return ra.abs() < rb.abs() ? a : b;
    while (evals < 24) {
      final c = b - rb * (b - a) / (rb - ra);
      final rc = f(c);
      evals++;
      if (rc.abs() <= tol) return c;
      if (sgn(rc) == sgn(ra)) {
        if ((ra - rc).abs() < 1) return c;
        a = c;
        ra = rc;
      } else {
        if ((rb - rc).abs() < 1) return c;
        b = c;
        rb = rc;
      }
    }
    return ra.abs() < rb.abs() ? a : b;
  }

  void integrate(double dt) {
    pos = pos + vel * dt;
    rot = rot.integrate(angVel, dt);
    turnBudget = math.min(turnBudget + turnBudgetRefill * dt, maxTurnBudget);
    time += dt;
  }

  void step(double dt) {
    stepVelocity(dt);
    integrate(dt);
  }

  CrashBody crashBody({double invMassScale = 1}) =>
      CrashBody(vel, angVel, invMassScale / spec.mass, (t) => _applyInvInertia(t) * invMassScale,
          turnBudget: turnBudget);

  void takeCrashBody(CrashBody b) {
    vel = b.vel;
    angVel = b.angVel;
    pos = pos + b.move;
    rot = rot.integrate(b.turn, 1);
    turnBudget = math.max(0, turnBudget - b.turn.len);
  }

  List<V3> boxCorners() {
    final b = spec.box * 0.5;
    return [
      for (final sx in [-1.0, -0.6, 0.0, 0.6, 1.0])
        for (final sy in [-1.0, 1.0])
          for (final sz in [-1.0, 1.0])
            pos + rot.rotate(V3(sx * b.x * 0.97, sy * b.y, sz * b.z + boxCentreZ + (sz < 0 ? 0.15 : 0)) - com)
    ];
  }

  (V3, double)? boxPenetration(V3 world) {
    final b = spec.box * 0.5;
    final l = rot.unrotate(world - pos) + com - V3(0, 0, boxCentreZ);
    final dx = b.x - l.x.abs(), dy = b.y - l.y.abs(), dz = b.z - l.z.abs();
    if (dx <= 0 || dy <= 0 || dz <= 0) return null;
    if (dx <= dy && dx <= dz) return (rot.rotate(V3(l.x.sign, 0, 0)), dx);
    if (dy <= dz) return (rot.rotate(V3(0, l.y.sign, 0)), dy);
    return (rot.rotate(V3(0, 0, l.z.sign)), dz);
  }
}

class Abs {
  int state = 0;
  double limit = double.maxFinite;
  double timer = 0;

  void reset() {
    state = 0;
    limit = double.maxFinite;
    timer = 0;
  }

  double update({
    required double dt,
    required double torque,
    required double slip,
    required double peak,
    required double speed,
    required double pedal,
    required double strength,
  }) {
    timer += dt;
    final p = clamp(1.25 * pedal - 0.25, 0, 1);
    final gate = speed <= 5 ? 0.0 : (1 - p) + p * clamp((speed - 5) / math.max(1e-6, 7 * p), 0, 1);
    final fade = 1 - 0.5 * p * math.min(1.0, math.pow(timer, 2 - p) / (4 - p));
    final a = strength * fade * gate;
    if (a <= 0 || torque <= 0) {
      reset();
      return torque;
    }
    final cut = a >= 1 ? 0.1 / a : 0.1 + 0.9 * (1 - a);
    final regrow = a >= 1 ? 1.2 * a : 1.2 - 0.2 * (1 - a);
    final lock = -1.1 * peak,
        deep = -1.6 * peak,
        recovered = (Tuning.v('absPositiveRelease') > 0 ? 0.25 : -0.25) * peak,
        hold = -0.7 * peak;
    var t = torque;
    switch (state) {
      case 0:
        if (slip <= lock) {
          limit = math.min(limit, t);
          state = 1;
        }
        break;
      case 1:
        if (slip < deep) {
          state = 2;
        } else if (slip > lock) {
          state = 0;
        }
        break;
      case 2:
        if (slip >= deep) {
          if (slip > recovered) {
            state = 4;
          } else if (slip > lock) {
            limit = t;
            state = 3;
          }
        } else {
          limit = math.min(cut * limit, cut * t);
        }
        break;
      case 3:
        if (slip < lock) {
          limit = cut * limit;
        } else if (slip > recovered) {
          limit = regrow * t;
          state = 4;
        } else {
          limit = t;
        }
        break;
      case 4:
        if (slip <= hold) {
          limit = t;
          state = 3;
        } else {
          limit = regrow * t;
        }
        break;
    }
    limit = math.max(0, limit);
    if (state >= 1 && state <= 3) return math.min(t, limit);
    if (state == 4) return math.max(t, math.min(10 * t, limit));
    return t;
  }
}

class _WheelStep {
  final Wheel w;
  final V3 wf, wl;
  final double vLong, vLat, fz, fzRef, latGrip, longGrip, tb, share;
  double tConst;
  _WheelStep(this.w, this.wf, this.wl, this.vLong, this.vLat, this.fz, this.fzRef, this.latGrip, this.longGrip, this.tb,
      this.tConst, this.share);
}

class _DiffGroup {
  final bool front, left;
  final int wheels;
  final double wheelInertia, pred, post;
  const _DiffGroup(this.front, this.left, this.wheels, this.wheelInertia, this.pred, this.post);
}

class _DiffLock {
  final double shaftPred, dOverRatio, sideInertia;
  const _DiffLock(this.shaftPred, this.dOverRatio, this.sideInertia);
}

_DiffLock _diffLock(List<_DiffGroup> groups, CarSpec spec, DriveDetail detail, double ratio, double ratioPost,
    double dt, bool lockedInertia, bool slipping, bool gateOn) {
  const none = _DiffLock(double.nan, 0, 0);
  if (groups.isEmpty || ratio.abs() < 1e-6 || !lockedInertia) return none;
  final pred = [0.0, 0.0], post = [0.0, 0.0], wheelSide = [0.0, 0.0];
  for (var d = 0; d < 2; d++) {
    final g = groups.where((x) => x.front == (d == 0)).toList();
    if (g.isEmpty) continue;
    pred[d] = g.fold(0.0, (s, x) => s + x.pred) / g.length;
    post[d] = g.fold(0.0, (s, x) => s + x.post) / g.length;
    if (g.length == 1 && g.first.wheels > 1) {
      wheelSide[d] = g.first.wheelInertia;
    } else {
      final i0 = g.where((x) => !x.left).fold(0.0, (s, x) => s + x.wheelInertia);
      final i1 = g.where((x) => x.left).fold(0.0, (s, x) => s + x.wheelInertia);
      wheelSide[d] = i0 > 0 && i1 > 0 ? 2 / (0.5 / i0 + 0.5 / i1) : 0.0;
    }
  }
  final bias = spec.driveBiasFront;
  final double b, p, c;
  if (bias <= 0) {
    b = pred[1];
    p = post[1];
    c = wheelSide[1];
  } else if (bias >= 1) {
    b = pred[0];
    p = post[0];
    c = wheelSide[0];
  } else {
    b = bias * pred[0] + (1 - bias) * pred[1];
    p = bias * post[0] + (1 - bias) * post[1];
    c = wheelSide[0] > 0 && wheelSide[1] > 0 ? 2 / ((1 - bias) / wheelSide[1] + bias / wheelSide[0]) : 0.0;
  }
  final j = ratio * ratio * (detail.clutchSideInertia + (slipping ? 0.0 : spec.engineInertia)) + detail.diffInertia;
  final d = (p - b) * (j + c) / dt;
  // A gear change inside the post step rescales b_k by new / old ratio and then multiplies it by the new ratio, so the
  // engine target is b new^2 / old on that step.
  final bPost = ratioPost == ratio ? b : b * ratioPost / ratio;
  return _DiffLock(
      bPost * ratioPost, d / ratioPost, (detail.diffInertia + (gateOn ? c : 0.0)) / (ratioPost * ratioPost));
}

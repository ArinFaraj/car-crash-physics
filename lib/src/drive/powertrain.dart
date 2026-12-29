import 'dart:math' as math;

import 'tuning.dart';
import 'data.dart';
import 'vec.dart';

class Engine {
  final CarSpec car;
  final double idle, max;
  double speed;
  bool fuelCut = false;
  bool zeroAboveMax = false;

  Engine(this.car)
      : idle = car.curve.idleRpm / radsToRpm,
        max = car.curve.maxRpm / radsToRpm,
        speed = car.curve.idleRpm / radsToRpm;

  double get rpm => speed * radsToRpm;

  double effectiveThrottle(double w, double throttle) {
    if (w >= (1 - car.revLimiterRange) * max) return 0;
    return throttle;
  }

  double torque(double w, double throttle) {
    final u = effectiveThrottle(w, throttle);
    final drive = zeroAboveMax && w > max ? 0.0 : car.curve.at(w * radsToRpm) * car.peakTorque * u;
    final braking = -w * car.engineBraking * (1 - u) * (1 - u) / max;
    return drive + braking;
  }

  double crankSpeed(double gearboxInputSpeed) {
    if (Tuning.v('clutchSlipBelowIdle') > 0) {
      return math.max(idle + Tuning.v('launchRpmFraction') * (max - idle), gearboxInputSpeed);
    }
    return gearboxInputSpeed;
  }
}

class Gearbox {
  static const reverseGear = 0, firstGear = 1;

  final CarSpec car;
  int current = 1;
  int target = 1;
  double shiftTimer = 0;
  double economy = 0;
  double economyRampTimer = 0;
  double lockAfterDown = 0;
  double lockAfterUp = 0;
  double topHold = 0;
  double prevThrottle = 0;
  int shifts = 0;
  bool readRatio = false;
  bool shapeFirst = false;
  double clutchTimer = 0;
  double engineSpeedSeen = 0;

  Gearbox(this.car);

  int get gears => car.ratios.length;
  bool get hasReverse => car.reverseRatio != null;
  bool get reverse => current == reverseGear;
  double ratioOf(int gear) => (gear == reverseGear ? car.reverseRatio! : car.ratios[gear - 1]) * car.finalDrive;

  double get ratio {
    if (target == current || readRatio || ratioOf(current) * ratioOf(target) <= 0) return ratioOf(current);
    return math.min(ratioOf(current).abs(), ratioOf(target).abs());
  }

  bool get shifting => target != current;

  bool _turn(double pedal) {
    final r = ratioOf(current);
    if (pedal == 0 || (pedal < 0 ? -1 : 1) == (r == 0 ? 0 : (r < 0 ? -1 : 1))) return false;
    if (pedal > 0) {
      _start(firstGear);
    } else if (hasReverse) {
      _start(reverseGear);
    }
    return true;
  }

  void update({
    required double dt,
    required double throttle,
    required double brake,
    required double handbrake,
    required double wheelSpeed,
    required double groundSpeed,
    required double idle,
    required double max,
    required double wheelGroundSpeedMs,
    bool timerRuns = true,
    bool settled = true,
    double engineSpeed = 0,
  }) {
    final range = max - idle;

    var t = 0.0;
    final detail = car.detail;
    final readPoints = Tuning.v('perCarShiftPoints') > 0;
    const lo0 = 0.8, hi0 = 0.95;
    var lo = lo0, hi = hi0;
    final slow = wheelGroundSpeedMs < (readPoints ? detail.shiftLowSpeed : 1.2);
    if (slow) {
      final raise = readPoints ? detail.shiftLowRaise : 0.75;
      lo = math.min(0.99, lo + (1 - lo0) * raise);
      hi = math.min(1.0, hi + (1 - lo0) * raise);
    }
    if (brake >= 1e-6 || handbrake >= 0.1 || throttle < 0) {
      t = 0;
    } else if (throttle < 0.01) {
      t = math.max(economy, throttle / 0.01);
    } else if (throttle <= lo) {
      t = 1;
    } else if (throttle <= hi) {
      t = (hi - throttle) / (hi - lo);
    } else {
      t = 0;
    }
    if (slow) t = math.min(economy, t);
    economy = t;
    if (t == 0) {
      economyRampTimer = 0;
    } else {
      economyRampTimer = math.min(1.75, economyRampTimer + dt);
    }
    final tUsed = t * economyRampTimer / 1.75;

    final upFrac = readPoints ? lerp(detail.shiftUpAgg, detail.shiftUpEco, tUsed) : lerp(0.85, 0.5, tUsed);
    final downFrac = (readPoints ? lerp(detail.shiftDownAgg, detail.shiftDownEco, tUsed) : lerp(0.4, 0.25, tUsed)) *
        _gearMult(current);
    final upRpm = idle + upFrac * range;
    final downRpm = idle + downFrac * range;

    final r = ratioOf(current);
    final nWheel = r * wheelSpeed;
    final nGround = r * groundSpeed;
    final v = brake > 0.1 ? 1.0 : 0.0;
    final upTest = lerp(math.min(nWheel, nGround), math.max(nWheel, nGround), v);
    final downTest = lerp(math.max(nWheel, nGround), math.min(nWheel, nGround), v);

    topHold = math.max(0, topHold - dt);
    if (shapeFirst) {
      if (!shifting && settled) {
        lockAfterDown = math.max(0, lockAfterDown - dt);
        lockAfterUp = math.max(0, lockAfterUp - dt);
        if (engineSpeed <= idle + clamp(car.detail.launchRpm, 0, 1) * range) lockAfterUp = 0;
      }
      if (brake > 0) {
        lockAfterDown = 0;
        lockAfterUp = 0;
      }
    } else {
      lockAfterDown = math.max(0, lockAfterDown - dt);
      lockAfterUp = math.max(0, lockAfterUp - dt);
      if (brake > 0.1) {
        lockAfterDown = 0;
        lockAfterUp = 0;
      }
      if (nWheel < idle + 0.05 * range) lockAfterUp = 0;
    }

    if (!shifting && (!shapeFirst || settled)) {
      final liftOff = prevThrottle >= 0.75 &&
          throttle < 0.75 &&
          current < gears &&
          nWheel > lerp(idle, max, 0.4) * 1.1 &&
          nWheel > lerp(idle, max, 0.5);
      if (!_turn(throttle)) {
        if (liftOff) {
          _start(current + 1);
        } else if (upTest >= upRpm &&
            brake <= 0.1 &&
            throttle != 0 &&
            current > reverseGear &&
            current < gears &&
            lockAfterDown == 0 &&
            topHold == 0) {
          _start(current + 1);
        } else if (current > 1 && downTest <= downRpm && lockAfterUp == 0) {
          final after = downTest * ratioOf(current - 1) / r;
          if (after <= upRpm) _start(current - 1);
        }
      }
    }

    if (shifting && timerRuns) {
      final up = target > current;
      var need = (up ? car.upShiftDelay : car.downShiftDelay) * Tuning.v('probeDelayScale');
      var ready = false;
      if (shapeFirst) {
        clutchTimer = car.detail.clutchDelay * (up ? 1.0 : 0.5);
        if (car.detail.shiftDelayAll > 0) need = car.detail.shiftDelayAll;
        if (shiftTimer < need) {
          shiftTimer += dt;
        } else {
          ready = true;
        }
      } else {
        shiftTimer += dt;
        ready = shiftTimer >= need;
      }
      if (ready) {
        current = target;
        shiftTimer = 0;
        shifts++;
        if (up) {
          lockAfterUp = 0.5;
          if (current == gears) topHold = 0.15;
        } else {
          lockAfterDown = 0.15;
        }
      }
    }
    prevThrottle = throttle;
  }

  void updatePerCar({
    required double dt,
    required double pedal,
    required double brake,
    required double handbrake,
    required double wheelSpeed,
    required double groundSpeed,
    required double idle,
    required double max,
    required double engineSpeed,
    required double gripPeak,
    required double slipAvg,
    required double noContactShare,
    required bool settled,
    required bool timerRuns,
    bool revLimiter = false,
  }) {
    final detail = car.detail;
    final range = max - idle;
    engineSpeedSeen = engineSpeed;

    if (!reverse && topHold == 0 && pedal < prevThrottle) topHold = detail.holdTime;
    if (topHold > 0) topHold = math.max(0, topHold - dt);
    if (pedal < 0 && !reverse && current == 1) {
      topHold = 0;
      prevThrottle = pedal;
    } else if (prevThrottle <= pedal) {
      topHold = 0;
      prevThrottle = pedal;
    } else if (topHold == 0) {
      prevThrottle = pedal;
    }
    final lowGrip = gripPeak < detail.shiftLowSpeed;
    var lo = detail.bandLo, hi = detail.bandHi;
    if (lowGrip) {
      final raise = (1 - detail.bandLo) * detail.shiftLowRaise;
      lo = lo + raise;
      hi = hi + raise;
      lo = lo >= 0 ? math.min(lo, 0.99) : 0;
      hi = hi >= 0 ? math.min(hi, 1.0) : 0;
    }
    double t;
    if (brake >= 1e-6 || handbrake >= 0.1) {
      t = 0;
    } else {
      if (pedal >= detail.econFloor && pedal < detail.econCeil) {
        t = math.max(economy, (pedal - detail.econFloor) / (detail.econCeil - detail.econFloor));
      } else if (pedal < detail.econCeil) {
        t = 0;
      } else if (pedal <= lo) {
        t = 1;
      } else if (pedal <= hi) {
        t = (detail.bandLo - pedal) / (detail.bandHi - detail.bandLo) + 1;
      } else {
        t = 0;
      }
      if (lowGrip) t = math.min(economy, t);
    }
    if (detail.recover > 1e-6) {
      if (brake >= 1e-6 || handbrake >= 0.1 || t <= 1e-6) {
        economyRampTimer = 0;
        t = 0 * t / detail.recover;
      } else {
        if (economyRampTimer < detail.recover) economyRampTimer = math.min(detail.recover, dt + economyRampTimer);
        t = economyRampTimer * t / detail.recover;
      }
    }
    economy = t;
    final tAbs = math.min(1.0, t.abs());
    final upFrac = clamp(lerp(detail.shiftUpAgg, detail.shiftUpEco, tAbs), 0, 1);
    var downFrac = lerp(detail.shiftDownAgg, detail.shiftDownEco, tAbs);
    if (current < detail.gearMult.length) downFrac *= detail.gearMult[current];
    downFrac = clamp(downFrac, 0, 1);
    final upRpm = idle + upFrac * range;
    final downRpm = idle + downFrac * range;

    var vBlend = current > 1 ? detail.shiftBlendGear : detail.shiftBlendFirst;
    if (current > 1 && gripPeak > 0 && gripPeak < detail.shiftBlendGripRef) {
      vBlend += (1 - gripPeak / detail.shiftBlendGripRef) * detail.shiftBlendGripSlope;
    }
    if (brake >= 1e-6) vBlend = 1;
    final wBlend = detail.shiftDownBlend >= 0 ? detail.shiftDownBlend : vBlend;
    final vc = clamp(vBlend, 0, 1), wc = clamp(wBlend, 0, 1);
    final lockDown = 0.15 + 0.35 * vc;
    final lockUp = 0.5 + 0.5 * vc;

    final r = ratioOf(current);
    final nWheel = r * wheelSpeed;
    final nGround = r * groundSpeed;
    final fast = math.max(nWheel, nGround), slow = math.min(nWheel, nGround);
    final upTest = slow + vc * (fast - slow);
    final downTest = fast + wc * (slow - fast);
    final manualFlag = detail.liftOffEnabled;

    if (!shifting) {
      if (settled) {
        lockAfterDown = math.max(0, lockAfterDown - dt);
        lockAfterUp = math.max(0, lockAfterUp - dt);
        if (engineSpeed <= idle + clamp(detail.launchRpm, 0, 1) * range) lockAfterUp = 0;
      }
      if (revLimiter) lockAfterUp = 1;
      if (brake > 0) {
        lockAfterDown = 0;
        lockAfterUp = 0;
      }
      final nextUp = _nextUp(current);
      final nextDown = _nextDown(current);
      final canUp = nextUp != current;
      final canDown = current > 1 && nextDown != current;
      var up = brake <= 0.1 && canUp && !manualFlag && pedal != 0 && settled && upRpm <= upTest;
      if (up) {
        final slipBlock = 0.05 + 0.95 * vc < slipAvg;
        final stopped = nGround * radsToRpm < idle;
        up = !(slipBlock || stopped);
      }
      up = up && (current > 1 || pedal > 0);
      up = up && lockAfterDown <= 0 && topHold <= 0;
      up = up && noContactShare < 1;
      final afterShift = canDown ? downTest * ratioOf(nextDown) / r : 0.0;
      final down =
          canDown && downTest <= downRpm && !manualFlag && settled && !up && afterShift <= upRpm && lockAfterUp <= 0;
      if (detail.neutralOnLift && pedal.abs() < 0.1 && nGround > 0.1) {
        if (current != 1) _start(1);
      } else if (!_turn(pedal)) {
        if (up) {
          _start(nextUp);
        } else if (down) {
          _start(nextDown);
        }
      }
    }

    if (shifting) {
      if (timerRuns) {
        clutchTimer = detail.clutchDelay * (target < current ? 0.5 : 1.0);
        final limit = detail.shiftDelayAll > 0
            ? detail.shiftDelayAll
            : (target == 1 || target <= current ? car.downShiftDelay : car.upShiftDelay);
        if (shiftTimer < limit) {
          shiftTimer += dt;
        } else {
          shiftTimer = 0;
          current = target;
          shifts++;
        }
      }
      if (target < current) lockAfterDown = lockDown;
      if (current < target) lockAfterUp = lockUp;
    }
  }

  int _nextUp(int gear) {
    final list = car.detail.gearList;
    if (list.isEmpty) return math.min(gear + 1, gears);
    final i = list.indexOf(gear);
    return math.min(list[i + 1 < list.length ? i + 1 : list.length - 1], gears);
  }

  int _nextDown(int gear) {
    final list = car.detail.gearList;
    if (list.isEmpty) return math.max(gear - 1, 0);
    final i = list.indexOf(gear);
    return math.max(0, list[i > 1 ? i - 1 : 0]);
  }

  void _start(int gear) {
    target = gear;
    shiftTimer = 0;
  }

  static const _mults = [1.0, 1.0, 1.0, 1.0, 1.05, 1.1, 1.15, 1.2, 1.25, 1.25, 1.25, 1.25];
  double _gearMult(int gear) => _mults[(gear - 1).clamp(0, _mults.length - 1)];
}

class Driveline {
  final CarSpec car;
  final Engine engine;
  final Gearbox gearbox;
  final bool shiftSequence, limits;
  final int mode;
  double c = 0, e = 0;
  bool slipping = true;
  double airTimer = 0;
  bool airLatch = false;
  double throttleUsed = 0;
  double clutchTorque = 0;
  double clutchCk = 0;
  double lastTe = 0;
  double onEngine = 0;
  double carriedTorque = 0;
  final bool shapeFirst;
  final bool gateOn;
  double tg = 0;
  double lastShaft = 0;
  double gatherSpeed = 0;
  double spinCap = double.infinity;

  Driveline(this.car, this.engine, this.gearbox,
      {required this.shiftSequence,
      required this.limits,
      required this.mode,
      this.shapeFirst = false,
      this.gateOn = false}) {
    engine.zeroAboveMax = limits;
    gearbox.shapeFirst = shapeFirst;
  }

  bool get gateOpen => (mode & ~2) == 0;

  bool get settled => gateOpen || (tg > 0 && e >= 0.95) || (tg == 0 && e == 0);

  double _throttleFor(double w, double need) {
    if (engine.torque(w, 0) >= need) return 0;
    if (engine.torque(w, 1) <= need) return 1;
    var lo = 0.0, hi = 1.0;
    for (var i = 0; i < 30; i++) {
      final mid = 0.5 * (lo + hi);
      if (engine.torque(w, mid) < need) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return 0.5 * (lo + hi);
  }

  double _shape(double u) {
    if (!shiftSequence || u == 0) return u;
    final detail = car.detail;
    final changing = gearbox.shifting;
    final manual = detail.clutchDelay > 0.09 || detail.shiftDelayAll > 0;
    if (manual) {
      double cap;
      if (!changing) {
        cap = gearbox.clutchTimer > 0 ? math.max(0.2, e) : u.abs();
      } else {
        cap = math.max(detail.shiftThrottleMin, math.pow(e, 1.6).toDouble()) * (gearbox.reverse ? -1 : 1);
      }
      return cap < 0 ? 0 : math.min(u.abs(), cap) * sgn(u);
    }
    // No shaping while the gear and target gear are both first or reverse.
    if (tg == e || gearbox.reverse || (gearbox.current == 1 && gearbox.target == 1)) return u;
    final p = tg > e ? 0.4 : 1.0;
    final m = e <= 0 ? 0.0 : math.min(1.0, math.pow(e, p).toDouble());
    final a = (m * u).abs();
    return (a < 0.05 ? 0.05 : math.min(1.0, a)) * sgn(u);
  }

  double _gatherShaped({
    required double dt,
    required double throttle,
    required double nw,
    required double ng,
    required bool anyContact,
    double handbrake = 0,
  }) {
    final detail = car.detail;
    final idle = engine.idle, w = engine.max;
    final first = gearbox.reverse || gearbox.current == 1;
    final shifting = gearbox.shifting;
    var u = throttle;

    if (limits) {
      if (!anyContact) {
        airTimer = engine.speed / w > detail.airCutFrac ? airTimer + dt : 0;
        if (airTimer >= detail.airCutTime) airLatch = true;
      } else {
        airTimer = 0;
        airLatch = false;
      }
      if (airLatch) u = 0;
    }
    final uRaw = u;
    final ngEff = ng.abs() < (nw * uRaw).abs() ? nw * uRaw.abs() : ng;
    if (gearbox.reverse) u *= Tuning.v('reverseThrottleFactor') * detail.reverseThrottleMult;
    if (u < 0 && !gearbox.hasReverse) u = 0;
    gearbox.clutchTimer = math.max(0, gearbox.clutchTimer - dt);

    var launch = false;
    if (mode == 0) {
      c = 1;
      e = 1;
      tg = 1;
    } else {
      u = _shape(u);
      final wL = idle + 0.01 + clamp(detail.launchRpm, 0, 1) * (w - idle - 0.01);
      launch = first && ngEff.abs() < engine.speed && engine.speed <= wL && u.abs() < 1;
      if (!shifting) tg = 1;
      if (u == 0 && engine.speed <= wL && first) tg = 0;
      if ((u < 0 && !gearbox.reverse) || (u > 0 && gearbox.reverse)) tg = 0;
      if (handbrake != 0 && Tuning.v('handbrakeClutch') > 0 && (first || detail.handbrakeClutch)) tg = 0;
      if (shifting && mode == 1 && shiftSequence) tg = 0;
      if (u == 0) tg = tg < 0 ? 0 : math.min(detail.offThrottleTransmission, tg);
      final a = u.abs();
      var target = tg;
      double rate;
      if (tg < c) {
        rate = math.max(0.0, detail.clutchOpen) * math.max(1.0, 10 * c);
      } else {
        final bite = launch ? lerp(idle, w, clamp(detail.clutchBite, 0, 1)) : idle;
        rate = (bite <= engine.speed || e != 0) ? math.max(0.0, detail.clutchClose) * math.max(1.0, 10 - 10 * c) : 0.0;
        if (launch) {
          final n = c + rate * dt;
          if (n < a || a > 1) {
            final x = math.max(0.0, math.min(n, a));
            if (c < x) {
              target = math.min(x, tg);
            } else {
              rate = rate * math.min(1.0, a) * 0.35;
            }
          } else if (c < a) {
            target = math.min(a, tg);
          } else {
            rate = rate * a * 0.35;
          }
        }
      }
      if (rate != 0) c = math.max(0.0, c + clamp(target - c, -rate * dt, rate * dt));
      final k = launch
          ? detail.clutchExpLaunch
          : math.max(0.0, lerp(detail.clutchExpLaunch, detail.clutchExpFull, math.min(1.0, a)));
      e = c <= 0 ? 0 : clamp(math.pow(math.min(1.0, c), k).toDouble(), 0, 1);
    }

    final cap = car.peakTorque;
    final ck = e * detail.clutchKinetic * cap;
    final cs = e * detail.clutchStatic * cap;
    if (mode == 0) {
      slipping = false;
    } else {
      final tLast = (carriedTorque + lastTe).abs();
      final held = slipping ? (tLast <= cs && (engine.speed - nw).abs() <= 1) : !(cs == 0 || cs < tLast);
      slipping = nw < idle || !held;
    }
    u = u.abs();

    final ix = detail.clutchSideInertia;
    final iUse = _ie + (slipping ? 0.0 : ix);
    final pull = Tuning.v('slipRevPull') > 0 && mode == 1 && ((shifting && e <= 0) || (e > 0 && slipping)) && idle < nw;
    if (pull) {
      final rg = gearbox.ratioOf(gearbox.current);
      final rt = gearbox.ratioOf(gearbox.target);
      final wt = rg.abs() > 1e-6 ? nw * rt / rg : nw;
      final ut = _throttleFor(engine.speed, iUse * (wt - engine.speed) / dt - onEngine);
      u = math.min(1.0, u + detail.engMatchGain * (ut - u));
    } else if (limits && u > 0) {
      final engaged = ix != 0 || onEngine != 0;
      final r = engaged ? detail.revRateEngaged : detail.revRate;
      final u0 = _throttleFor(engine.speed, 0);
      if (r > 0 && u > u0 && u0 < 1) {
        final g = r * (u - u0) / (1 - u0);
        final ut = _throttleFor(engine.speed, iUse * g * 0.10471976 - onEngine);
        if (u > ut) u = ut;
      }
    }

    if (engine.speed >= (1 - car.revLimiterRange) * w) u = 0;

    final te = engine.torque(engine.speed, u);
    throttleUsed = u;
    clutchCk = ck;
    lastTe = te;
    engine.fuelCut = u == 0 && throttle != 0;
    final wBefore = engine.speed;
    final wGather = math.max(idle, engine.speed + dt * te / iUse);
    engine.speed = gateOn ? wGather : math.min(wGather, engine.max);
    gatherSpeed = engine.speed;
    spinCap = mode != 1 && mode != 2
        ? double.infinity
        : slipping
            ? (ck > 0 ? engine.speed - nw : double.infinity)
            : (gateOn ? w - wBefore : double.infinity);
    clutchTorque = slipping ? ck * sgn(engine.speed - nw) : (gateOn || mode == 0 ? te : torqueAt(nw, dt));
    return clutchTorque;
  }

  bool get locked => !slipping;
  bool get open => mode != 0 && e <= 0;

  double get _ie => math.max(1e-3, car.engineInertia);

  double gather({
    required double dt,
    required double throttle,
    required double nw,
    required double ng,
    required bool anyContact,
    double handbrake = 0,
  }) {
    lastShaft = nw;
    return _gatherShaped(dt: dt, throttle: throttle, nw: nw, ng: ng, anyContact: anyContact, handbrake: handbrake);
  }

  double torqueAt(double nwTrial, double dt) {
    if (slipping) return clutchCk * sgn(engine.speed - nwTrial);
    final c = (engine.speed - nwTrial) * (_ie + car.detail.clutchSideInertia) / dt;
    if (c * lastTe <= 0) return lastTe + c;
    return lastTe + sgn(lastTe) * math.max(c.abs() - lastTe.abs(), 0.0);
  }

  void post(double dt, double nwNew, {double sideInertia = 0, double shaftPred = double.nan, double dOverRatio = 0}) {
    final w1 = engine.speed;
    final iUse = _ie + (slipping ? 0.0 : car.detail.clutchSideInertia + sideInertia);
    final gap = nwNew - w1;
    final double tcl;
    if (slipping) {
      tcl = clutchCk > 0 ? sgn(gap) * math.min(clutchCk, gap.abs() * iUse / dt) : 0.0;
    } else if (gateOn && !shaftPred.isNaN) {
      tcl = iUse * (shaftPred - w1) / dt + dOverRatio;
    } else {
      tcl = iUse * gap / dt;
    }
    final wPost = math.max(engine.idle, w1 + dt * tcl / iUse);
    engine.speed = gateOn ? math.min(wPost, engine.max) : wPost;
    onEngine = tcl;
    carriedTorque = gateOn ? sgn(tcl) * math.min(dOverRatio.abs(), tcl.abs()) : tcl;
  }
}

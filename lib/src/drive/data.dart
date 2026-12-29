import 'dart:math' as math;

import 'curve.dart';
import 'vec.dart';

class Table {
  final List<String> header;
  final List<Map<String, String>> rows;
  Table(this.header, this.rows);

  static Table parse(String text) {
    final lines = text.split(RegExp(r'\r?\n'));
    final header = lines.first.split('\t');
    final rows = <Map<String, String>>[];
    for (final line in lines.skip(1)) {
      if (line.trim().isEmpty) continue;
      final cells = line.split('\t');
      rows.add({for (var i = 0; i < header.length; i++) header[i]: i < cells.length ? cells[i] : ''});
    }
    return Table(header, rows);
  }

  Map<String, Map<String, String>> index(String column) => {for (final r in rows) r[column]!.toLowerCase(): r};
}

double num0(String? s, [double fallback = 0]) {
  if (s == null) return fallback;
  final t = s.trim();
  if (t.isEmpty || t == '?') return fallback;
  return double.tryParse(t) ?? fallback;
}

List<double> nums(String? s) =>
    (s ?? '').trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).map(double.parse).toList();

V3 vec3(String? s) {
  final t = (s ?? '').replaceAll('[', '').replaceAll(']', '').split(',');
  if (t.length < 3) return V3.zero;
  return V3(double.parse(t[0]), double.parse(t[1]), double.parse(t[2]));
}

class TorqueCurve {
  final List<double> rpm;
  final List<double> y;
  final int interp;
  late final DataCurve _curve = DataCurve(rpm, y, interp);
  TorqueCurve(this.rpm, this.y, [this.interp = 1]);

  factory TorqueCurve.parse(String s, [int interp = 1]) {
    final rpm = <double>[], y = <double>[];
    for (final kv in s.trim().split(RegExp(r'\s+'))) {
      if (kv.isEmpty) continue;
      final p = kv.split(':');
      rpm.add(double.parse(p[0]));
      y.add(double.parse(p[1]));
    }
    return TorqueCurve(rpm, y, interp);
  }

  double get idleRpm => rpm.length > 1 ? rpm[1] : 750;
  double get maxRpm => rpm.isNotEmpty ? rpm.last : 6000;

  double at(double r) {
    if (rpm.isEmpty) return 0;
    return _curve.at(r);
  }
}

class TyreBlock {
  final double peakAngleDeg, limitAngleDeg, latMult, peakRatio, limitRatio, longMult, peakMu, slideMu;
  const TyreBlock(this.peakAngleDeg, this.limitAngleDeg, this.latMult, this.peakRatio, this.limitRatio, this.longMult,
      this.peakMu, this.slideMu);
}

class TyreSpec {
  final String name;
  final TyreBlock road, off;
  final double loadSensitivity,
      loadStability,
      loadShapeVarianceScale,
      tractionStiffnessSpeedMult,
      tractionStiffnessSpeedCap;
  final double roadLoss, roadWetLoss, offLoss, roadRollGain;
  final double damageShapeVarianceScale, damageCScale, punctureReduction, burstReduction;
  TyreSpec(this.name, this.road, this.off, this.loadSensitivity, this.loadStability, this.loadShapeVarianceScale,
      this.tractionStiffnessSpeedMult, this.tractionStiffnessSpeedCap, this.roadLoss, this.roadWetLoss, this.offLoss,
      {this.roadRollGain = 0,
      this.damageShapeVarianceScale = 1,
      this.damageCScale = 1,
      this.punctureReduction = 0.3,
      this.burstReduction = 0.5});

  static TyreSpec fromRow(Map<String, String> r) {
    TyreBlock block(String p) => TyreBlock(
          num0(r['${p}_peak_angle']),
          num0(r['${p}_limit_angle']),
          num0(r['${p}_side_mult'], 1),
          num0(r['${p}_peak_ratio']),
          num0(r['${p}_limit_ratio']),
          num0(r['${p}_long_mult'], 1),
          num0(r['${p}_peak_grip']),
          num0(r['${p}_slide_grip']),
        );
    return TyreSpec(
      r['key']!,
      block('road'),
      block('off'),
      num0(r['load_sensitivity'], 0.1),
      num0(r['load_stability']),
      num0(r['load_shape_scale'], 1),
      num0(r['speed_stiffness']),
      num0(r['speed_stiffness_cap'], 5),
      num0(r['road_grip_loss']),
      num0(r['road_wet_loss']),
      num0(r['off_grip_loss']),
      roadRollGain: num0(r['road_rolling_drag']),
      damageShapeVarianceScale: num0(r['damage_shape_scale'], 1),
      damageCScale: num0(r['damage_grip_scale'], 1),
      punctureReduction: num0(r['puncture_loss'], 0.3),
      burstReduction: num0(r['burst_loss'], 0.5),
    );
  }
}

class AxleSusp {
  final double compDamp, reboundDamp, upper, lower, raise, arb;
  final double rollCentreHeight, rollArmMult, pitchArmMult;
  const AxleSusp(this.compDamp, this.reboundDamp, this.upper, this.lower, this.raise, this.arb,
      [this.rollCentreHeight = 0, this.rollArmMult = -1, this.pitchArmMult = -1]);
}

class Diff {
  final double maxRamp;
  final bool locked;
  const Diff(this.maxRamp, this.locked);
}

class RampDiff {
  final double preload, ramp, maxRamp, accelRamp, decelRamp;
  final bool forceLocked;
  const RampDiff(this.preload, this.ramp, this.maxRamp, this.accelRamp, this.decelRamp, this.forceLocked);
  static const open = RampDiff(0, 0, 0, 0, 0, false);
}

class SpringCurve {
  final List<double> t, s;
  const SpringCurve(this.t, this.s);

  static SpringCurve? parse(String? text) {
    final t = <double>[], s = <double>[];
    for (final kv in (text ?? '').trim().split(RegExp(r'\s+'))) {
      if (kv.isEmpty) continue;
      final p = kv.split(':');
      t.add(double.parse(p[0]));
      s.add(double.parse(p[1]));
    }
    return t.length >= 2 ? SpringCurve(t, s) : null;
  }

  double at(double x) {
    if (x <= t.first) return s.first;
    for (var i = 1; i < t.length; i++) {
      if (x <= t[i]) return lerp(s[i - 1], s[i], (x - t[i - 1]) / (t[i] - t[i - 1]));
    }
    return s.last;
  }
}

class AxleDetail {
  final double share, progression, fastBump, fastRebound, fastBumpSpeed, fastReboundSpeed, extLo, extHi;
  final SpringCurve? curve;
  const AxleDetail(this.share, this.progression, this.fastBump, this.fastRebound, this.fastBumpSpeed,
      this.fastReboundSpeed, this.curve, this.extLo, this.extHi);
}

class DriveDetail {
  final int gearboxMode;
  final double clutchKinetic, clutchStatic, clutchBite, launchRpm, clutchClose, clutchOpen, clutchDelay;
  final double clutchExpLaunch, clutchExpFull, airCutFrac, airCutTime, shiftThrottleMin, offThrottleTransmission;
  final bool liftOffEnabled, neutralOnLift, handbrakeClutch, engineDecoupled, firmHandbrake;
  final bool steersRear, steersAll, steersNone, noBurnout, brakeKeepsDrive, strongAirControl;
  final double revRate, revRateEngaged, engMatchGain;
  final double ackermann,
      slideCap,
      slideCapFull,
      slideBrake,
      slideSlipGain,
      slideYawGate,
      slideLoDeg,
      slideHiDeg,
      slideFloor;
  final double coastSplit, coastFull, coastZero, coastSteer, coastFlat, coastKLo, coastKHi;
  final double launchGain, launchAxle, launchSurf, launchPitch;
  final double clutchSideInertia, diffInertia, shiftDelayAll;
  final RampDiff frontDiff, rearDiff, centreDiff;
  final AxleDetail front, rear;
  final double downforceMin, downforceAir, downforceK1, downforceK2;
  final double shiftUpAgg, shiftUpEco, shiftDownAgg, shiftDownEco, shiftLowSpeed, shiftLowRaise;
  final double shiftBlendFirst, shiftBlendGear, shiftBlendGripSlope, shiftBlendGripRef, shiftDownBlend;
  final double econFloor, econCeil, bandLo, bandHi, recover, holdTime, reverseThrottleMult;
  final List<double> gearMult;
  final List<int> gearList;
  final bool gateOpen;
  final double steerOutFwd, steerBackFwd, steerOutRev, steerBackRev;

  final double inAirPitch, inAirRoll, inAirYaw, inAirPitchCap, inAirRollCap, inAirYawCap;

  final double tyreSquash, tyreSoft, tyreSideLoss, tyreOverload;

  const DriveDetail({
    required this.gearboxMode,
    required this.clutchKinetic,
    required this.clutchStatic,
    required this.clutchBite,
    required this.launchRpm,
    required this.clutchClose,
    required this.clutchOpen,
    required this.clutchDelay,
    required this.clutchExpLaunch,
    required this.clutchExpFull,
    required this.airCutFrac,
    required this.airCutTime,
    required this.shiftThrottleMin,
    required this.offThrottleTransmission,
    required this.liftOffEnabled,
    required this.neutralOnLift,
    required this.handbrakeClutch,
    required this.engineDecoupled,
    required this.firmHandbrake,
    required this.steersRear,
    required this.steersAll,
    required this.steersNone,
    required this.noBurnout,
    required this.brakeKeepsDrive,
    required this.strongAirControl,
    required this.revRate,
    required this.revRateEngaged,
    required this.engMatchGain,
    required this.ackermann,
    required this.slideCap,
    required this.slideCapFull,
    required this.slideBrake,
    required this.slideSlipGain,
    required this.slideYawGate,
    required this.slideLoDeg,
    required this.slideHiDeg,
    required this.slideFloor,
    required this.coastSplit,
    required this.coastFull,
    required this.coastZero,
    required this.coastSteer,
    required this.coastFlat,
    required this.coastKLo,
    required this.coastKHi,
    required this.launchGain,
    required this.clutchSideInertia,
    required this.shiftDelayAll,
    required this.diffInertia,
    required this.launchAxle,
    required this.launchSurf,
    required this.launchPitch,
    required this.frontDiff,
    required this.rearDiff,
    required this.centreDiff,
    required this.front,
    required this.rear,
    required this.downforceMin,
    required this.downforceAir,
    required this.downforceK1,
    required this.downforceK2,
    required this.shiftUpAgg,
    required this.shiftUpEco,
    required this.shiftDownAgg,
    required this.shiftDownEco,
    required this.shiftLowSpeed,
    required this.shiftLowRaise,
    required this.shiftBlendFirst,
    required this.shiftBlendGear,
    required this.shiftBlendGripSlope,
    required this.shiftBlendGripRef,
    required this.shiftDownBlend,
    required this.econFloor,
    required this.econCeil,
    required this.bandLo,
    required this.bandHi,
    required this.recover,
    required this.holdTime,
    required this.reverseThrottleMult,
    required this.gearMult,
    required this.gearList,
    required this.gateOpen,
    required this.steerOutFwd,
    required this.steerBackFwd,
    required this.steerOutRev,
    required this.steerBackRev,
    this.tyreSquash = 0,
    this.tyreSoft = 0,
    this.tyreSideLoss = 0,
    this.tyreOverload = 0,
    this.inAirPitch = 0,
    this.inAirRoll = 0,
    this.inAirYaw = 0,
    this.inAirPitchCap = 0,
    this.inAirRollCap = 0,
    this.inAirYawCap = 0,
  });

  double get inAirBase => strongAirControl ? 1.5 : 1.0;

  static const _dDefault = <String, double>{
    'gearbox_mode': 1,
    'clutch_kin': 1,
    'clutch_static': 1,
    'clutch_bite': 0,
    'launch_rpm': 0.05,
    'clutch_close': 0.5,
    'clutch_open': 4,
    'clutch_delay': 0.2,
    'clutch_exp_launch': 3,
    'clutch_exp_full': 0.3,
    'air_cut_frac': 0.9,
    'air_cut_time': 0.2,
    'shift_delay': 0,
    'shift_thr_min': 0.35,
    'off_thr_trans': 1,
    'sp_dn_eco': 0.25,
    'sp_dn_agg': 0.4,
    'sp_up_eco': 0.5,
    'sp_up_agg': 0.85,
    'sp_band_lo': 0.8,
    'sp_band_hi': 0.95,
    'sp_recover': 1.75,
    'sp_low_v': 1.2,
    'sp_low_raise': 0.75,
    'shift_blend_first': 0.95,
    'shift_blend_gear': 0,
    'shift_blend_grip_slope': 0,
    'shift_blend_grip_ref': 1.2,
    'shift_down_blend': -1,
    'econ_floor': 0,
    'econ_ceil': 0.01,
    'hold_time': 0.15,
    'rev_thr_mult': 1,
  };

  static DriveDetail fromRow(Map<String, String>? r, Map<String, String> h) {
    double v(String k, double d) => num0(r?[k], d);
    double dv(String k) => v(k, _dDefault[k]!);
    bool on(String k, [bool d = false]) => v(k, d ? 1 : 0) != 0;
    RampDiff diff(String p) => RampDiff(
          math.max(0, v('${p}_pre', 0)),
          math.max(0, v('${p}_ramp', 0)),
          math.max(0, v('${p}_max', 0)),
          math.max(0, v('${p}_acc', 0)),
          math.max(0, v('${p}_dec', 0)),
          (r?['${p}_lock'] ?? '0') == '1',
        );
    AxleDetail axle(String t) => AxleDetail(
          v('share_$t', 0),
          v('prog_$t', 1),
          v('fast_bump_$t', 0),
          v('fast_reb_$t', 0),
          v('fast_bump_v_$t', 0),
          v('fast_reb_v_$t', 0),
          SpringCurve.parse(r?['curve_$t']),
          v('ext_lo_$t', 1),
          v('ext_hi_$t', 2),
        );
    return DriveDetail(
      gearboxMode: (r?['gate_open'] ?? '0') == '1' ? 0 : dv('gearbox_mode').round(),
      clutchKinetic: dv('clutch_kin'),
      clutchStatic: dv('clutch_static'),
      clutchBite: dv('clutch_bite'),
      launchRpm: dv('launch_rpm'),
      clutchClose: dv('clutch_close'),
      clutchOpen: dv('clutch_open'),
      clutchDelay: dv('clutch_delay'),
      shiftDelayAll: dv('shift_delay'),
      clutchExpLaunch: dv('clutch_exp_launch'),
      clutchExpFull: dv('clutch_exp_full'),
      airCutFrac: dv('air_cut_frac'),
      airCutTime: dv('air_cut_time'),
      shiftThrottleMin: dv('shift_thr_min'),
      offThrottleTransmission: dv('off_thr_trans'),
      liftOffEnabled: on('lift_off'),
      neutralOnLift: on('neutral_on_lift'),
      handbrakeClutch: on('handbrake_clutch'),
      engineDecoupled: on('free_engine', true),
      firmHandbrake: on('firm_handbrake', true),
      steersRear: on('steers_rear'),
      steersAll: on('steers_all'),
      steersNone: on('steers_none'),
      noBurnout: on('no_burnout'),
      brakeKeepsDrive: on('brake_keeps_drive'),
      strongAirControl: on('strong_air'),
      steerOutFwd: v('st_out_f', 1),
      steerBackFwd: v('st_back_f', -1),
      steerOutRev: v('st_out_r', 1),
      steerBackRev: v('st_back_r', -1),
      revRate: num0(h['rev_rate']),
      revRateEngaged: num0(h['rev_rate_engaged']),
      engMatchGain: v('eng_match_gain', 0),
      ackermann: v('ackermann', 1),
      slideCap: v('slide_cap', -1),
      slideCapFull: v('slide_cap_full', -1),
      slideBrake: v('slide_brake', 1),
      slideSlipGain: v('slide_slip_gain', 1),
      slideYawGate: v('slide_yaw_gate', 1),
      slideLoDeg: v('slide_lo_deg', 1),
      slideHiDeg: v('slide_hi_deg', 80),
      slideFloor: v('slide_floor', 0.2),
      coastSplit: v('coast_k_split', 1),
      coastFull: v('coast_full', 3),
      coastZero: v('coast_zero', 9),
      coastSteer: v('coast_steer', 10),
      coastFlat: v('coast_flat', 0.01),
      coastKLo: v('coast_k_lo', 0.13),
      coastKHi: v('coast_k_hi', 0.10),
      launchGain: v('launch_gain', 0),
      clutchSideInertia: math.max(0, v('clutch_inertia', 0)),
      diffInertia: math.max(0, v('diff_inertia', 0)),
      launchAxle: v('launch_axle', 0),
      launchSurf: v('launch_surface', 0),
      launchPitch: v('launch_pitch', 0.7),
      frontDiff: diff('df'),
      rearDiff: diff('dr'),
      centreDiff: diff('dc'),
      front: axle('f'),
      rear: axle('r'),
      downforceMin: v('df_min', 0),
      downforceAir: v('df_air', 1),
      downforceK1: v('df_k1', 0.665),
      shiftUpAgg: dv('sp_up_agg'),
      shiftUpEco: dv('sp_up_eco'),
      shiftDownAgg: dv('sp_dn_agg'),
      shiftDownEco: dv('sp_dn_eco'),
      shiftLowSpeed: dv('sp_low_v'),
      shiftLowRaise: dv('sp_low_raise'),
      shiftBlendFirst: dv('shift_blend_first'),
      shiftBlendGear: dv('shift_blend_gear'),
      shiftBlendGripSlope: dv('shift_blend_grip_slope'),
      shiftBlendGripRef: dv('shift_blend_grip_ref'),
      shiftDownBlend: dv('shift_down_blend'),
      econFloor: dv('econ_floor'),
      econCeil: dv('econ_ceil'),
      bandLo: dv('sp_band_lo'),
      bandHi: dv('sp_band_hi'),
      recover: dv('sp_recover'),
      holdTime: dv('hold_time'),
      reverseThrottleMult: dv('rev_thr_mult'),
      gearMult: nums(r?['gear_mult']),
      gearList: nums(r?['gear_list']).map((x) => x.round()).toList(),
      gateOpen: (r?['gate_open'] ?? '0') == '1',
      downforceK2: v('df_k2', 0.035),
      tyreSquash: v('tyre_squash', 0),
      tyreSoft: v('tyre_soft', 0),
      tyreSideLoss: v('tyre_side_loss', 0),
      tyreOverload: v('tyre_overload', 0),
      inAirPitch: v('air_pitch', 0),
      inAirRoll: v('air_roll', 0),
      inAirYaw: v('air_yaw', 0),
      inAirPitchCap: v('air_pitch_cap', 0),
      inAirRollCap: v('air_roll_cap', 0),
      inAirYawCap: v('air_yaw_cap', 0),
    );
  }
}

class WheelGeom {
  final V3 pos;
  final double radius;
  final bool front;
  final bool left;
  final double rimRatio;
  final double width;
  const WheelGeom(this.pos, this.radius, this.front, this.left, [this.rimRatio = 0.75, double? width])
      : width = width ?? 0.7 * radius;
}

class BikeSpec {
  final double maxBank, stickLeanMult, leanReturnFrac;
  final double wheelieBalancePoint, stoppieBalancePoint, rearBalanceMult, frontBalanceMult, wheelieSpeedTerm;
  const BikeSpec({
    required this.maxBank,
    required this.stickLeanMult,
    required this.leanReturnFrac,
    required this.wheelieBalancePoint,
    required this.stoppieBalancePoint,
    required this.rearBalanceMult,
    required this.frontBalanceMult,
    required this.wheelieSpeedTerm,
  });

  factory BikeSpec.fromRow(Map<String, String> r) => BikeSpec(
        maxBank: num0(r['max_bank']),
        stickLeanMult: num0(r['stick_lean'], 1),
        leanReturnFrac: num0(r['lean_return'], 0.1),
        wheelieBalancePoint: num0(r['wheelie_balance']),
        stoppieBalancePoint: num0(r['stoppie_balance']),
        rearBalanceMult: num0(r['rear_balance']),
        frontBalanceMult: num0(r['front_balance']),
        wheelieSpeedTerm: num0(r['wheelie_speed_term'], 1),
      );
}

class CarSpec {
  final String model, cls, handlingName;
  final double mass;
  final V3 comOffset, inertiaMult, box;

  final V3? partInertia;
  final double dragCoeff, linearC, linearV;
  final List<double> ratios;
  final double? reverseRatio;
  final int forwardGears;
  final double finalDrive, gearboxMaxSpeed, upShiftDelay, downShiftDelay;
  final double peakTorque, engineBraking, engineInertia, revLimiterRange;
  final TorqueCurve curve;
  final double driveBiasFront, brakeForce, brakeBias, handbrakeForce, steerLockDeg;
  final double tractionBias, lowSpeedTractionLoss, wheelMass;
  final Diff frontDiff, rearDiff;
  final TyreSpec tyreFront, tyreRear;
  final double roadPeakF, roadSlideF, roadPeakR, roadSlideR;
  final AxleSusp suspF, suspR;
  final double downforceMaxSpeed, downforceBias, downforceMinScale, downforceMaxScale, absBias, absStrength;
  final List<WheelGeom> wheels;
  final String geometrySource;
  final double boxCentreZ;
  final BikeSpec? bike;
  final DriveDetail detail;

  CarSpec({
    required this.model,
    required this.cls,
    required this.handlingName,
    required this.mass,
    required this.comOffset,
    required this.inertiaMult,
    required this.box,
    this.partInertia,
    required this.dragCoeff,
    required this.linearC,
    required this.linearV,
    required this.ratios,
    required this.reverseRatio,
    required this.forwardGears,
    required this.finalDrive,
    required this.gearboxMaxSpeed,
    required this.upShiftDelay,
    required this.downShiftDelay,
    required this.peakTorque,
    required this.engineBraking,
    required this.engineInertia,
    required this.revLimiterRange,
    required this.curve,
    required this.driveBiasFront,
    required this.brakeForce,
    required this.brakeBias,
    required this.handbrakeForce,
    required this.steerLockDeg,
    required this.tractionBias,
    required this.lowSpeedTractionLoss,
    required this.wheelMass,
    required this.frontDiff,
    required this.rearDiff,
    required this.tyreFront,
    required this.tyreRear,
    required this.roadPeakF,
    required this.roadSlideF,
    required this.roadPeakR,
    required this.roadSlideR,
    required this.suspF,
    required this.suspR,
    required this.downforceMaxSpeed,
    required this.downforceBias,
    required this.downforceMinScale,
    required this.downforceMaxScale,
    required this.absBias,
    required this.absStrength,
    required this.wheels,
    required this.geometrySource,
    required this.boxCentreZ,
    required this.detail,
    this.bike,
  });

  double get topRatio => ratios.last;

  List<double> get driveAxleValues {
    final b = f32(driveBiasFront);
    if (b < 0) return const [0.0, 0.0];
    if (b < f32(0.1)) return const [0.0, 1.0];
    if (b > f32(0.9)) return const [1.0, 0.0];
    final front = f32(b + b);
    return [front, f32(2 - front)];
  }
}

class Target {
  final String model, cls;
  final double topSpeed, zeroTwenty, zeroSixty, sixtyZero, turnRadius, latG, steerG;
  const Target(this.model, this.cls, this.topSpeed, this.zeroTwenty, this.zeroSixty, this.sixtyZero, this.turnRadius,
      this.latG, this.steerG);
}

class CarData {
  final Map<String, Map<String, String>> handling,
      registry,
      wheelSizes,
      collision,
      geometry,
      assists,
      bikes,
      detail,
      inertia;
  final Map<String, TyreSpec> tyres;
  final List<Target> targets;

  CarData._(this.handling, this.registry, this.wheelSizes, this.collision, this.geometry, this.assists, this.bikes,
      this.detail, this.inertia, this.tyres, this.targets);

  static const files = [
    'tyres.tsv',
    'vehicle_geometry.tsv',
    'performance.tsv',
    'handling.tsv',
    'vehicle_registry.tsv',
    'wheel_sizes.tsv',
    'vehicle_collision.tsv',
    'handling_assists.tsv',
    'bike_handling.tsv',
    'handling_detail.tsv',
    'vehicle_inertia.tsv',
  ];

  static CarData fromSources(Map<String, String> src) {
    Table t(String f) => Table.parse(src[f]!);
    final tyres = {for (final r in t('tyres.tsv').rows) r['key']!.toLowerCase(): TyreSpec.fromRow(r)};
    final geometry = src.containsKey('vehicle_geometry.tsv')
        ? t('vehicle_geometry.tsv').index('model')
        : <String, Map<String, String>>{};
    final targets = <Target>[];
    for (final r in t('performance.tsv').rows) {
      if (r['class'] == 'boat' || r['class'] == 'cycle') continue;
      targets.add(Target(
        r['model']!.toLowerCase(),
        r['class']!,
        num0(r['top_speed']),
        num0(r['zero_twenty']),
        num0(r['zero_sixty']),
        num0(r['sixty_zero']),
        num0(r['turn_radius']),
        num0(r['side_g']),
        num0(r['steering_g']),
      ));
    }
    return CarData._(
      t('handling.tsv').index('handling'),
      t('vehicle_registry.tsv').index('model'),
      t('wheel_sizes.tsv').index('model'),
      t('vehicle_collision.tsv').index('vehicle'),
      geometry,
      src.containsKey('handling_assists.tsv')
          ? t('handling_assists.tsv').index('handling')
          : <String, Map<String, String>>{},
      src.containsKey('bike_handling.tsv')
          ? {
              for (final r in t('bike_handling.tsv').rows)
                if ((r['handling'] ?? '').isNotEmpty) r['handling']!.toLowerCase(): r
            }
          : <String, Map<String, String>>{},
      src.containsKey('handling_detail.tsv')
          ? t('handling_detail.tsv').index('handling')
          : <String, Map<String, String>>{},
      src.containsKey('vehicle_inertia.tsv')
          ? t('vehicle_inertia.tsv').index('model')
          : <String, Map<String, String>>{},
      tyres,
      targets,
    );
  }

  CarSpec? car(String model) {
    final reg = registry[model];
    if (reg == null) return null;
    final h = handling[(reg['handling'] ?? '').toLowerCase()];
    if (h == null) return null;
    final col = collision[model];
    final ws = wheelSizes[model];
    final box = vec3(col?['chassis_box']);
    if (box.len == 0) return null;

    final rawRatios = nums(h['gear_ratios']);
    final fwd = num0(h['gears_fwd']).round();
    if (fwd <= 0 || rawRatios.isEmpty) return null;
    final forward = rawRatios.length > fwd ? rawRatios.sublist(rawRatios.length - fwd) : rawRatios;
    final curve = TorqueCurve.parse(
        h['torque_curve'] ?? '', num0(detail[(reg['handling'] ?? '').toLowerCase()]?['tc_interp'], 1).round());
    if (curve.rpm.length < 2) return null;

    final rF = num0(ws?['front_tyre_radius_m'], num0(col?['wheel_r'], 0.33));
    final rR = num0(ws?['rear_tyre_radius_m'], rF);
    final rimRatio = math.min(0.99, num0(ws?['rim_ratio'], 0.75));

    var gearboxMax = num0(h['gearbox_max_speed_ms'], 100);
    var finalDrive = num0(h['final_drive'], -1);
    if (finalDrive <= 0) {
      final wMax = curve.maxRpm / radsToRpm;
      final driveR = num0(h['drive_bias_front']) > 0 ? rF : rR;
      finalDrive = wMax * driveR / (gearboxSpeedRemap(gearboxMax) * forward.last);
    }

    final geom = geometry[model];
    final List<WheelGeom> wheels;
    String geomSrc;
    if (geom != null && geom['lf_x'] != null && geom['lf_x']!.isNotEmpty) {
      wheels = [
        for (final w in ['lf', 'rf', 'lr', 'rr'])
          if ((geom['${w}_x'] ?? '').isNotEmpty)
            WheelGeom(
              V3(num0(geom['${w}_x']), num0(geom['${w}_y']), num0(geom['${w}_z'])),
              num0(geom[w.endsWith('f') ? 'wheel_radius_front_m' : 'wheel_radius_rear_m'], w.endsWith('f') ? rF : rR),
              w.endsWith('f'),
              w.startsWith('l'),
              rimRatio,
              double.tryParse(geom['wheel_bound_width_${w.endsWith('f') ? 'front' : 'rear'}_m'] ?? ''),
            )
      ];
      geomSrc = 'table';
    } else {
      final wheelbase = box.y * 0.58;
      final halfTrack = (box.x - num0(ws?['front_width_mm'], 230) / 1000) / 2;
      const zc = -0.06;
      wheels = [
        WheelGeom(V3(-halfTrack, wheelbase / 2, zc), rF, true, true, rimRatio),
        WheelGeom(V3(halfTrack, wheelbase / 2, zc), rF, true, false, rimRatio),
        WheelGeom(V3(-halfTrack, -wheelbase / 2, zc), rR, false, true, rimRatio),
        WheelGeom(V3(halfTrack, -wheelbase / 2, zc), rR, false, false, rimRatio),
      ];
      geomSrc = 'box estimate';
    }

    TyreSpec tyre(String? name) => tyres[(name ?? '').toLowerCase()] ?? tyres['default']!;
    final tf = tyre(h['tyre_front']);
    final tr = tyre(h['tyre_rear']);

    double mu(String key, double fallback) {
      final v = num0(h[key]);
      return v > 0 ? v : fallback;
    }

    return CarSpec(
      model: model,
      cls: reg['cls'] ?? '',
      handlingName: h['handling']!,
      mass: num0(h['mass_kg'], 1500),
      comOffset: V3(num0(h['com_x']), num0(h['com_y']), num0(h['com_z'])),
      inertiaMult: () {
        final m = nums(h['inertia_mult']);
        return m.length == 3 ? V3(m[0], m[1], m[2]) : const V3(1, 1, 1);
      }(),
      box: box,
      partInertia: () {
        final r = inertia[model];
        return r == null ? null : V3(num0(r['ix_pitch']), num0(r['iy_roll']), num0(r['iz_yaw']));
      }(),
      dragCoeff: num0(h['drag_coeff'], 0.00055),
      linearC: num0(h['linear_c']),
      linearV: num0(h['linear_v']),
      ratios: forward,
      reverseRatio: rawRatios.length > fwd && rawRatios.first < 0 ? rawRatios.first : null,
      forwardGears: fwd,
      finalDrive: finalDrive,
      gearboxMaxSpeed: gearboxMax,
      upShiftDelay: num0(h['upshift_delay']),
      downShiftDelay: num0(h['downshift_delay']),
      peakTorque: num0(h['torque_nm'], 600),
      engineBraking: num0(h['engine_braking'], 100),
      engineInertia: num0(h['engine_inertia'], 0.1),
      revLimiterRange: num0(detail[(reg['handling'] ?? '').toLowerCase()]?['eng_rev_range'], 0.01),
      curve: curve,
      driveBiasFront: num0(h['drive_bias_front']),
      brakeForce: num0(h['brake_force'], 0.4),
      brakeBias: num0(h['brake_bias'], 0.55),
      handbrakeForce: num0(h['handbrake_force'], 0.4),
      steerLockDeg: num0(h['steer_lock_deg'], 40),
      tractionBias: num0(h['traction_bias'], 0.5),
      lowSpeedTractionLoss: num0(h['low_speed_traction_loss']),
      wheelMass: num0(h['wheel_mass'], 20),
      frontDiff: Diff(num0(h['front_diff_ramp']), false),
      rearDiff: Diff(num0(h['rear_diff_ramp']), (h['rear_diff_locked'] ?? '') == 'True'),
      tyreFront: tf,
      tyreRear: tr,
      roadPeakF: mu('road_peak_f', tf.road.peakMu),
      roadSlideF: mu('road_slide_f', tf.road.slideMu),
      roadPeakR: mu('road_peak_r', tr.road.peakMu),
      roadSlideR: mu('road_slide_r', tr.road.slideMu),
      suspF: AxleSusp(
          num0(h['comp_damp_f'], 0.3),
          num0(h['rebound_damp_f'], 0.6),
          num0(h['upper_f'], 0.14),
          num0(h['lower_f'], -0.15),
          num0(h['raise_f']),
          num0(h['arb_f']),
          num0(h['roll_centre_f']),
          num0(h['roll_arm_f'], -1),
          num0(h['pitch_arm_f'], -1)),
      suspR: AxleSusp(
          num0(h['comp_damp_r'], 0.3),
          num0(h['rebound_damp_r'], 0.6),
          num0(h['upper_r'], 0.14),
          num0(h['lower_r'], -0.15),
          num0(h['raise_r']),
          num0(h['arb_r']),
          num0(h['roll_centre_r']),
          num0(h['roll_arm_r'], -1),
          num0(h['pitch_arm_r'], -1)),
      downforceMaxSpeed: num0(h['downforce_max_speed'], 85),
      downforceBias: num0(h['downforce_bias'], 0.425),
      downforceMinScale: 0,
      downforceMaxScale: num0(h['downforce_max_scale']),
      absBias: num0(h['abs_bias'], 0.5),
      absStrength: num0(assists[(reg['handling'] ?? '').toLowerCase()]?['abs_strength'], 0.45),
      wheels: wheels,
      geometrySource: geomSrc,
      boxCentreZ: num0(geom?['chassis_box_centre_z'], 0.25),
      detail: DriveDetail.fromRow(detail[(reg['handling'] ?? '').toLowerCase()], h),
      bike: wheels.length == 2 && bikes.containsKey((reg['handling'] ?? '').toLowerCase())
          ? BikeSpec.fromRow(bikes[(reg['handling'] ?? '').toLowerCase()]!)
          : null,
    );
  }
}

double get pi => math.pi;

double gearboxSpeedRemap(double ms) {
  const mphPerMs = 2.2369363;
  const xs = [0.0, 100.0, 200.0, 260.0, 300.0];
  const ys = [0.0, 90.0, 180.0, 210.0, 300.0];
  final mph = ms * mphPerMs;
  if (mph >= xs.last) return ms;
  for (var i = 1; i < xs.length; i++) {
    if (mph <= xs[i]) {
      final t = (mph - xs[i - 1]) / (xs[i] - xs[i - 1]);
      return lerp(ys[i - 1], ys[i], t) / mphPerMs;
    }
  }
  return ms;
}

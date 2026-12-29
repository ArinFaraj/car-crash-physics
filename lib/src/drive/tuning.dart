class TuningValue {
  final String key;
  final double value;
  final String note;
  const TuningValue(this.key, this.value, this.note);
}

class Tuning {
  static final Map<String, TuningValue> _table = {
    for (final a in const [
      TuningValue('wheelInertiaFactor', 0.5, 'wheel inertia = wheel mass x radius^2 x this'),
      TuningValue('lowSpeedSlipFloor', 0.3, 'floor of the side slip denominator (m/s), used without signedSideSlip'),
      TuningValue('lateralForceStabilize', 1,
          '1 = the side force of a wheel stops its corner within a step at most; used without sideStopCap'),
      TuningValue('absEnabled', 1, '1 = anti-lock brakes'),
      TuningValue('torqueCutDuringShift', 1, '1 = no drive while an upshift runs'),
      TuningValue('bikeLeanControl', 1, '1 = bikes lean with the stick and balance wheelies and stoppies'),
      TuningValue(
          'bikeContactNormal', 1, '1 = the load of a bike wheel acts along the ground normal, 0 = body up axis'),
      TuningValue('diffSideInertia', 1,
          '1 = the lock torque of a diff counts the clutch, engine and diff inertia on each side, 0 = wheels only'),
      TuningValue('diffLooksAhead', 1,
          '1 = a diff compares the spins the wheels would have after the step, 0 = the spins they have now'),
      TuningValue('partInertia', 1, 'cars: 1 = inertia from the table or typical parts, 0 = a solid box'),
      TuningValue('sagIsLowerLimit', 1, '1 = the springs carry the car at the lower suspension limit'),
      TuningValue('comZShift', 0, 'metres added to the height of the centre of mass'),
      TuningValue('tyreArmHeightRef', 1,
          'height the roll and pitch arms scale with: 1 = hub height at rest, 2 = live body height, 0 = wheel radius'),
      TuningValue('launchRpmFraction', 0, 'engine speed floor while the clutch slips = idle + this x (max - idle)'),
      TuningValue('clutchSlipBelowIdle', 1, '1 = the engine holds idle while the wheels turn slower'),
      TuningValue('circleTestSpeed', 4, 'speed of the full lock circle test (m/s)'),
      TuningValue('skidpadStopRollDeg', 0, 'above 0 the skidpad test ends at this body roll (degrees)'),
      TuningValue('skidpadStopOnWheelLift', 0, '1 = the skidpad test ends when a wheel lifts'),
      TuningValue('skidpadSpeed', 12, 'speed of the skidpad test (m/s)'),
      TuningValue('latGHorizontal', 1, 'side g of a test: 1 = in the horizontal plane, 0 = along the rolled body'),
      TuningValue('crashSweeps', 12, 'velocity sweeps per step for wall contacts'),
      TuningValue('crashRestitution', 0.1, 'bounce of a wall hit'),
      TuningValue('crashFrictionCap', 0, 'above 0 it caps the friction of fast wall hits, which grows to 2'),
      TuningValue('bodyFriction', 0.4, 'friction of the car body; two bodies multiply'),
      TuningValue('bodyRestitution', 0.1, 'bounce of the car body; two bodies multiply'),
      TuningValue('carCarFrictionCap', 2, 'cap of the friction between fast cars'),
      TuningValue('tyreDamageX', 1, 'scales the grip a damaged tyre loses'),
      TuningValue(
          'clutchModel', 1, '1 = a clutch with a torque limit that slips and locks, 0 = engine tied to the wheels'),
      TuningValue('shiftSequence', 1, '1 = shifts open and close the clutch and match revs, 0 = a plain torque cut'),
      TuningValue('gearboxMode', 1, '1 = the mode in the car table, 2 = shifts without a torque gap on every car'),
      TuningValue('limitedSlip', 1, '1 = ramp type limited slip diffs, 0 = open diffs'),
      TuningValue('coastBrake', 1, '1 = engine braking off the throttle that fades with speed and steering'),
      TuningValue('engineLimits', 1, '1 = limited rev rise, a throttle cut in the air and no torque past the red line'),
      TuningValue('spinFalsePosition', 1, 'wheel spin solver: 1 = false position, 0 = bisection'),
      TuningValue('signedSideSlip', 1, '1 = side slip without a speed floor, full at standstill'),
      TuningValue('staticLoadRef', 1, '1 = tyres compare their load with the corner weight at rest'),
      TuningValue('camberGrip', 1, '1 = a leaning wheel loses grip'),
      TuningValue('launchControl', 1, '1 = the throttle eases off when the driven wheels spin up at launch'),
      TuningValue('curvedSprings', 1, '1 = spring curves, fast rebound damping and force along the contact normal'),
      TuningValue('perCarDownforce', 1, '1 = downforce factors from the car table'),
      TuningValue('speedCaps', 1, '1 = 150 m/s and one turn per second at most, and drag never reverses the car'),
      TuningValue('ackermannSteering', 1, '1 = the front wheels steer by different angles, 10 rad/s at most'),
      TuningValue('ackermannOutsideOnly', 1, '1 = only the outside front wheel gets the correction, 0 = both'),
      TuningValue('steerFrameHz', 60, 'frame rate the wheel angle rate is meant for, 0 = the step rate'),
      TuningValue('slideHelp', 1, '1 = the steering helps to catch a slide'),
      TuningValue('slideHelpQ', 1, '1 = slide help knows the steer command, 0 = always full help'),
      TuningValue('dragTwice', 0, '1 = drag counts twice'),
      TuningValue('sequentialStep', 1, '1 = each force moves the body before the next is found, 0 = all summed first'),
      TuningValue('rollingResistance', 1, '1 = rolling resistance from load, speed and tyre pressure'),
      TuningValue('handbrakeClutch', 1, '1 = the handbrake opens the clutch in first and reverse'),
      TuningValue('perCarShiftPoints', 1, '1 = shift points from the car table'),
      TuningValue('lockedInertia', 1, '1 = the wheels also carry the engine inertia while the clutch is locked'),
      TuningValue('absPositiveRelease', 1, '1 = anti-lock lets go at positive slip, 0 = at negative slip'),
      TuningValue('surfaceGrip', 1, '1 = the road takes the grip its tyre row says, 0 = none'),
      TuningValue('throttleBeforeClutch', 1, '1 = the throttle is shaped before the clutch moves'),
      TuningValue(
          'slipRevPull', 1, '1 = the engine is pulled toward the speed of the new gear while the clutch is open'),
      TuningValue('sideStopCap', 1, '1 = side force capped by what stops the contact point, shared by wheel load'),
      TuningValue('probeDelayScale', 1, 'scales the shift delays'),
      TuningValue(
          'latTest', 0, 'side g test: 0 = skidpad with a slow steer ramp, 1 = full lock circle with rising speed'),
      TuningValue('latRampRate', 0.25, 'speed rise of that circle (m/s per second)'),
      TuningValue('reverseThrottleFactor', 1, 'scales the throttle in reverse'),
      TuningValue('tyreRadiusFloor', 0, 'metres a flat tyre keeps above its rim'),
    ])
      a.key: a
  };

  static final Map<String, double> _overrides = {};

  static double v(String key) => _overrides[key] ?? _table[key]!.value;
  static void set(String key, double value) {
    if (!_table.containsKey(key)) throw ArgumentError('unknown tuning value $key');
    _overrides[key] = value;
  }

  static Iterable<TuningValue> get all => _table.values;
  static Map<String, double> get overrides => Map.unmodifiable(_overrides);
}

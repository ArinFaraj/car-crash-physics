class Param {
  final String name;
  final double defaultValue;
  final String note;
  double value;

  Param(this.name, this.defaultValue, this.note) : value = defaultValue;

  bool get changed => value != defaultValue;
}

class Params {
  final Map<String, Param> _all = {};

  Params() {
    void add(String name, double value, String note) => _all[name] = Param(name, value, note);

    add('contact.velocityIterations', 8, 'rounds of the hard contact velocity solver');
    add('contact.touch', 0.002, 'gap (m) under which a point takes part in the velocity solver');
    add('contact.bufferCap', 1024, 'contacts per part step, shared by its substeps');
    add('contact.friction', 0.3, 'friction of a contact');
    add('contact.margin', 0.1, 'how far around a car contacts are looked for (m)');
    add('contact.faceSpacing', 0,
        'metres between contact points on an outer cell face, 0 = the middle only; keep it under the thinnest obstacle');
    add('substep.minHz', 120, 'least substeps per second');
    add('substep.speedFactor', 3, 'substeps per second per m/s of the fastest point');
    add('substep.max', 16, 'most substeps in a part step');
    add('solver.iterations', 8, 'most solver passes per substep');
    add('solver.minIterations', 2, 'least solver passes per substep');
    add('solver.tolerance', 1e-10, 'squared node movement (m^2) under which the passes stop');
    add('node.maxSpeed', 150, 'node speed limit (m/s) on every axis');
    add('keep.maxSteps', 239, 'steps after which keeping nodes behind a plane gives up');
    add('hex.youngCap', 99999992, 'stiffest cell (Pa)');
    add('hex.poissonSlot', 0.00765625, 'sideways strain of a cell without a row of its own');
    add('material.youngExp', 7.18, 'stiffness of a cell without a row of its own, power of ten (Pa)');
    add('material.yieldMin', 0.01, 'strain at which such a cell starts to bend for good');
    add('material.yieldMax', 2.0, 'strain at which it bends no further');
    add('material.creep', 10000, 'how fast it takes the new shape, per second');
    add('event.overlap', 0.1, 'overlap over the smaller volume at which a cell counts as hit');
    add('event.maskBits', 1024, 'nodes a hit can mark');
    add('event.pad', 0.1, 'how far around the contacts a hit reaches (m)');
    add('health.deadStrain', 0.25, 'mean lasting strain at which a part counts as fully damaged');
    add('panel.strengthBumper', 5000, 'pin strength of bumpers and wings (N s)');
    add('panel.strengthDefault', 100, 'pin strength of other parts (N s)');
    add('glass.groupRadiusMult', 0.25, 'radius (m) of a hole per unit of hit strength');
    add('glass.wholePaneRadius', 0.35, 'a hole this big (m) takes the whole pane');
    add('glass.smashRadius', 1000, 'radius that stands for the whole pane');
    add('glass.forceShatter', 0.25, 'hit strength above which a pane breaks');
    add('glass.randomBand', 0.3, 'chance that a middling hit only cracks the pane');
    add('glass.queueBudget', 4, 'glass hits applied per frame');
    add('glass.minRadius', 0, 'smallest hole (m)');
    add('glass.hit.min', 0.1, 'weaker hits do nothing');
    add('glass.hit.max', 0.25, 'stronger hits get one fixed strength');
    add('glass.touch.floor', 5, 'a push on a pane above this (N s) is a hit');
    add('glass.touch.min', 1000, 'push (N s) where the strength of a hit starts to grow');
    add('glass.touch.max', 30000, 'push (N s) of a hit of strength 1');
    add('glass.touch.least', 0.1, 'least strength of a push on a pane');
    add('glass.stop.loss', 13, 'speed (m/s) lost in 0.1 s that breaks the windscreen');
    add('glass.stop.delay', 0.2, 'seconds from that stop to the break');
    add('glass.sensorStrength', 0.3, 'strength of a hit from the frame of a pane bending');
    add('glass.sensor.crack', 0.001, 'bend over the pane diagonal that cracks it');
    add('glass.sensor.break', 0.02, 'bend over the pane diagonal that breaks it');
    add('glass.sensor.volume', 3.4028234663852886e38, 'volume change that counts as a crack, off by default');
    add('glass.sensor.volumeLimit', 3.4028234663852886e38, 'volume change that breaks the pane, off by default');
    add('glass.seed', 7, 'seed of the glass dice');
    add('wheel.breakThreshold', 1000, 'damage at which a wheel comes off');
    add('wheel.collisionScale', 0.5, 'wheel damage per unit of collision');
    add('wheel.shareScale', 0.05, 'overlap (m) at which a wheel takes half of a push');
    add('wheel.seed', 11, 'seed of the wheel dice');
  }

  Param operator [](String name) {
    final p = _all[name];
    if (p == null) throw ArgumentError('unknown parameter $name');
    return p;
  }

  double v(String name) => this[name].value;

  void set(String name, double value) => this[name].value = value;

  Iterable<Param> get all => _all.values;
}

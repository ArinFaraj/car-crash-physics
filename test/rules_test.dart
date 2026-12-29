import 'dart:math' as math;
import 'dart:typed_data';

import 'package:car_crash_physics/damage.dart';
import 'package:test/test.dart';

import 'support.dart' show damage;

void check(String name, bool ok, [String detail = '']) => expect(ok, isTrue, reason: '$name $detail');

class _Plate extends Obstacle {
  @override
  final Mover mover;
  _Plate(this.mover);
  @override
  Plane? planeFor(double x, double y, double z, double margin) {
    final face = Plane(0, 1, 0, mover.at[1] + 0.5, 0);
    return face.dist(x, y, z) < margin && y < 0.5 ? face : null;
  }
}

void crashRules(Params p, DamageData db) {
  final sum = sumPushes([
    ([300.0, 0.0, 0.0], [1.0, 0.0, 0.0]),
    ([0.0, 100.0, 0.0], [0.0, 1.0, 0.0]),
    ([4.0, 0.0, 0.0], [9.0, 9.0, 9.0])
  ])!;
  Hinge swung(HingeSpec spec, double from, double speed, double seconds, {double idle = 0, double wear = 0}) {
    final h = Hinge(spec)
      ..open()
      ..wear = wear;
    for (var i = 0; i < (idle + seconds) * 120; i++) {
      if (i == idle * 120) h.angle = from;
      h.step(1 / 120, along: 0, across: spec.lid ? gravity : 0, speed: speed, luck: () => 0.5);
    }
    return h;
  }

  final slammed = swung(HingeSpec.door, 1.2, 20, 1, idle: 1),
      worn = swung(HingeSpec.door, 1.2, 20, 1, idle: 1, wear: 0.6);
  final push = (Hinge(HingeSpec.door)..angle = HingeSpec.door.maxAngle).wind(20);
  check('the air pushes an open door shut and it latches again unless worn',
      slammed.latched && !worn.latched && push == -400, '${push.toStringAsFixed(0)} N m at 72 km/h');
  final lifted = swung(HingeSpec.bonnet, 0.3, 15, 2), resting = swung(HingeSpec.bonnet, 0.3, 0, 2);
  check('the air throws an open bonnet up at 54 km/h, at rest it falls shut', lifted.angle > 0.8 && resting.angle < 0.1,
      '${lifted.angle.toStringAsFixed(2)} and ${resting.angle.toStringAsFixed(2)} rad');
  check(
      'damage amount: lengths add up, 5 N s and less is skipped, the point is the weighted mean',
      (sum.total - 400).abs() < 1e-9 &&
          (sum.at[0] - 0.75).abs() < 1e-9 &&
          (sum.at[1] - 0.25).abs() < 1e-9 &&
          (sum.way[0] - 3 / math.sqrt(10)).abs() < 1e-9,
      '${sum.total} N s at ${sum.at}');
  check(
      'damage amount: a landing counts a quarter and a soft one nothing, a push from above or the side all of it',
      liftedTotal(8000, [0, 0, 1], [0, 0, 1], 1500, 1 / 60) == 2000 &&
          liftedTotal(2000, [0, 0, 1], [0, 0, 1], 1500, 1 / 60) == 0 &&
          liftedTotal(8000, [0, 0, -1], [0, 0, -1], 1500, 1 / 60) == 8000 &&
          liftedTotal(8000, [0, 1, 0], [0, 1, 0], 1500, 1 / 60) == 8000);
  final small = Soft(Cage.box([0, 0, 0], [1, 1, 1], 1, 1, 1)..lumpMass(80), p);
  final cube = small.constraints.whereType<HexCell>().first;
  check(
      'no healthy cell counts as turned inside out',
      [for (final name in db.cagedCars) Soft(db.cage(name)..lumpMass(1500), p)]
          .every((s) => s.constraints.whereType<HexCell>().every((c) => c.smallestCorner(s.x) > 0.001)));
  final inside = Float64List.fromList(small.x);
  final corner = cube.nodes[0] * 3;
  for (var k = 0; k < 3; k++) {
    inside[corner + k] = inside[corner + k] < 0.5 ? 0.8 : 0.2;
  }
  final wrong = cube.smallestCorner(inside);
  for (var i = 0; i < 10; i++) {
    cube.unfold(inside);
  }
  check('a corner pushed through the far side of its cell comes back out', wrong < 0 && cube.smallestCorner(inside) > 0,
      '${wrong.toStringAsFixed(3)} to ${cube.smallestCorner(inside).toStringAsFixed(4)}');
  final burst = Float64List(24)..[corner] = 5000;
  cube.calm(small.x, burst, 1 / 120);
  final kept = [for (final n in cube.nodes) burst[n * 3]].reduce((a, b) => a + b);
  check('a runaway corner is slowed and the cell keeps its momentum',
      burst[corner] < 2500 && (kept - 5000).abs() < 1e-6, '${burst[corner].toStringAsFixed(0)} m/s, sum $kept');
  final still = Soft(Cage.box([0, 0, 0], [1, 1, 1], 1, 1, 1)..lumpMass(80), p);
  still
    ..constraints.clear()
    ..obstacles.add(WallObstacle(const Plane(0, 1, 0, 0.05, 0)));
  final rest = Float64List(24);
  still.glide(rest, 1 / 120, 0);
  final leaves = rest.map((q) => q.abs()).reduce(math.max);
  check('nodes that start 5 cm inside a wall stay there without gaining speed',
      leaves < 1e-9 && still.x[1].abs() < 1e-9, '${leaves.toStringAsFixed(3)} m/s');
  still
    ..overlapPush = 0.01
    ..glide(rest, 1 / 120, 0);
  check(
      'a part comes out by 1 percent of the overlap per step',
      rest.every((q) => q.abs() < 1e-9) &&
          ([for (var i = 1; i < 24; i += 3) still.x[i]].reduce(math.min) - 0.0005).abs() < 1e-6,
      '${still.x[1].toStringAsFixed(5)} m');
  final shove = _Plate(Mover(1 / 400, [0.01, 0, 0, 0, 0.01, 0, 0, 0, 0.01], [0.5, -0.5, 0.5], [0, 4, 0], [0, 0, 0]));
  final hit4 = Soft(Cage.box([0, 0, 0], [1, 1, 1], 1, 1, 1)..lumpMass(80), p)..obstacles.add(shove);
  final met = Float64List(24);
  for (var i = 0; i < 6; i++) {
    hit4.glide(met, 1 / 120, 4);
  }
  final boxKg = hit4.cage.nodeCount / hit4.invMass.first, boxV = hit4.motion(met).velocity[1];
  check(
      'a moving body of finite weight pushes a cage and loses what it gives',
      boxV > 1 && shove.mover.vel[1] < 4 && (boxKg * boxV + 400 * shove.mover.vel[1] - 1600).abs() < 16,
      'cage ${boxV.toStringAsFixed(2)} m/s, body ${shove.mover.vel[1].toStringAsFixed(2)} m/s');
}

void main() {
  test('contacts, doors, air and cells', () => crashRules(Params(), damage));
  test('solver, glass, wheels, health and tyres', _rules);
}

void _rules() {
  final p = Params();
  final cage = damage.cage('sedan');
  cage.lumpMass(1500);
  final soft = Soft(cage, p);
  final cells = soft.constraints.whereType<HexCell>().toList();

  final n120 = soft.substepCount(1 / 30, 0);
  final n126 = soft.substepCount(1 / 30, 42);
  final n60 = soft.substepCount(1 / 60, 41);
  check('substeps round up: 1/30 s at 120 Hz is 4, at 126 Hz is 5, 1/60 s at 123 Hz is 3',
      n120 == 4 && n126 == 5 && n60 == 3, '$n120 $n126 $n60');

  final rest = Float64List.fromList(soft.x);
  for (final c in cells) {
    c.resetLambda();
    c.solve(soft, 14400);
  }
  var drift = 0.0;
  for (var i = 0; i < rest.length; i++) {
    drift = math.max(drift, (soft.x[i] - rest[i]).abs());
  }
  check('rest cage does not move in a solve pass', drift < 1e-9, 'max move $drift m');

  final cell = cells[7];
  soft.x.setAll(0, rest);
  final i0 = cell.nodes[7];
  soft.x[i0 * 3] += 0.05;
  cell.resetLambda();
  final stretched = Float64List.fromList(soft.x);
  cell.solve(soft, 14400);
  var moved = 0.0;
  for (final n in cell.nodes) {
    for (var k = 0; k < 3; k++) {
      moved = math.max(moved, (soft.x[n * 3 + k] - stretched[n * 3 + k]).abs());
    }
  }
  check('a disturbed cell moves back toward rest', moved > 1e-6, 'max move $moved m');
  var before = 0.0, after = 0.0;
  for (final n in cell.nodes) {
    for (var k = 0; k < 3; k++) {
      before += math.pow(stretched[n * 3 + k] - rest[n * 3 + k], 2);
      after += math.pow(soft.x[n * 3 + k] - rest[n * 3 + k], 2);
    }
  }
  check('one pass reduces the distance from rest', after < before, '$before -> $after');

  final wall = WallObstacle(Plane(0, -1, 0, -(rest[1] + 1e-3), 0.3));
  check('a fixed wall stays where it is during a pass', wall.planeFor(rest[0], rest[1], rest[2], 0.1)!.d == wall.p.d);
  final lone = ContactPoint([3], [255])..bind(soft.invMass);
  check('single node contact has share 1', (lone.shares.first - 1).abs() < 1e-12);
  final face = soft.points.firstWhere((q) => q.nodes.length == 4);
  check('face contact shares reproduce the point motion',
      (face.shares.asMap().entries.fold(0.0, (a, e) => a + e.value * face.weights[e.key]) - 1).abs() < 1e-12);

  final restPts = [
    for (final n in cells[7].nodes) [for (var k = 0; k < 3; k++) rest[n * 3 + k]]
  ];
  final co = math.cos(0.4), si = math.sin(0.4);
  final moved8 = [
    for (final q in restPts) [co * q[0] - si * q[1] + 3.0, si * q[0] + co * q[1] - 1.0, q[2] + 0.5]
  ];
  final big = 3.4028234663852886e38;
  final rigid = measureCell(restPts, moved8, volumeTrip: big, volumeLimit: big, crack: 0.001, breakAt: 0.02);
  check('rigid motion of a cell gives no strain', rigid.strain < 1e-6 && rigid.volume < 1e-6,
      'strain ${rigid.strain}, volume ${rigid.volume}');
  final scaled = [
    for (final q in restPts) [q[0] * 1.1, q[1] * 1.1, q[2] * 1.1]
  ];
  final grow = measureCell(restPts, scaled, volumeTrip: big, volumeLimit: big, crack: 0.001, breakAt: 0.02);
  check('uniform scale 1.1 gives volume change 0.331', (grow.volume - 0.331).abs() < 1e-9, 'volume ${grow.volume}');
  final shoved = [for (final q in moved8) List<double>.from(q)];
  shoved[3][2] += 0.05;
  final dent = measureCell(restPts, shoved, volumeTrip: big, volumeLimit: big, crack: 0.001, breakAt: 0.02);
  check('one node moved 5 cm gives a residual of that order over the diagonal',
      dent.strain > 0.02 && dent.strain < 0.06, 'strain ${dent.strain}');
  final mwc = Mwc(7);
  final seq = [for (var i = 0; i < 3; i++) mwc.next()];
  final mwc2 = Mwc(7);
  check('MWC sequence repeats for the same seed',
      seq[0] == mwc2.next() && seq[1] == mwc2.next() && seq[2] == mwc2.next());
  check('MWC values lie in 0 to 1', seq.every((v) => v >= 0 && v < 1));
  final gs = GlassSystem(p);
  final gw = GlassWindow('test');
  gs.hit(gw, gs.sensorHit()!, 0.1);
  check('a sensor hit destroys a class 0 window as the whole pane', gw.destroyed && gw.radius >= 1000 && gw.hits == 1,
      'state ${gw.state}, radius ${gw.radius}');
  final gw2 = GlassWindow('test2');
  gs.hit(gw2, const GlassHit(0.1, [0.0, 0.0, 0.0], damageClass: 1), 0.1);
  check('a light hit on a class 1 window only cracks it', !gw2.destroyed && !gw2.sphere && gw2.hits == 1);
  gs.hit(gw2, const GlassHit(0.3, [0.0, 0.0, 0.0], damageClass: 1), 0.2);
  check('a hit above 0.25 on a class 1 window breaks the pane', gw2.destroyed && gw2.sphere, 'state ${gw2.state}');
  check(
      'collision amount: under half a metre per second at 60 fps is dropped, else the speed change',
      collisionAmount(1500 * 0.49, 1500, 0, 1 / 60) == 0 &&
          (collisionAmount(15000, 1500, 0.25, 1 / 60) - 8).abs() < 1e-9);
  double doorShare(double speed, int hits, bool Function(DoorRule, bool) test) {
    final rng = Mwc(9);
    var n = 0;
    for (var i = 0; i < 20000; i++) {
      final rule = DoorRule(DoorKind.side);
      var opened = false;
      for (var k = 0; k < hits; k++) {
        opened = rule.hit(speed, true, rng.next) != null || opened;
      }
      if (test(rule, opened)) n++;
    }
    return n / 20000;
  }

  final weak10 = doorShare(10, 1, (r, _) => r.weak),
      open10 = doorShare(10, 1, (_, o) => o),
      open40 = doorShare(40, 1, (_, o) => o);
  check('door dice: one 10 m/s hit weakens 0.85 (0.01 + 0.99 x 0.5) and never opens',
      (weak10 - 0.42925).abs() < 0.015 && open10 == 0, '$weak10');
  check('door dice: one 40 m/s hit is past 67.5 and opens 0.8 of the time', (open40 - 0.8).abs() < 0.015, '$open40');
  final eng = EngineRule(const EngineBay([0, 1.5, 0]));
  eng.hit([0, 1.6, 0], 10, () => 0);
  check('engine: 10 m/s on the engine is 10 x 6 x 1.5', (eng.damage - 90).abs() < 1e-9, '${eng.damage}');
  final reachable = EngineRule(const EngineBay([0, 1.5, 0]))..hit([0, 2.3, 0], 4, () => 0);
  check('engine: a slow hit ahead of the bay does not reach it', reachable.damage == 0);
  eng.hit([0, 1.6, 0], 200, () => 0.9);
  check('engine: a hit past 1000 ends at 1000 or 1001', eng.damage == 1001 && eng.isDead, '${eng.damage}');
  final pin = Pin(2000, 100)..load(99);
  check('pin: 99 N s wears nothing, 500 N s takes 500, the rest breaks it',
      pin.left == 2000 && (pin..load(500)).left == 1500 && (pin..load(1500)).broken);

  final te1 = trackerEvent(100, [30, -10, 0]);
  check(
      'tracker event: after is before plus every amount, negatives go to the heal sum, 0 and up are kept',
      te1.before == 100 &&
          te1.after == 120 &&
          te1.heal == 10 &&
          te1.kept == 2 &&
          te1.callsHealListener &&
          te1.callsValueListener,
      '${te1.after} ${te1.heal} ${te1.kept}');
  final te2 = trackerEvent(100, [-5]);
  check('tracker event: a repair alone calls the heal listener and not the value listener',
      te2.after == 95 && te2.heal == 5 && !te2.callsValueListener && te2.callsHealListener);
  final te3 = trackerEvent(100, []);
  check('tracker event: no source leaves the value and calls no listener',
      te3.after == 100 && !te3.callsHealListener && !te3.callsValueListener);
  final te4 = trackerEvent(90, [30], max: 100);
  final te5 = trackerEvent(5, [-10, 20], max: 100);
  check(
      'tracker store: each amount is stored clamped to 0..max, the event after is not',
      te4.after == 120 && te4.stored == 100 && te5.after == 15 && te5.stored == 20,
      '${te4.after} ${te4.stored} ${te5.after} ${te5.stored}');
  final ev0 = buildWheelEvent(0.1, 0.0, 1.0, contact: true, other: true);
  check('wheel event: below 0.2 of the threshold nothing bends', !ev0.bend && !ev0.crossed && ev0.bendAmount == 0);
  final ev1 = buildWheelEvent(0.45, 0.2, 1.0, contact: true, other: true);
  check(
      'wheel event: 0.45 of the threshold bends by -0.4f + 0.9f in single precision',
      ev1.bend &&
          !ev1.crossed &&
          ev1.bendAmount == f32(f32(-0.4) + f32(0.9)) &&
          ev1.effectAmount == f32(f32(-0.6) + f32(0.9)),
      'bend ${ev1.bendAmount} effect ${ev1.effectAmount}');
  final ev2 = buildWheelEvent(1.2, 0.8, 1.0, contact: true, other: true);
  check('wheel event: crossing the threshold flags a break', ev2.crossed && ev2.bendAmount == 1.0);
  final wrng = Mwc(3);
  final wh = Wheel(const WheelHub('t', 0, 0, 0, 0.3, 0.2, true, true), 1.0);
  final r1 = wh.hit(ev1, wrng, carSpeed2: 0, magnitude: 1000);
  check(
      'wheel hit: a growing damage below the threshold bends by the effect value, camber 0.12 rad per unit',
      r1.bent &&
          !r1.broke &&
          (wh.bent - 0.3).abs() < 1e-6 &&
          (wh.camber - 0.036).abs() < 1e-6 &&
          wh.wobbleAmount == ev1.bendAmount,
      'bent ${wh.bent} camber ${wh.camber} wobble ${wh.wobbleAmount}');
  final r2 = wh.hit(ev2, wrng, carSpeed2: 0, magnitude: 1000);
  check('wheel hit: crossing with a free container breaks the wheel off', r2.broke && wh.detached);
  final wh2 = Wheel(const WheelHub('t', 0, 0, 0, 0.3, 0.2, true, true), 1.0);
  wh2.hit(ev2, wrng, carSpeed2: 0, magnitude: 1000, containerNoBreak: true);
  check('wheel hit: the container flag turns the break into a bend', !wh2.detached && wh2.bent == 1.0);
  final wrng2 = Mwc(5);
  var phaseOk = true;
  final wh3 = Wheel(const WheelHub('t', 0, 0, 0, 0.3, 0.2, true, true), 1.0);
  for (var i = 0; i < 2000; i++) {
    wh3.stepWobble(1 / 60, 30, wrng2);
    if (wh3.phase1 < 0 ||
        wh3.phase1 >= 6.2832 ||
        wh3.phase2 < 0 ||
        wh3.phase2 >= 6.2832 ||
        wh3.rate < 0.01 ||
        wh3.rate > 2.0) {
      phaseOk = false;
    }
  }
  check('wheel wobble phases stay in 0..2 pi and the rate in 0.01..2.0', phaseOk);
  final whw = Wheel(const WheelHub('t', 0, 0, 0, 0.3, 0.2, true, true), 1.0);
  whw.stepWobble(1 / 60, 30, Mwc(5));
  final w60 = f32(f32(2 * math.pi) * f32(1 / 60));
  check('wheel wobble step in single precision: phase 1 moves by (2 pi)f x (1/60)f x 0.5 from 0',
      whw.phase1 == f32(w60 * 0.5) && whw.phase2 == 0, '${whw.phase1}');
  check(
      'wheel phase reset speed: (x^2 + y^2) + z^2 in single precision, 15 m/s is not above 225',
      bodySpeed2(15, 0, 0) == 225 &&
          bodySpeed2(9, 12, 0) == 225 &&
          bodySpeed2(0.1, 0.2, 0.3) ==
              f32(f32(f32(f32(0.1) * f32(0.1)) + f32(f32(0.2) * f32(0.2))) + f32(f32(0.3) * f32(0.3))));
  final ws = Wheel(const WheelHub('t', 0, 0, 0, 0.3, 0.2, true, true), 1.0);
  final kRelax = fma32(f32(-0.65), fma32(f32(0.067114092), 6, f32(-0.0067114094)), f32(0.75));
  ws.relaxSpin(6, 0.3);
  final spin1 = ws.spin;
  final bits = ByteData(4);
  int fb(double v) => (bits..setFloat32(0, v)).getUint32(0);
  check('wheel spin step: constants keep their exact floats',
      fb(0.067114092) == 0x3d89731d && fb(-0.0067114094) == 0xbbdbeb62 && fb(-0.65) == 0xbf266666);
  check(
      'wheel spin step: from rest at 6 m/s on a 0.3 m wheel the spin takes k = 0.75 - 0.65 x 0.396 of the gap to 20 rad/s',
      spin1 == f32(f32(f32(6) / f32(0.3)) * kRelax) && (kRelax - 0.4926).abs() < 1e-4,
      '$spin1 k $kRelax');
  for (var i = 0; i < 60; i++) {
    ws.relaxSpin(6, 0.3);
  }
  final sSteady = ws.spin;
  ws.relaxSpin(6, 0.3);
  check(
      'wheel spin step: from rest it settles one float step under the rolling spin and holds there, the old value is kept',
      sSteady == f32(f32(6) / f32(0.3)) - 1.9073486328125e-06 && ws.spin == sSteady && ws.spinBefore == sSteady,
      '$sSteady');
  ws.setSpin(5000);
  final sHi = ws.spin;
  ws.setSpin(-5000);
  final sLo = ws.spin;
  ws.setSpin(double.nan);
  check('wheel spin set: clamped to -1000..1000, a value that is not finite zeroes both',
      sHi == 1000 && sLo == -1000 && ws.spin == 0 && ws.spinBefore == 0);
  final cube = [
    for (var i = 0; i < 8; i++) [(i >> 2 & 1).toDouble(), (i >> 1 & 1).toDouble(), (i & 1).toDouble()]
  ];
  final in1 = inverseTrilinear(cube, [0.2, 0.7, 0.4]);
  check(
      'mount solve: a point inside a unit cell comes back as its (u, v, w)',
      (in1.u - 0.2).abs() < 1e-9 &&
          (in1.v - 0.7).abs() < 1e-9 &&
          (in1.w - 0.4).abs() < 1e-9 &&
          in1.residual <= f32(1e-6),
      '${in1.u} ${in1.v} ${in1.w} ${in1.residual}');
  final out1 = inverseTrilinear(cube, [1.5, 0.5, 0.5]);
  check(
      'mount solve: a point outside is clamped to the cell, the residual is the squared distance',
      out1.u == 1.0 && (out1.v - 0.5).abs() < 1e-9 && (out1.residual - 0.25).abs() < 1e-9,
      '${out1.u} ${out1.residual}');
  final twoX = Float64List.fromList([
    for (var i = 0; i < 12; i++) ...[(i >> 2).toDouble(), (i >> 1 & 1).toDouble(), (i & 1).toDouble()]
  ]);
  final twoCells = [
    [0, 1, 2, 3, 4, 5, 6, 7],
    [4, 5, 6, 7, 8, 9, 10, 11]
  ];
  final mb = bindMount(twoCells, twoX, [1.6, 0.3, 0.5])!;
  final st0 = mountStretch(mb, twoCells, twoX);
  final grown = Float64List.fromList(twoX);
  for (var i = 0; i < 12; i++) {
    grown[i * 3] *= 1.1;
  }
  final st1 = mountStretch(mb, twoCells, grown);
  check(
      'mount bind: the cell holding the point is taken, a rest frame has no stretch, 10 percent along x reads 0.1 on x',
      mb.cell == 1 &&
          (mb.at.u - 0.6).abs() < 1e-9 &&
          st0.every((v) => v.abs() < 1e-12) &&
          (st1[0] - 0.1).abs() < 1e-9 &&
          st1[1].abs() < 1e-12 &&
          st1[2].abs() < 1e-12,
      'cell ${mb.cell} u ${mb.at.u} $st0 $st1');
  final wh4 = Wheel(const WheelHub('t', 0, 0, 0, 0.3, 0.2, true, true), 1.0);
  wh4.stepWobble(1 / 60, 3, wrng2);
  check('wheel wobble does not advance below 5 rad/s', wh4.phase1 == 0 && wh4.phase2 == 0);
  final wh5 = Wheel(const WheelHub('t', 0, 0, 0, 0.3, 0.2, true, true), 1.0);
  final a1 = wh5.damageAmount(const WheelFrame([0.18, 0, 0], 0));
  check('wheel amount: the full stretch term sends 1', a1 == 1.0);
  final a2 = wh5.damageAmount(const WheelFrame([0.18, 0, 0], 0));
  check('wheel amount: nothing is sent again at the same value', a2 == null);
  check(
      'wheel amount modifier: a blast is not capped, other damage stops at 0.9 of the max',
      wheelAmountModifier(5000, max: 1000, current: 100) == 5000 &&
          (wheelAmountModifier(5000, max: 1000, current: 100, source: WheelSource.other) - 800).abs() < 1e-3 &&
          wheelAmountModifier(5000, max: 1000, current: 950, source: WheelSource.other) == 0 &&
          wheelAmountModifier(5000, max: 1000, current: 100, source: WheelSource.crash, wheelCapExempt: true) == 5000);
  check(
      'wheel amount modifier: immune wheel or container gives 0, special x0.1, nearly immune x0.01, vehicle fraction replaces it',
      wheelAmountModifier(50, max: 100, current: 0, wheelImmune: true) == 0 &&
          wheelAmountModifier(50, max: 100, current: 0, containerImmune: true) == 0 &&
          (wheelAmountModifier(50, max: 100, current: 0, special: true) - 5).abs() < 1e-5 &&
          (wheelAmountModifier(50, max: 100, current: 0, nearlyImmune: true) - 0.5).abs() < 1e-5 &&
          (wheelAmountModifier(50, max: 100, current: 30, vehicleSourceFraction: 0.6) - 30).abs() < 1e-9);
  check(
      'wheel flags: contact needs a positive last amount, other follows the causer and the exemption',
      !wheelContactFlag([]) &&
          wheelContactFlag([0, 3]) &&
          !wheelContactFlag([3, 0]) &&
          wheelOtherFlag(hasRecords: false) &&
          wheelOtherFlag(hasRecords: true) &&
          !wheelOtherFlag(hasRecords: true, recordFlag: true, exempt: true) &&
          wheelOtherFlag(hasRecords: true, recordFlag: true, causerIsVehicle: true, selfHarm: true) &&
          !wheelOtherFlag(hasRecords: true, recordFlag: true, causerIsVehicle: true, selfHarm: false));
  final brk = Mwc(5);
  check(
      'wheel break shortcut: chance 0 breaks only a forced wheel, a full budget check is not enough alone',
      !wheelBreakShortcut(0, brk, budgetOk: false) &&
          wheelBreakShortcut(0, brk, budgetOk: true, forced: true) &&
          wheelBreakShortcut(0.5, brk, budgetOk: false) &&
          wheelBreakShortcut(1.01, brk, budgetOk: true));
  check('there is room until used equals capacity', hasRoom(0, 1) && hasRoom(7, 8) && !hasRoom(8, 8) && !hasRoom(1, 1));
  check(
      'wheel mount bent: 0.2 square sum, |d1| over 0.05, then 15 degrees or |d0| over 0.05',
      !mountBent(const WheelFrame([0.15, 0.1, 0], 30)) &&
          mountBent(const WheelFrame([0.2, 0.1, 0], 0)) &&
          !mountBent(const WheelFrame([0.2, 0.04, 0], 40)) &&
          mountBent(const WheelFrame([0.03, 0.2, 0], 16)) &&
          !mountBent(const WheelFrame([0.03, 0.2, 0], 14)) &&
          !mountBent(const WheelFrame([0.2, 0.1, 0], 0), scale: 2) &&
          mountBent(const WheelFrame([0.4, 0.1, 0], 0), flagged: true) &&
          !mountBent(const WheelFrame([0.3, 0.1, 0], 0), flagged: true));
  check(
      'tyre amount: a collision passes below the puncture level, is zeroed across it or the burst level',
      tyreAmountModifier(50, value: 10, burstLevel: 1000, punctureLevel: 100) == 50 &&
          tyreAmountModifier(95, value: 10, burstLevel: 1000, punctureLevel: 100) == 0 &&
          tyreAmountModifier(95, value: 10, burstLevel: 1000, punctureLevel: 100, punctureCrossAllowed: true) == 95 &&
          tyreAmountModifier(300, value: 600, burstLevel: 1000, punctureLevel: 100) == 300 &&
          tyreAmountModifier(500, value: 600, burstLevel: 1000, punctureLevel: 100) == 0 &&
          tyreAmountModifier(500, value: 900, burstLevel: 1000, punctureLevel: 100) == 0 &&
          tyreAmountModifier(500, value: 900, burstLevel: 1000, punctureLevel: 100, burstCrossAllowed: true) == 500);
  check(
      'tyre amount: halved, capped, and zero for a tyre that cannot be damaged',
      tyreAmountModifier(40, value: 0, burstLevel: 1000, punctureLevel: 100, halve: true) == 20 &&
          tyreAmountModifier(80, value: 60, burstLevel: 1000, punctureLevel: 1000, capped: true, capLevel: 100) == 40 &&
          tyreAmountModifier(80, value: 160, burstLevel: 1000, punctureLevel: 1000, capped: true, capLevel: 100) == 0 &&
          tyreAmountModifier(5, value: 0, burstLevel: 1000, punctureLevel: 100, containerNoTyre: true) == 0 &&
          tyreAmountModifier(5, value: 0, burstLevel: 1000, punctureLevel: 100, tyreNoDamage: true) == 0);
  final mgn = wheelHitMagnitude([5.0, -3.0, 5.0]);
  check('wheel hit magnitude: square of 0.2 x the positive amounts', (mgn - 4.0).abs() < 1e-5);
  final srng = Mwc(9);
  final whs = Wheel(const WheelHub('t', 0, 0, 0, 0.3, 0.2, true, true), 1.0);
  final hs1 = whs.hit(ev1, srng, carSpeed2: 0, magnitude: 0.1);
  final hs2 = whs.hit(ev1, srng, carSpeed2: 0, magnitude: 0.1, cosine: 0.0);
  final hs3 = whs.hit(ev1, srng, carSpeed2: 0, magnitude: 100);
  check('wheel hit strength: 0 to 1, saturates at 1, a null cosine skips the 0.1 + 1.9 cos factor',
      hs1.strength > 0.1 * 0.84 && hs1.strength < 0.1 * 1.16 && hs2.strength < hs1.strength && hs3.strength == 1.0);
  final e23 = math.pow(2, -23).toDouble(), e12 = math.pow(2, -12).toDouble();
  check(
      'fma32: one rounding of the exact a x b + c, also where a double sum would round twice',
      fma32(1 + e12, 1 + e12, -f32((1 + e12) * (1 + e12))) == e23 / 2 &&
          fma32(1 + e23, e23 / 2 - e23 * e23 / 2, 1 + e23) == 1 + e23 &&
          f32((1 + e23) * (e23 / 2 - e23 * e23 / 2) + (1 + e23)) == 1 + 2 * e23);
  check(
      'dent weight: 1 within 0.1 m of the hit radius, 0 past 1.5 m, 0.5 at 0.8 m',
      dentWeight(0.05, 0) == 1 &&
          dentWeight(0.3, 0.25) == 1 &&
          dentWeight(2.0, 0.4) == 0 &&
          (dentWeight(1.0, 0.2) - 0.5).abs() < 1e-6,
      '${dentWeight(1.0, 0.2)}');
  final dr1 = Mwc(21), dr2 = Mwc(21);
  final dn = WheelDent();
  dn.bone(0, 1.0, dr1);
  for (var i = 0; i < 5; i++) {
    dr2.nextBits();
  }
  final o0 = dn.offset[0], a0 = dn.angles[0];
  check(
      'wheel dent at full strength: inward 0.01 m, sideways 0.01 m, the x lane -0.02 or 0 m, angles -0.03/-0.03/-0.02 rad, five draws',
      o0[2] == f32(-0.01) &&
          o0[1].abs() == f32(0.01) &&
          (o0[0] == f32(-0.02) || o0[0] == 0) &&
          a0[0] == f32(-0.03) &&
          a0[1] == f32(-0.03) &&
          a0[2] == f32(-0.02) &&
          a0[3] == f32(-0.03) &&
          dr1.state == dr2.state &&
          dn.dirty &&
          dn.active(0) &&
          !dn.active(1),
      '$o0 $a0');
  final y0 = o0[1];
  dn.bone(0, 1.0, dr1);
  check('wheel dent: a second hit keeps the signs and stays at the limits',
      o0[1] == y0 && o0[2] == f32(-0.01) && a0[0] == f32(-0.03) && a0[2] == f32(-0.02));
  final dw = WheelDent();
  dw.bone(0, 1.0, Mwc(21), wide: true);
  check(
      'wide wheel dent: sideways 0.05 m, inward 0.02 m, the x lane -0.02 or 0.02 m',
      dw.offset[0][1].abs() == f32(0.05) && dw.offset[0][2] == f32(-0.02) && dw.offset[0][0].abs() == f32(0.02),
      '${dw.offset[0]}');
  final dh = WheelDent();
  dh.hit([0.05, 2.0, null], 0.0, 0.5, Mwc(3));
  check(
      'wheel dent hit: each damage bone scales the strength by its weight, a missing bone is skipped',
      dh.angles[0][0] == f32(-0.015) && dh.angles[0][2] == f32(-0.01) && !dh.active(1) && !dh.active(2),
      '${dh.angles[0]}');
  final q0 = dentQuat([0.0, 0.0, 0.0, 0.0]);
  final qa = dentQuat([0.02, -0.01, 0.03, 0.0]);
  final hx = 0.01, hy = -0.005, hz = 0.015;
  final qr = [
    math.sin(hx) * math.cos(hy) * math.cos(hz) - math.cos(hx) * math.sin(hy) * math.sin(hz),
    math.cos(hx) * math.sin(hy) * math.cos(hz) + math.sin(hx) * math.cos(hy) * math.sin(hz),
    math.cos(hx) * math.cos(hy) * math.sin(hz) - math.sin(hx) * math.sin(hy) * math.cos(hz),
    math.cos(hx) * math.cos(hy) * math.cos(hz) + math.sin(hx) * math.sin(hy) * math.sin(hz),
  ];
  check(
      'dent quaternion: XYZ Euler angles (x first, then y, then z) through a sine and cosine polynomial',
      q0[0] == 0 &&
          q0[1] == 0 &&
          q0[2] == 0 &&
          q0[3] == 1 &&
          [for (var i = 0; i < 4; i++) (qa[i] - qr[i]).abs()].every((e) => e < 1e-7),
      '$qa');
  final dp = dentPose([0.0, 0.0, 0.0, 1.0], [0.1, 0.0, 0.0, 0.0], [1.0, 1.0, 1.0, 0.0], [1.0, 1.0, 1.0, 1.0],
      [0.0, 0.0, -0.01, 0.0], [0.0, 0.0, 0.02, 0.0]);
  check(
      'dent pose: rotation is the dent quaternion times the rest rotation, translation the rotated rest translation plus the offset',
      (dp.rotation[2] - math.sin(0.01)).abs() < 1e-7 &&
          (dp.rotation[3] - math.cos(0.01)).abs() < 1e-7 &&
          (dp.translation[0] - 0.1 * math.cos(0.02)).abs() < 1e-7 &&
          (dp.translation[1] - 0.1 * math.sin(0.02)).abs() < 1e-7 &&
          (dp.translation[2] + 0.01).abs() < 1e-7,
      '${dp.rotation} ${dp.translation}');
  final wh6 = Wheel(const WheelHub('t', 0, 0, 0, 0.3, 0.2, true, true), 1.0);
  check('wheel amount: a stretch under 3 percent sends nothing',
      wh6.damageAmount(const WheelFrame([0.02, 0.02, 0.02], 40)) == null);
  final paneRest = <List<double>>[
    for (var j = 0; j < 7; j++)
      for (var i = 0; i < 7; i++) [i * 0.18 + 0.35, 0.7 + j * 0.08, 1.0 + 0.05 * math.sin(i * 0.5)]
  ];
  final bRest = Bound16.fromVertices(paneRest);
  var maxStep = 0.0;
  for (var i = 0; i < bRest.count; i++) {
    final v = bRest.vertex(i);
    for (var k = 0; k < 3; k++) {
      maxStep = math.max(maxStep, (v[k] - f32(paneRest[i][k])).abs() / bRest.scale[k]);
    }
  }
  check('bound16: decoded vertices are within 1.5 steps of the input, plus float rounding', maxStep <= 1.51,
      'max $maxStep steps');
  check('bound16: the box is padded by 0.001 and the scale is half extent over 32767',
      (bRest.scale[0] * 32767 - (6 * 0.18 / 2 + 0.001)).abs() < 1e-5, '${bRest.scale[0] * 32767}');
  final qs = bRest.scale[0], qc = bRest.offset[0];
  check('bound16: -0.9 steps maps to 0 and 0.9 to 1 (truncation after +0.5)',
      Bound16.quantize(qc - 0.9 * qs, qc, qs) == 0 && Bound16.quantize(qc + 0.9 * qs, qc, qs) == 1);
  check(
      'bound16: -1.4 steps maps to 0, -1.6 to -1, 1.4 to 1, 1.6 to 2',
      Bound16.quantize(qc - 1.4 * qs, qc, qs) == 0 &&
          Bound16.quantize(qc - 1.6 * qs, qc, qs) == -1 &&
          Bound16.quantize(qc + 1.4 * qs, qc, qs) == 1 &&
          Bound16.quantize(qc + 1.6 * qs, qc, qs) == 2);
  final sensorArgs = (
    volumeTrip: p.v('glass.sensor.volume'),
    volumeLimit: p.v('glass.sensor.volumeLimit'),
    crack: p.v('glass.sensor.crack'),
    breakAt: p.v('glass.sensor.break')
  );
  check(
      'bound16: the same bound object measures nothing',
      measureBound16(bRest, bRest,
              volumeTrip: sensorArgs.volumeTrip,
              volumeLimit: sensorArgs.volumeLimit,
              crack: sensorArgs.crack,
              breakAt: sensorArgs.breakAt) ==
          null);
  final bShort = Bound16.fromVertices(paneRest.sublist(0, 48));
  check(
      'bound16: a different vertex count measures nothing',
      measureBound16(bRest, bShort,
              volumeTrip: sensorArgs.volumeTrip,
              volumeLimit: sensorArgs.volumeLimit,
              crack: sensorArgs.crack,
              breakAt: sensorArgs.breakAt) ==
          null);
  final bRest2 = Bound16.fromVertices(paneRest);
  final still = measureBound16(bRest, bRest2,
      volumeTrip: sensorArgs.volumeTrip,
      volumeLimit: sensorArgs.volumeLimit,
      crack: sensorArgs.crack,
      breakAt: sensorArgs.breakAt);
  check('bound16: an untouched copy of the pane measures zero strain', still != null && still.strain == 0,
      '${still?.strain}');
  final bendBound = Bound16.fromVertices([
    for (final v in paneRest) [v[0], v[1], v[2] - 0.004 * math.sin(v[0] * 3.0)]
  ]);
  final bent = measureBound16(bRest, bendBound,
      volumeTrip: sensorArgs.volumeTrip,
      volumeLimit: sensorArgs.volumeLimit,
      crack: sensorArgs.crack,
      breakAt: sensorArgs.breakAt);
  final bentFloat = measureCell([
    for (final v in paneRest) [for (final c in v) f32(c)]
  ], [
    for (final v in paneRest) [f32(v[0]), f32(v[1]), f32(v[2] - 0.004 * math.sin(v[0] * 3.0))]
  ],
      volumeTrip: sensorArgs.volumeTrip,
      volumeLimit: sensorArgs.volumeLimit,
      crack: sensorArgs.crack,
      breakAt: sensorArgs.breakAt);
  check(
      'bound16: quantizing moves the strain by less than 2 percent of the crack value',
      bent != null && (bent.strain - bentFloat.strain).abs() < 0.02 * sensorArgs.crack,
      '${bent?.strain} vs ${bentFloat.strain}');
  final steps = DamageSteps(3);
  final maxima = [10.0, 10.0, 10.0];
  final s1 = steps.update([8.5, 5.0, 0.0], maxima);
  check(
      'damage steps: 0.85 reports 80 and 0.5 reports 40 once, nothing for 0',
      s1.length == 2 && s1[0].part == 0 && s1[0].level == 80 && s1[1].part == 1 && s1[1].level == 40,
      s1.map((e) => '${e.part}:${e.level}').join(' '));
  check('damage steps: a rise inside the same step reports nothing', steps.update([9.5, 5.9, 0.0], maxima).isEmpty);
  final s3 = steps.update([13.0, 6.0, 2.0], maxima);
  check(
      'damage steps: past the maximum reports 100, a ratio of 0.6 reports 60, 0.2 reports 20',
      s3.length == 3 &&
          s3[0].part == 0 &&
          s3[0].level == 100 &&
          s3[1].part == 1 &&
          s3[1].level == 60 &&
          s3[2].part == 2 &&
          s3[2].level == 20,
      s3.map((e) => '${e.part}:${e.level}').join(' '));
  check('part health is (1 - clamped damage over max) times max',
      partHealth(25, 100) == 75 && partHealth(150, 100) == 0 && partHealth(-5, 100) == 100);
  check('body health is 1000 (1 - level), clamped',
      bodyHealth(0.25) == 750 && bodyHealth(1.5) == 0 && bodyHealth(-0.5) == 1000);
  check('body damage fraction takes the override when larger',
      (bodyDamageFraction(0.25) - 0.25).abs() < 1e-6 && bodyDamageFraction(0.25, override: 0.5) == 0.5);
  final eh = [
    engineHealth([const TrackedPart(30, 100, 80)]),
    engineHealth([const TrackedPart(60, 100, 50)]),
    engineHealth([const TrackedPart(100, 100, 20)]),
  ];
  check('engine health: 1000 (1 - b / a) below the dead level, 0 up to a / (1 - a), then down',
      (eh[0] - 625).abs() < 1e-3 && eh[1] == 0 && (eh[2] + 3000).abs() < 1e-3, '$eh');
  const ep = [TrackedPart(30, 100, 80)];
  check(
      'engine condition: 0 to 1000, it can skip the dead level, the override caps it',
      (engineCondition(ep) - 625).abs() < 1e-3 &&
          (engineCondition(ep, useDeadLevel: false) - 700).abs() < 1e-3 &&
          engineCondition(ep, override: 0.5) == 500 &&
          engineCondition(const [TrackedPart(0, 100)]) == 0);
  final wf = [
    wheelDamageFraction(const [WheelCondition(0.2, 0, 1000)]),
    wheelDamageFraction(const [WheelCondition(0.2, 600, 1000)]),
    wheelDamageFraction(const [WheelCondition(0.9, 600, 1000, counts: false)], flagOnly: true),
    wheelDamageFraction(const []),
  ];
  check('wheel damage fraction: the larger of the largest bent and 1 - 0.001 x the lowest suspension health',
      (wf[0] - 0.2).abs() < 1e-6 && (wf[1] - 0.6).abs() < 1e-6 && wf[2] == 0 && wf[3] == 0, '$wf');
  check(
      'source amount: rate x dt, fraction x max, modifiers only on a non negative amount',
      sourceAmount(30, 100, 0.5, rate: true) == 15 &&
          sourceAmount(0.25, 200, 1, fraction: true) == 50 &&
          sourceAmount(10, 100, 1, runModifiers: true, modifiers: [(a) => a * 2]) == 20 &&
          sourceAmount(-10, 100, 1, runModifiers: true, modifiers: [(a) => a * 2]) == -10);
  check(
      'source amount: zero, rejected and blocked positive amounts store nothing, a blocked heal still lands',
      sourceAmount(0, 100, 1) == null &&
          sourceAmount(5, 100, 1, rejected: true) == null &&
          sourceAmount(5, 100, 1, maxState: 1, blockBits: 2) == null &&
          sourceAmount(5, 100, 1, maxState: 1, blockBits: 4) == 5 &&
          sourceAmount(-5, 100, 1, maxState: 1, blockBits: 2) == -5);
  const tyres = TyreTunables(enabled: true);
  final off = tyreEvent(0, 1200, Mwc(7));
  final p1 = tyreEvent(50, 150, Mwc(7), t: tyres);
  final b1 = tyreEvent(150, 1000, Mwc(7), t: tyres);
  final up = tyreEvent(50, 150, Mwc(7), t: tyres, upgrade: true);
  check(
      'tyre event: off by default; puncture at 100 draws a leak rate in 1..2; burst at 1000 draws none',
      !off.punctured &&
          !off.burst &&
          off.leakRate == null &&
          p1.punctured &&
          !p1.burst &&
          p1.leakRate! >= 1 &&
          p1.leakRate! <= 2 &&
          b1.burst &&
          !b1.punctured &&
          b1.leakRate == null &&
          up.punctured &&
          up.burst &&
          up.value == 1000);
  final d = tyreDeflate(1, 1.5, 0.1);
  check('tyre deflation: h + dt x -(0.5 h + r), stops at 0',
      (d - 0.8).abs() < 1e-6 && tyreDeflate(0.1, 2, 1) == 0 && tyreDeflate(1, 0, 1) == 1, '$d');
  check(
      'engine health thresholds: cooling halves below 400, the effect ramps from 200 to 0',
      (engineCoolingFactor(399) - 0.1).abs() < 1e-7 &&
          (engineCoolingFactor(400) - 0.2).abs() < 1e-7 &&
          engineCoolingFactor(1000, flag: true) == 0 &&
          engineEffectStrength(100) == 1 &&
          engineEffectStrength(100, flag: true) == 0.5 &&
          engineEffectStrength(300, flag: true) == 0 &&
          engineAudioDamaged(399) &&
          !engineAudioDamaged(400));
  final loose = Soft(cage, p), kg = loose.invMass.fold(0.0, (sum, w) => sum + 1 / w);
  check('the nodes share the handling mass', (kg - 1500).abs() < 1e-6);
  final spin = Float64List(cage.nodeCount * 3);
  for (var i = 0; i < cage.nodeCount; i++) {
    spin[i * 3] = 3 - 0.4 * loose.x[i * 3 + 1];
    spin[i * 3 + 1] = 12 + 0.4 * loose.x[i * 3];
  }
  final m0 = loose.motion(spin);
  for (var i = 0; i < 20; i++) {
    loose.glide(spin, 1 / 120, 12);
  }
  final m1 = loose.motion(spin);
  double apart(List<double> q, List<double> w) => [for (var k = 0; k < 3; k++) (q[k] - w[k]).abs()].reduce(math.max);
  check('a free car keeps its speed and spin', apart(m0.velocity, m1.velocity) < 1e-6 && apart(m0.spin, m1.spin) < 0.01,
      'spin ${m0.spin[2].toStringAsFixed(4)} to ${m1.spin[2].toStringAsFixed(4)} rad/s');
  final bend = Fold([0, 1, 2, 3, 4, 5], 1.5, 0.02, 2e-11, const Yield(0, 1, 0));
  final sheet = Float64List.fromList([0, -1, 0, 1, -1.1, 0, 0, 0, 0.1, 1, 0.1, 0.12, 0.1, 1, 0, 0.9, 1.2, 0.05]);
  final angle0 = bend.measure(sheet);
  final slope = Float64List(18);
  for (var i = 0; i < 18; i++) {
    final up = Float64List.fromList(sheet)..[i] += 1e-6, down = Float64List.fromList(sheet)..[i] -= 1e-6;
    slope[i] = (bend.measure(up) - bend.measure(down)) / 2e-6;
  }
  final board = Soft(Cage.box([0, 0, 0], [1, 1, 1], 1, 1, 1)..lumpMass(80), p);
  board.x.setRange(0, 18, sheet);
  bend.solve(board, 0);
  var along = 0.0, own = 0.0, step = 0.0;
  for (var i = 0; i < 18; i++) {
    final d = board.x[i] - sheet[i];
    along += d * slope[i];
    own += slope[i] * slope[i];
    step += d * d;
  }
  check(
      'fold: a stiff solve moves along the slope of the measure and closes the gap',
      along * along / (own * step) > 0.98 && (bend.measure(board.x) / angle0).abs() < 0.2,
      'cosine ${math.sqrt(along * along / (own * step)).toStringAsFixed(4)}, ${angle0.toStringAsFixed(4)} to ${bend.measure(board.x).toStringAsFixed(4)}');
}

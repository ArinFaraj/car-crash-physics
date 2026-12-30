import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:car_crash_physics/car_crash_physics.dart';
import 'package:car_crash_physics/damage.dart' as dmg;
import 'package:car_crash_physics/io.dart';

const _step = 1 / 120, _seconds = 2.5;
const _speeds = [10.0, 20.0, 30.0, 40.0, 50.0, 60.0, 80.0, 100.0, 130.0, 160.0, 200.0];

/// Runs every car through every crash at many speeds and names what breaks the laws of physics or looks wrong:
/// dart run tool/sweep.dart [cars] [tests] [speeds in km/h]
Future<void> main(List<String> args) async {
  final speeds = args.map(double.tryParse).nonNulls.toList();
  final known = [...CrashLot.tests, ...CrashLot.stunts.keys];
  final tests = args.where(known.contains).toList();
  final models = args.where((a) => double.tryParse(a) == null && !known.contains(a)).toList();
  final jobs = [
    for (final test in tests.isEmpty ? known : tests)
      for (final model in models.isEmpty ? loadCarData().registry.keys : models)
        for (final kmh in speeds.isEmpty ? _speeds : speeds) (model, test, kmh)
  ];
  final workers = math.max(1, Platform.numberOfProcessors - 2);
  final wrong =
      (await Future.wait([for (var i = 0; i < workers; i++) _share(jobs, i, workers)])).fold(0, (a, b) => a + b);
  stdout.writeln('${jobs.length} crashes, $wrong with trouble');
  exitCode = wrong == 0 ? 0 : 1;
}

Future<int> _share(List<(String, String, double)> jobs, int first, int every) => Isolate.run(() {
      final data = loadCarData(), damage = loadDamageData();
      var wrong = 0;
      for (var i = first; i < jobs.length; i += every) {
        final (model, test, kmh) = jobs[i];
        final found = troubles(data, damage, model, test, kmh);
        if (found.isEmpty) continue;
        wrong++;
        stdout.writeln('$model\t$test\t${kmh.round()}\t${found.join(', ')}');
      }
      return wrong;
    });

/// What went wrong in one crash, empty for a good one.
List<String> troubles(CarData data, DamageData damage, String model, String test, double kmh) {
  final lot = CrashLot();
  Wreck fresh() => Wreck(Car(data.car(model)!)..settle(1), damage, lot.solids);
  final car = fresh(), parked = fresh()..parked = true;
  lot.park(parked.car);
  lot.start(car.car, test, kmh, parked: parked.car);
  final all = [car, if (test.startsWith('car') || test == 'head on' || test == 'jump') parked];
  final fair = kmh <= 100, tumbles = test == 'roll' || test == 'drop' || CrashLot.stunts.containsKey(test);
  double energy() => all.fold(0.0, (sum, w) => sum + w.energy + w.car.spec.mass * g * w.car.pos.z);

  final start = energy(), pace = car.car.vel.len, set = <dmg.Panel, Float64List>{};
  final stuck = <LooseBody, double>{};
  var most = 1.0, sunk = 0.0, up = 0.0, thrown = 0.0, creep = 0.0, awake = 0.0, wedged = 0.0;
  for (var i = 0; i < _seconds / _step; i++) {
    Wreck.stepAll(all, _step, props: lot.props);
    most = math.max(most, energy() / start);
    if (!most.isFinite || car.panels.any((p) => p.soft.x.any((v) => !v.isFinite))) return ['numbers blew up'];
    up = math.max(up, car.car.vel.z);
    if (car.awake) awake += _step;
    if (car.tyreOverlap > 0.03) wedged += _step;
    for (final part in car.fallen) {
      thrown = math.max(thrown, part.vel.len);
    }
    if (i % 6 == 0) {
      sunk = math.max(sunk, _sunk(car, lot.solids));
      for (final part in [...car.fallen, ...car.loose]) {
        if (!part.resting && all.any((w) => _within(part, w) > 0.1)) stuck[part] = (stuck[part] ?? 0) + 6 * _step;
      }
    }
    for (final p in car.panels) {
      if (car.awake || p.state != dmg.PanelState.soft) {
        set.remove(p);
      } else {
        creep = math.max(creep, _change(set[p] ??= Float64List.fromList(p.soft.x), p.soft.x));
      }
    }
  }
  String cm(double m) => '${(m * 100).round()} cm';
  return [
    if (most > 1.02) 'energy grew to ${(most * 100).round()} %',
    if (sunk > (fair ? 0.1 : 0.25)) 'metal ${cm(sunk)} inside a wall',
    if (!tumbles && up > (fair ? 3 : 5)) 'car thrown up at ${up.toStringAsFixed(1)} m/s',
    if (thrown > pace * 1.3 + 8) 'part thrown at ${thrown.round()} m/s',
    if (creep > (fair ? 0.05 : 0.15)) 'part still bends ${cm(creep)} after the crash',
    if (fair && _insideOut(car) > 2) '${_insideOut(car)} cells inside out',
    if (!tumbles && car.car.forward.z.abs() > 0.5)
      'car stands at ${(math.asin(car.car.forward.z.abs()) / deg).round()} degrees',
    for (final MapEntry(key: part, value: long) in stuck.entries)
      if (long > 1) '${part.name} inside a car for ${long.toStringAsFixed(1)} s',
    if (awake > 2) 'awake for ${awake.toStringAsFixed(1)} s',
    if (wedged > 1.5) 'part in a tyre for ${wedged.toStringAsFixed(1)} s',
  ];
}

double _within(LooseBody part, Wreck w) {
  var deep = 0.0;
  for (var i = 0; i < part.points.length; i++) {
    deep = math.max(deep, -(w.surface(part.at(i), 1)?.gap ?? 0));
  }
  return deep;
}

double _sunk(Wreck w, List<Solid> solids) {
  final shell = w.shell;
  var deep = 0.0;
  for (var i = 0; i < shell.length; i += 9) {
    final p = w.car.pos + w.car.rot.rotate(V3(shell[i], shell[i + 1], shell[i + 2]) - w.car.com);
    for (final s in solids) {
      if (s is! Road && s.near(p, 0)) deep = math.max(deep, -s.face(p).distance(p));
    }
  }
  return deep;
}

double _change(Float64List was, Float64List now) {
  final back = Float64List(was.length);
  dmg.fitToRest(was, now, List.filled(was.length ~/ 3, 1)).undo(now, back);
  var most = 0.0;
  for (var i = 0; i < was.length; i += 3) {
    most = math.max(most, V3(back[i] - was[i], back[i + 1] - was[i + 1], back[i + 2] - was[i + 2]).len);
  }
  return most;
}

int _insideOut(Wreck w) => w.cage.rawCells.where((cell) {
      final [
        a,
        b,
        c
      ] = [for (final v in dmg.trilinearJacobian(dmg.cellCorners(cell, w.soft.x), 0.5, 0.5, 0.5)) V3(v[0], v[1], v[2])];
      return a.dot(b.cross(c)) < 0;
    }).length;

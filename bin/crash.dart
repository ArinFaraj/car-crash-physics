import 'dart:io';

import 'package:car_crash_physics/car_crash_physics.dart';
import 'package:car_crash_physics/io.dart';

const _step = 1 / 120;

/// Crash tests as a table: dart run bin/crash.dart [cars] [tests] [speeds in km/h]
void main(List<String> args) {
  final data = loadCarData(), damage = loadDamageData();
  final speeds = [for (final a in args) double.tryParse(a)].nonNulls.toList();
  final tests = [
    for (final a in args)
      if (CrashLot.tests.contains(a)) a
  ];
  final cars = [
    for (final a in args)
      if (data.registry.containsKey(a)) a
  ];
  stdout.writeln(
      'car\ttest\tkm/h\tdent m\tcrush m\tmean g\tms\trebound\tparked dent m\tdoors open\tfell off\tglass broken\tworst ms');
  for (final model in cars.isEmpty ? [data.registry.keys.first] : cars) {
    for (final test in tests.isEmpty ? CrashLot.tests : tests) {
      for (final kmh in speeds.isEmpty ? [50.0, 100.0] : speeds) {
        _run(data, damage, model, test, kmh);
      }
    }
  }
}

void _run(CarData data, DamageData damage, String model, String test, double kmh) {
  final lot = CrashLot();
  final car = Wreck(Car(data.car(model)!)..settle(1), damage, lot.solids);
  final parked = Wreck(Car(data.car(model)!)..settle(1), damage, lot.solids)..parked = true;
  lot.park(parked.car);
  lot.start(car.car, test, kmh, parked: parked.car);
  final clock = Stopwatch()..start();
  var worst = 0, stop = 0.0, crush = 0.0, back = 0.0;
  final way = car.car.vel.norm;
  for (var i = 0; i < 4 / _step; i++) {
    clock.reset();
    Wreck.stepAll([car, parked], _step);
    if (clock.elapsedMicroseconds > worst) worst = clock.elapsedMicroseconds;
    final pace = car.car.vel.dot(way);
    if (car.peakImpulse > 0 && pace > 0 && back == 0) {
      stop += _step;
      crush += pace * _step;
    }
    if (-pace > back) back = -pace;
  }
  stdout.writeln([
    model,
    test,
    kmh.round(),
    car.maxDent.toStringAsFixed(2),
    crush.toStringAsFixed(2),
    (kmh / 3.6 / (stop + 1e-9) / 9.81).toStringAsFixed(0),
    (stop * 1000).round(),
    (back * 3.6 / kmh).toStringAsFixed(2),
    parked.maxDent.toStringAsFixed(2),
    [
      for (final d in car.doors)
        if (!d.hinge.latched) d.name
    ].join(' '),
    [
      for (final l in car.fallen) l.name,
      for (final h in car.hubs)
        if (h.detached) h.hub.name
    ].join(' '),
    [
      for (final g in car.glass.windows)
        if (g.state != 'intact') g.name
    ].join(' '),
    (worst / 1000).toStringAsFixed(1),
  ].join('\t'));
}

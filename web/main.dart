import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:car_crash_physics/car_crash_physics.dart';
import 'package:car_crash_physics/damage.dart' show SkinMesh;

late CarData data;
Car? car;
PlayerDriver driver = PlayerDriver();
final ChaseCamera cam = ChaseCamera();
double camLook = 0;
double accumulator = 0;
DamageData? wreckData;
CrashLot lot = CrashLot();
Wreck? wreck, parked;
double hitImpulse = 0;
_Shown? _shown, _parkedShown;

// Physics runs in fixed steps, so a frame falls between two of them. It shows the blend of both.
class _Shown {
  final Car car;
  final V3 _pos;
  final Quat _rot;
  final List<double> _lift;
  V3 pos;
  Quat rot;
  List<double> lift;

  _Shown(this.car)
      : _pos = car.pos,
        _rot = car.rot,
        _lift = [for (final w in car.wheels) w.compression],
        pos = car.pos,
        rot = car.rot,
        lift = const [];

  void blend(double t) {
    final q = car.rot, s = _rot.w * q.w + _rot.x * q.x + _rot.y * q.y + _rot.z * q.z < 0 ? -1.0 : 1.0;
    pos = _pos + (car.pos - _pos) * t;
    rot = Quat(lerp(_rot.w * s, q.w, t), lerp(_rot.x * s, q.x, t), lerp(_rot.y * s, q.y, t), lerp(_rot.z * s, q.z, t))
        .normalized;
    lift = [for (final (i, w) in car.wheels.indexed) lerp(_lift[i], w.compression, t) - w.compression];
  }
}

void main() {
  globalContext.setProperty('simInit'.toJS, _init.toJS);
  globalContext.setProperty('simSelect'.toJS, _select.toJS);
  globalContext.setProperty('simStep'.toJS, _step.toJS);
  globalContext.setProperty('simPad'.toJS, _pad.toJS);
  globalContext.setProperty('simSet'.toJS, _set.toJS);
  globalContext.setProperty('simTuning'.toJS, _tuning.toJS);
  globalContext.setProperty('simSpec'.toJS, _spec.toJS);
  globalContext.setProperty('simCam'.toJS, _cam.toJS);
  globalContext.setProperty('simLot'.toJS, _lot.toJS);
  globalContext.setProperty('simTest'.toJS, _test.toJS);
  globalContext.setProperty('simRepair'.toJS, _repair.toJS);
  globalContext.setProperty('simCage'.toJS, _cage.toJS);
  globalContext.setProperty('simNodes'.toJS, _nodes.toJS);
  globalContext.setProperty('simCover'.toJS, _cover.toJS);
  globalContext.setProperty('simBind'.toJS, _bind.toJS);
  globalContext.setProperty('simSkin'.toJS, _skin.toJS);
  globalContext.setProperty('simGlaze'.toJS, _glaze.toJS);
  globalContext.setProperty('simPanes'.toJS, _paneNames.toJS);
  globalContext.setProperty('simShards'.toJS, _shards.toJS);
  globalContext.setProperty('simPieces'.toJS, _pieces.toJS);
  final ready = globalContext.getProperty<JSFunction?>('simReady'.toJS);
  ready?.callAsFunction();
}

String _init() {
  final src = globalContext.getProperty<JSObject>('CAR_DATA'.toJS);
  final files = <String, String>{};
  for (final f in CarData.files) {
    final v = src.getProperty<JSString?>(f.toJS);
    if (v != null) files[f] = v.toDart;
  }
  data = CarData.fromSources(files);
  final list = <Map<String, Object>>[];
  for (final t in data.targets) {
    if (t.cls == 'motorcycle') continue;
    if (data.car(t.model) == null) continue;
    list.add({'model': t.model, 'cls': t.cls});
  }
  return jsonEncode(list);
}

bool _select(String model) {
  final spec = data.car(model);
  if (spec == null) return false;
  car = Car(spec)..settle(1);
  driver = PlayerDriver(spec.cls == 'commercial' || spec.cls == 'industrial' ? SteerParams.truck : SteerParams.car);
  accumulator = 0;
  cam.reset();
  _repair();
  return true;
}

String _lot() {
  final src = globalContext.getProperty<JSObject>('DAMAGE_DATA'.toJS);
  wreckData = DamageData({
    for (final f in DamageData.files)
      if (src.getProperty<JSString?>(f.toJS) case final text?) f: text.toDart,
  });
  return jsonEncode({
    'tests': CrashLot.tests,
    'solids': [
      for (final s in lot.solids)
        switch (s) {
          BoxSolid() => {'at': _list(s.centre), 'half': _list(s.half), 'yaw': s.yaw},
          PoleSolid() => {
              'at': [s.x, s.y, s.height / 2],
              'radius': s.radius,
              'height': s.height
            },
          _ => const <String, Object>{},
        }
    ],
  });
}

List<double> _list(V3 v) => [v.x, v.y, v.z];

void _repair() {
  final c = car, d = wreckData;
  wreck = c == null || d == null ? null : Wreck(c, d, lot.solids);
  if (c != null && d != null) {
    final other = Car(c.spec)..settle(1);
    lot.park(other);
    parked = Wreck(other, d, lot.solids)..parked = true;
  }
  _dress();
  hitImpulse = 0;
}

Wreck? _which(double i) => i == 0 ? wreck : parked;

void _test(String name, double kmh) {
  final c = car;
  if (c == null || !_select(c.spec.model)) return;
  lot.start(car!, name, kmh, parked: parked?.car);
}

String _cage(double which) {
  final w = _which(which);
  if (w == null) return '{}';
  return jsonEncode({
    'rest': w.cage.rest,
    'cells': w.cage.cells,
    'real': w.realCage,
    'engine': [
      if (w.info.engineBone case final e?) ...[e, _list(Wreck.engineHalf)]
    ],
    'boxMin': w.info.boxMin,
    'boxMax': w.info.boxMax,
    'groundZ': w.car.spec.wheels.map((x) => x.pos.z - x.radius).reduce(math.min),
    'com': _list(w.car.com),
    'windows': [for (final g in w.glass.windows) g.name],
    'doors': [for (final d in w.doors) d.name],
  });
}

JSFloat32Array _nodes(double which) {
  final w = _which(which);
  return Float32List.fromList(w == null ? const [] : w.soft.x).toJS;
}

final Map<String, (SkinMesh, Map<String, int>)> _metal = {};

// The page sees y up and -z ahead.
Float64List _fromView(Float32List p) {
  final out = Float64List(p.length);
  for (var i = 0; i < p.length; i += 3) {
    out[i] = p[i];
    out[i + 1] = -p[i + 2];
    out[i + 2] = p[i + 1];
  }
  return out;
}

int _cover(String model, String parts, JSFloat32Array at, JSFloat32Array normals, JSUint32Array triangles,
    JSUint8Array partOf, double spacing) {
  final names = (jsonDecode(parts) as Map).cast<String, int>();
  final mesh =
      SkinMesh.cover(_fromView(at.toDart), _fromView(normals.toDart), triangles.toDart, partOf.toDart, spacing);
  _metal[model] = (mesh, names);
  if (car?.spec.model == model) _dress();
  return mesh.count;
}

JSFloat32Array _bind(String model, JSFloat32Array at, JSUint8Array partOf, double far, JSUint8Array whole) =>
    _metal[model]!.$1.bind(_fromView(at.toDart), partOf.toDart, far, {...whole.toDart}).toJS;

void _dress() {
  final glass = _glass[car?.spec.model];
  if (glass != null) {
    wreck?.glaze(glass);
    parked?.glaze(glass);
  }
  final metal = _metal[car?.spec.model];
  if (metal == null) return;
  wreck?.dress(metal.$1, metal.$2);
  parked?.dress(metal.$1, metal.$2);
}

final Map<String, List<Pane>> _glass = {};

void _glaze(String model, String window, JSFloat32Array at, JSUint32Array triangles) =>
    (_glass[model] ??= []).add(Pane(window, _fromView(at.toDart), triangles.toDart));

GlassPane? _paneOf(double which, double pane) => _which(which)?.glazing?.panes[pane.toInt()];

JSArray<JSString> _paneNames(double which) =>
    [for (final p in _which(which)?.glazing?.panes ?? const <GlassPane>[]) p.pane.window.toJS].toJS;

JSFloat32Array? _pieces(double which, double pane) => _paneOf(which, pane)?.table.toJS;

// Each piece is a fan around its middle with a wall on every edge. The second number of [piece] is how far a point is
// from the crack, -1 on a wall, the third how well the crack shows.
JSObject _shards(double which, double pane) {
  final p = _paneOf(which, pane)!, at = <double>[], normals = <double>[], piece = <double>[];
  void put(int i, V3 v, V3 n, double crack, double shows) {
    at.addAll(v.xyz);
    normals.addAll(n.xyz);
    piece.addAll([i.toDouble(), crack, shows]);
  }

  const thick = 0.0022, gap = 0.0002;
  for (final (i, s) in p.shards.indexed) {
    final n = s.corners.length, middle = p.pane.at(s.middle), up = p.pane.normalAt(s.middle);
    final corner = [for (final c in s.corners) p.pane.at(c)], normal = [for (final c in s.corners) p.pane.normalAt(c)];
    for (var k = 0; k < n; k++) {
      final j = (k + 1) % n, along = (corner[j] - corner[k]).norm, d = middle - corner[k];
      final far = (d - along * d.dot(along)).len, rim = s.edges[k] == Shard.frame, shows = s.edges[k];
      put(i, middle, up, rim ? 1 : far, shows);
      put(i, corner[k], normal[k], rim ? 1 : 0, shows);
      put(i, corner[j], normal[j], rim ? 1 : 0, shows);
      if (rim) continue;
      final out = along.cross(up), a = corner[k] - out * gap, b = corner[j] - out * gap;
      final (c, e) = (a - normal[k] * (2 * thick), b - normal[j] * (2 * thick));
      for (final v in [a, c, b, b, c, e]) {
        put(i, v, out, -1, shows);
      }
    }
  }
  return JSObject()
    ..setProperty('position'.toJS, Float32List.fromList(at).toJS)
    ..setProperty('normal'.toJS, Float32List.fromList(normals).toJS)
    ..setProperty('piece'.toJS, Float32List.fromList(piece).toJS);
}

JSFloat32Array? _skin(double which) => _which(which)?.skin?.table.toJS;

Map<String, Object> _wreckState(Wreck w) {
  final out = {
    'revision': w.revision,
    'metal': w.skin?.revision ?? 0,
    'dent': w.maxDent,
    'impulse': identical(w, wreck) ? hitImpulse : w.impulse,
    'hitSpeed': w.peakHitSpeed,
    'hitPoint': _list(w.hitPoint),
    'hitNormal': _list(w.hitNormal),
    'contacts': w.contactCount,
    'body': w.bodyHealth,
    'engine': w.engine?.damage ?? 0,
    'doors': [for (final d in w.doors) d.hinge.angle],
    'glass': [for (final g in w.glass.windows) g.state],
    'panes': [
      for (final p in w.glazing?.panes ?? const <GlassPane>[]) [p.version, p.revision]
    ],
    'falls': [
      for (final f in w.glazing?.falls ?? const <GlassFall>[])
        [..._list(f.at), ..._list(f.vel), ..._list(f.out), f.area, if (f.laminated) 1 else 0]
    ],
    'parts': {for (final p in w.parts) p.name: p.damage},
  };
  if (identical(w, wreck)) hitImpulse = 0;
  return out;
}

void _cam(double look, double view, bool extras) {
  camLook = look;
  cam.view = view.round().clamp(0, 2);
  cam.extras = extras;
}

String _pad(double lx, double ly, double lt, double rt) {
  final (x, y) = Pad.stick(lx, ly);
  return jsonEncode({'stick': x, 'stickY': y, 'gas': Pad.trigger(rt), 'brake': Pad.trigger(lt)});
}

void _set(String key, double value) {
  Tuning.set(key, value);
}

String _tuning() => jsonEncode([
      for (final a in Tuning.all) {'key': a.key, 'value': Tuning.v(a.key), 'note': a.note}
    ]);

String _spec(double which) {
  final c = which == 0 ? car : parked?.car;
  if (c == null) return '{}';
  final s = c.spec;
  final t = data.targets.firstWhere((x) => x.model == s.model);
  return jsonEncode({
    'model': s.model,
    'cls': s.cls,
    'mass': s.mass,
    'torque': s.peakTorque,
    'redline': s.curve.maxRpm,
    'gears': s.ratios.length,
    'finalDrive': s.finalDrive,
    'lock': s.steerLockDeg,
    'peakMu': s.roadPeakF,
    'slideMu': s.roadSlideF,
    'driveFront': s.driveBiasFront,
    'box': [s.box.x, s.box.y, s.box.z],
    'wheels': [
      for (final w in s.wheels) [w.pos.x, w.pos.y, w.radius]
    ],
    'target': {
      'top': t.topSpeed,
      'z60': t.zeroSixty,
      's60': t.sixtyZero,
      'turn': t.turnRadius,
      'lat': t.latG,
    },
  });
}

bool _bends = false, _parkedBends = false, _odd = false;

// While both cars bend they take turns, one a frame.
void _moveSkins() {
  final turns = _bends && _parkedBends;
  _odd = !_odd;
  if (!turns || _odd) _bends = wreck?.moveSkin() ?? false;
  if (!turns || !_odd) _parkedBends = parked?.moveSkin() ?? false;
}

String _step(double stick, double stickY, double gas, double brake, bool handbrake, double frameDt, bool assist) {
  final c = car;
  if (c == null) return '{}';
  const h = 1 / 120;
  final dt = math.min(frameDt, 1 / 30);
  accumulator += dt;
  driver.steerAssistEnabled = assist;
  driver.apply(c, stick: stick, stickY: stickY, gas: gas, brake: brake, handbrake: handbrake, dt: dt);
  while (accumulator >= h) {
    if (accumulator < 2 * h) {
      _shown = _Shown(c);
      _parkedShown = parked == null ? null : _Shown(parked!.car);
    }
    if (wreck case final w?) {
      Wreck.stepAll([w, if (parked case final p?) p], h);
      hitImpulse = math.max(hitImpulse, w.impulse);
    } else {
      c.step(h);
    }
    accumulator -= h;
  }
  _moveSkins();
  wreck?.moveGlass(dt);
  parked?.moveGlass(dt);
  if (_shown?.car != c) _shown = _Shown(c);
  final now = _shown!..blend(accumulator / h);
  _parkedShown?.blend(accumulator / h);
  final f = now.rot.rotate(V3.uy), r = now.rot.rotate(V3.ux);
  final heading = math.atan2(f.x, f.y);
  cam.update(
    dt: math.min(frameDt, 0.1),
    pos: now.pos,
    carYaw: heading,
    vel: c.vel,
    forwardSpeed: c.speed,
    halfLength: c.spec.box.y / 2,
    height: c.spec.box.z,
    groundZ: 0,
    look: camLook,
  );
  return jsonEncode({
    'cam': {
      'eye': [cam.eye.x, cam.eye.y, cam.eye.z],
      'target': [cam.target.x, cam.target.y, cam.target.z],
      'fov': cam.fov,
      'roll': cam.roll,
      'vignette': cam.vignette,
      'boom': cam.boomLength,
      'shake': cam.shakeEnv,
    },
    ..._pose(c, wreck, now),
    if (parked case final w?) 'other': _pose(w.car, w, _parkedShown?.car == w.car ? _parkedShown : null),
    'heading': math.atan2(f.x, f.y),
    'roll': math.asin(clamp(r.z, -1, 1)),
    'pitch': math.asin(clamp(f.z, -1, 1)),
    'speed': c.speed,
    'gear': c.gearbox.reverse ? -1 : c.gearbox.current,
    'rpm': c.engine.rpm,
    'redline': c.spec.curve.maxRpm,
    'idle': c.spec.curve.idleRpm,
    'latG': c.lastAccel.dot(r) / g,
    'longG': c.lastAccel.dot(f) / g,
    'steer': c.input.steer,
    'throttle': c.input.throttle,
    'brake': c.input.brake,
    'yawRate': c.angVel.z,
  });
}

Map<String, Object> _drift(String name, PartDrift d, bool fallen) => {
      'name': name,
      'from': _list(d.from),
      'to': _list(d.to),
      'turn': [d.turn.w, d.turn.x, d.turn.y, d.turn.z],
      'fallen': fallen,
    };

Map<String, Object> _pose(Car c, Wreck? w, [_Shown? s]) => {
      if (w != null) 'wreck': _wreckState(w),
      'rot': [(s?.rot ?? c.rot).w, (s?.rot ?? c.rot).x, (s?.rot ?? c.rot).y, (s?.rot ?? c.rot).z],
      'x': (s?.pos ?? c.pos).x,
      'y': (s?.pos ?? c.pos).y,
      'z': (s?.pos ?? c.pos).z,
      'wheels': [
        for (final (i, q) in c.wheels.indexed)
          {
            'hub': _list((w?.wheelCentre(i) ?? c.com + q.mount + V3.uz * q.compression) + V3.uz * (s?.lift[i] ?? 0)),
            'spin': q.spin,
            'fz': q.fz,
            'slip': q.last.slipRatio,
            'slipLat': q.last.slipLat,
            'x': q.last.x,
            'xp': q.last.xp,
            'mu': q.last.mu,
            'steer': q.steerAngle,
            'contact': q.contact,
            'comp': q.compression,
            'gone': q.gone,
            'camber': w?.hubs[i].camber ?? 0,
          }
      ],
      'panels': [
        if (w?.engineDrift case final d?) _drift('engine', d, false),
        for (final (name, d) in w?.hanging ?? const <(String, PartDrift)>[]) _drift(name, d, false),
        for (final l in w?.fallen ?? const <LoosePanel>[])
          _drift(l.name, w?.panels.any((p) => p.name == l.name) ?? false ? l.flown : l.placed, true),
      ],
      'loose': [
        for (final l in w?.loose ?? const <LooseWheel>[])
          {'index': l.index, 'at': _list(l.pos), 'heading': l.heading, 'lean': l.lean, 'turned': l.turned}
      ],
    };

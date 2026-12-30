import 'dart:math' as math;
import 'dart:typed_data';

import '../damage/damage.dart' as dmg;

import '../drive/tuning.dart';
import '../drive/car.dart';
import 'car_shape.dart';
import 'crash.dart';
import '../drive/data.dart';
import 'glazing.dart';
import 'loose_body.dart';
import 'pane.dart';
import 'small_part.dart';
import 'solids.dart';
import 'tyre_disc.dart';
import '../drive/vec.dart';

class Pose {
  final V3 pos;
  final Quat rot;
  const Pose(this.pos, this.rot);
}

class _FixedSolid extends dmg.Obstacle {
  final Solid solid;
  final V3? normal;
  final Wreck wreck;
  final bool cut;
  double friction;
  _FixedSolid(this.solid, this.normal, this.wreck, this.friction, {this.cut = true});

  @override
  dmg.Plane? planeFor(double x, double y, double z, double margin) {
    final pose = wreck._from;
    final off = pose.rot.rotate(V3(x, y, z) - wreck.car.com);
    final along = normal;
    final f = along == null ? solid.face(pose.pos + off) : solid.faceAlong(along, pose.pos + off);
    if (f == null) return null;
    final n = pose.rot.unrotate(f.normal);
    final lift = cut ? wreck._lift(solid, f.normal, z) : 0.0;
    final d = f.distance(pose.pos + off) + lift;
    if (d >= margin || d < -Wreck._deepestWall && !solid.round) return null;
    return dmg.Plane(n.x, n.y, n.z, f.offset - f.normal.dot(pose.pos) + n.dot(wreck.car.com) - lift, friction);
  }
}

class _HardSide extends dmg.Obstacle {
  final Solid solid;
  final List<(double, dmg.ContactPoint, dmg.Plane, List<double>)> spots;
  _HardSide(this.solid, this.spots);

  @override
  dmg.Plane? planeFor(double x, double y, double z, double margin) => null;

  @override
  Iterable<(dmg.ContactPoint, dmg.Plane, List<double>)> corners(double margin) sync* {
    for (final (gap, cp, plane, at) in spots) {
      if (gap < margin) yield (cp, plane, at);
    }
  }
}

// A part that hangs loose rests on the tyres of its own car.
class _OwnTyre extends dmg.Obstacle {
  final V3 centre, along, axle;
  final double radius, half, friction;
  _OwnTyre(this.centre, this.along, this.axle, this.radius, this.half, this.friction);

  double depth(V3 p) {
    final d = p - centre, out = d.dot(axle);
    return math.min(radius - (d - axle * out).len, half - out.abs());
  }

  @override
  dmg.Plane? planeFor(double x, double y, double z, double margin) {
    final d = V3(x, y, z) - centre, up = axle.cross(along);
    final out = d.dot(axle), a = d.dot(along), b = d.dot(up), rho = math.sqrt(a * a + b * b);
    if (rho < 1e-6 || out < -half) return null;
    final side = out - half, tread = rho - radius, gap = math.max(side, tread);
    if (gap > margin) return null;
    final n = side > tread ? axle : along * (a / rho) + up * (b / rho);
    return dmg.Plane(n.x, n.y, n.z, n.x * x + n.y * y + n.z * z - gap, friction);
  }
}

class _CarObstacle extends dmg.Obstacle {
  final Wreck self, other;
  final Float64List surface;
  final int side, ownSide;
  late final ShapePose _skin = other._skinNow;
  late final (V3, V3) _bounds = _skin.bounds(side);
  late final double _radius = () {
    final (lo, hi) = _bounds;
    final c = other.car.com;
    return V3(math.max(c.x - lo.x, hi.x - c.x), math.max(c.y - lo.y, hi.y - c.y), math.max(c.z - lo.z, hi.z - c.z)).len;
  }();
  late final double _friction = self.params.v('contact.friction');
  late final Quat _rest = self._from.rot.conj * other._from.rot;
  _CarObstacle(this.self, this.other, this.surface, this.side, this.ownSide);

  @override
  late final dmg.Mover mover = _mover();

  dmg.Mover _mover() {
    final frame = self._from, body = other.car.crashBody();
    List<double> own(V3 v) {
      final l = frame.rot.unrotate(v);
      return [l.x, l.y, l.z];
    }

    final columns = [
      for (final e in const [V3.ux, V3.uy, V3.uz]) own(body.invInertia(frame.rot.rotate(e)))
    ];
    final at = frame.rot.unrotate(other._from.pos - frame.pos) + self.car.com;
    return dmg.Mover(
        body.invMass,
        [
          for (var r = 0; r < 3; r++)
            for (final c in columns) c[r]
        ],
        [at.x, at.y, at.z],
        own(body.vel),
        own(body.angVel));
  }

  Quat _last = const Quat(0, 0, 0, 0), _turned = const Quat(0, 0, 0, 0);
  Quat get _turn {
    final t = mover.turn;
    if (t[3] == _last.w && t[0] == _last.x && t[1] == _last.y && t[2] == _last.z) return _turned;
    _last = Quat(t[3], t[0], t[1], t[2]);
    return _turned = _last * _rest;
  }

  late final V3 _normal = CarShape.normals[side];

  // One contact list serves both cars, so the other car's corners count too. The point that takes the push lies beside
  // the corner, so its plane starts from the gap at the corner and not from the corner itself.
  @override
  Iterable<(dmg.ContactPoint, dmg.Plane, List<double>)> corners(double margin) sync* {
    final turn = _turn, n = -CarShape.normals[ownSide];
    final centre = V3(mover.at[0], mover.at[1], mover.at[2]), own = self._skinNow;
    for (final cp in other.soft.points) {
      final l = other.soft.blend(cp, surface);
      final p = centre + turn.rotate(V3(l[0], l[1], l[2]) - other.car.com);
      final d = own.distance(ownSide, p);
      if (d == null || d >= margin || d < -Wreck._deepest) continue;
      final mine = self._pointAt(p, self.soft.x), c = self.soft.blend(mine, self.soft.x);
      final face = n.x * c[0] + n.y * c[1] + n.z * c[2] - math.max(0, d), at = p + n * (face - n.dot(p));
      yield (mine, dmg.Plane(n.x, n.y, n.z, face, _friction), [at.x, at.y, at.z]);
    }
  }

  @override
  dmg.Plane? planeFor(double x, double y, double z, double margin) {
    final m = mover, turn = _turn, far = _radius + margin;
    final ax = x - m.at[0], ay = y - m.at[1], az = z - m.at[2];
    if (ax * ax + ay * ay + az * az > far * far) return null;
    final p = turn.unrotate(V3(ax, ay, az)) + other.car.com;
    final (lo, hi) = _bounds;
    if (p.x < lo.x - margin ||
        p.x > hi.x + margin ||
        p.y < lo.y - margin ||
        p.y > hi.y + margin ||
        p.z < lo.z - margin ||
        p.z > hi.z + margin) {
      return null;
    }
    final d = _skin.distance(side, p);
    if (d == null || d >= margin || d < -Wreck._deepest) return null;
    final n = turn.rotate(_normal);
    return dmg.Plane(n.x, n.y, n.z, n.x * x + n.y * y + n.z * z - d, _friction);
  }
}

class _PanelSide extends _CarObstacle {
  _PanelSide(_CarObstacle o) : super(o.self, o.other, o.surface, o.side, o.ownSide);

  @override
  Iterable<(dmg.ContactPoint, dmg.Plane, List<double>)> corners(double margin) => const [];
}

class _Pair {
  final Wreck a, b;
  final V3 normal;
  final int sideA, sideB;
  final double friction, closing;
  const _Pair(this.a, this.b, this.normal, this.sideA, this.sideB, this.friction, this.closing);
}

class PartDoor {
  final String name;
  final dmg.Hinge hinge;
  late final dmg.DoorRule rule = dmg.DoorRule(dmg.DoorKind.values.asNameMap()[name] ?? dmg.DoorKind.side);
  PartDoor(this.name, this.hinge);
}

class _Touch {
  final dmg.ContactPoint point;
  final V3 local, offset, vel;
  const _Touch(this.point, this.local, this.offset, this.vel);
}

class Wreck implements Bumper {
  static const _frameDt = 1 / 30;
  // Rigid again 0.4 s after the last push of a hard contact, or 0.5 s after the last one that changed the speed of a
  // node by more than 5 m/s, whichever comes first.
  // Leaning on something changes the speed of a node by less than [leanSpeed] and is no push.
  static const touchHold = 0.4, kickHold = 0.5, kickSpeed = 5.0, leanSpeed = 0.3;
  static const _pointSpacing = 0.22;
  static const _deepest = 0.2, _deepestWall = 0.45;
  static const _foldShare = 0.5;
  static const _sleepAfter = 1.0;

  final Car car;
  final List<Solid> solids;
  final dmg.Params params;
  final dmg.Cage cage;
  final bool realCage;
  final dmg.CarInfo info;
  late final dmg.Soft soft;
  late final dmg.GlassSensors glass;
  late final List<dmg.Part> parts;
  late final dmg.CellStrain _strain;
  final Map<dmg.ContactPoint, List<dmg.Part>> _partsAt = {};
  late final List<dmg.ContactPoint> _middles;
  final Set<String> _apart = {};
  List<(dmg.ContactPoint, List<double>)> _panes = const [];
  late final dmg.CollisionPicker? _picker = cage.mesh == null ? null : dmg.CollisionPicker(cage.mesh!);
  late final List<PartDoor> doors;
  late final List<dmg.MountBinding> _mounts;
  late final CarShape _whole = CarShape(cage);
  late CarShape _shapeNow = _whole;
  bool _reshaped = false;
  CarShape get _shape {
    if (_reshaped) _shapeNow = _whole.without(_apart);
    _reshaped = false;
    return _shapeNow;
  }

  late ShapePose _skinNow;
  (int, int) _skinOf = (-1, 0);
  static const _keepFor = 4;
  final Map<Wreck, (int, List<int>)> _kept = {};
  late final double _reach = [
        for (var i = 0; i < cage.nodeCount; i++)
          (V3(cage.rest[i * 3], cage.rest[i * 3 + 1], cage.rest[i * 3 + 2]) - car.com).len
      ].reduce(math.max) +
      0.3;
  late final List<dmg.Wheel> hubs;
  late final List<dmg.ContactPoint> _tyres = [
    for (final m in _mounts)
      () {
        final cp = dmg.ContactPoint(cage.rawCells[m.cell], m.bytes)..bind(soft.invMass);
        _partsAt[cp] = const [];
        return cp;
      }()
  ];
  late final List<double> _hubDamage = List.filled(car.wheels.length, 0);
  late final dmg.Mwc _wheelRng = dmg.Mwc(params.v('wheel.seed').toInt());
  late final Map<String, (List<(int, double)>, List<(int, double)>)> _panels;
  final List<LooseWheel> loose = [];
  late final List<dmg.Panel> panels;
  late final List<SmallPart> small;
  final List<LoosePart> fallen = [];
  final Set<dmg.Panel> _shed = {};
  bool parked = false;
  double _still = 0;
  final Map<Object, Map<(Wreck, dmg.ContactPoint), V3>> _pushes = {};
  List<Solid> _near = const [];
  final Map<Solid, V3> _facing = {};
  late final Float64List _sway = Float64List(cage.nodeCount * 3),
      _nodeVel = Float64List(cage.nodeCount * 3),
      _unhit = Float64List(cage.nodeCount * 3);
  List<Wreck> _others = const [];
  V3 _before = V3.zero;
  int _boxOf = -1;
  late (V3, V3) _box;
  final PlaneSolid _ground = PlaneSolid(V3.uz, 0, friction: 0.6);

  double impulse = 0, peakImpulse = 0, lastHitSpeed = 0, peakHitSpeed = 0;
  V3 hitPoint = V3.zero, hitNormal = V3.zero;
  int contactCount = 0, revision = 0, _bent = 0;
  bool _bending = false;
  double _sinceTouch = 0, _sinceKick = 0, _frame = 0;
  static const _inner = {'engine', 'roof'};
  static final double _bounce = combineRestitution(Tuning.v('bodyRestitution'), Tuning.v('bodyRestitution'));
  double _closing = 0, _hardest = 0;
  late final dmg.EngineRule? engine = info.engineBone == null ? null : dmg.EngineRule(dmg.EngineBay(info.engineBone!));
  final dmg.Misfire _misfire = dmg.Misfire();

  Pose _from = const Pose(V3.zero, Quat.identity), _to = const Pose(V3.zero, Quat.identity);

  Wreck._(this.car, this.solids, this.params, this.cage, this.realCage, this.info, dmg.DamageData data) {
    cage.lumpMass(info.mass, at: car.com.xyz);
    soft = dmg.Soft(cage, params);
    _middles = List.of(soft.points);
    glass = dmg.GlassSensors(params, cage, dmg.GlassSensors.build(cage, info));
    parts = dmg.makeParts(cage, params);
    panels = realCage ? dmg.Panel.build(data, car.spec.model, cage, params, info.mass) : const [];
    _strain = dmg.CellStrain(cage, soft.constraints);
    car.springGround = false;
    car.roads = solids.whereType<Road>().toList();
    small = [
      if (realCage)
        for (final row in data.rows('small_parts.tsv', car.spec.model)) SmallPart(row)
    ];
    double? weight(String part) => data.hingedMass(car.spec.model, part, info.mass);
    final door = dmg.HingeSpec.door.weighing(weight('door_front'));
    final rear = dmg.HingeSpec.door.weighing(weight('door_rear'));
    doors = [
      PartDoor('door_dside_f', dmg.Hinge(door, side: -1)),
      PartDoor('door_pside_f', dmg.Hinge(door, side: 1)),
      PartDoor('bonnet', dmg.Hinge(dmg.HingeSpec.bonnet.weighing(weight('bonnet')))),
      PartDoor('boot', dmg.Hinge(dmg.HingeSpec.boot.weighing(weight('boot')))),
      for (final (name, side) in const [('door_dside_r', -1.0), ('door_pside_r', 1.0)])
        if (cage.skin.any((s) => s.part == name)) PartDoor(name, dmg.Hinge(rear, side: side)),
    ];
    _mounts = [for (final w in car.wheels) dmg.bindMount(cage.rawCells, cage.rest, w.geom.pos.xyz)!];
    hubs = [
      for (final (i, w) in car.wheels.indexed)
        dmg.Wheel(
            dmg.WheelHub('wheel_$i', w.geom.pos.x, w.geom.pos.y, w.geom.pos.z, w.geom.radius, w.geom.width,
                w.geom.front, !w.geom.left),
            i.toDouble())
    ];
    final top = info.boxMax[2] * 0.6 + info.boxMin[2] * 0.4;
    final nose = info.boxMax[1], tail = info.boxMin[1];
    _panels = {
      'bonnet': (_nearestCell(V3(0, nose, top)), _nearestCell(V3(0, nose - dmg.HingeSpec.bonnet.length, top))),
      'boot': (_nearestCell(V3(0, tail, top)), _nearestCell(V3(0, tail + dmg.HingeSpec.boot.length, top))),
    };
  }

  factory Wreck(Car car, dmg.DamageData data, List<Solid> solids) {
    final spec = car.spec;
    final params = dmg.Params()..set('contact.faceSpacing', _pointSpacing);
    if (data.hasCage(spec.model)) {
      return Wreck._(car, solids, params, data.cage(spec.model), true, data.car(spec.model, mass: spec.mass), data);
    }
    final info = _boxInfo(spec, car, data.engineBone(spec.model));
    return Wreck._(car, solids, params, dmg.Cage.box(info.boxMin, info.boxMax, 5, 3, 2), false, info, data);
  }

  static dmg.CarInfo _boxInfo(CarSpec spec, Car car, List<double>? bone) {
    final h = spec.box * 0.5;
    return dmg.CarInfo(
        spec.model, spec.mass, [-h.x, -h.y, car.bellyZ], [h.x, h.y, car.boxCentreZ + h.z], 0, 0.6, 1, const [], bone);
  }

  List<(int, double)> _nearestCell(V3 p) {
    final near = <(int, double)>[];
    for (var i = 0; i < cage.nodeCount; i++) {
      final d = (V3(cage.rest[i * 3], cage.rest[i * 3 + 1], cage.rest[i * 3 + 2]) - p).len;
      near.add((i, d));
    }
    near.sort((a, b) => a.$2.compareTo(b.$2));
    final picked = near.take(8).toList();
    final sum = picked.fold(0.0, (a, e) => a + 1 / (0.05 + e.$2));
    return [for (final e in picked) (e.$1, 1 / (0.05 + e.$2) / sum)];
  }

  bool get awake => _bending;

  @override
  bool nearBody(V3 centre, double reach) => (centre - car.pos).len < _reach + reach;

  @override
  ({V3 normal, double gap, V3 speed})? surface(V3 p, double enough) {
    final hit = _skinNow.nearest(_local(p), enough: enough);
    if (hit == null) return null;
    return (normal: car.rot.rotate(CarShape.normals[hit.side]), gap: hit.distance, speed: car.pointVel(p - car.pos));
  }

  @override
  void shove(V3 at, V3 push) {
    if (asleep) return;
    final body = car.crashBody()..apply(at - car.pos, push);
    car.takeCrashBody(body);
  }

  dmg.Skin? skin;
  Map<String, int> _metalOf = const {};

  /// Dresses the lattice in sheet metal. [parts] gives the number each part has in the mesh.
  void dress(dmg.SkinMesh mesh, Map<String, int> parts) {
    _metalOf = parts;
    skin = dmg.Skin(mesh, cage.rawCells, cage.rest, [
      for (final p in panels)
        if (parts[p.name] case final id?) (p, id)
    ]);
  }

  // The metal of a part as it is bent now, in the frame of the car.
  List<V3> _metal(String part) {
    final s = skin, id = _metalOf[part];
    if (s == null || id == null) return const [];
    return [
      for (var i = 0; i < s.mesh.count; i++)
        if (s.mesh.part[i] == id) V3(s.x[i * 3], s.x[i * 3 + 1], s.x[i * 3 + 2])
    ];
  }

  /// Moves the sheet metal to where the crash has taken the lattice. Once per picture is enough.
  bool moveSkin() => skin?.update(soft.x, _hardThings) ?? false;

  Glazing? glazing;

  /// Puts glass in the windows. Glass that breaks falls out in pieces, see [moveGlass].
  void glaze(List<Pane> panes) => glazing = Glazing([
        for (final p in panes)
          GlassPane(p, glass.windows.where((w) => w.name == p.window).firstOrNull, cage.rawCells, cage.rest)
      ]);

  void moveGlass(double dt) => glazing?.update(
      soft.x,
      _bent,
      GlassScene(car.pos, car.com, car.vel, car.angVel, car.rot, solids, skin?.x, skin?.facing,
          (V3(info.boxMin[0] * 0.72, -1.4, -0.05), V3(info.boxMax[0] * 0.72, 0.7, 0))),
      peakHitSpeed,
      dt);

  List<dmg.SkinBlock> get _hardThings {
    final turn = car.rot.conj;
    List<double> axes(V3 x, V3 y) => [...turn.rotate(x).xyz, ...turn.rotate(y).xyz, ...turn.rotate(x.cross(y)).xyz];
    return [
      dmg.SkinBlock(axes(V3.ux, V3.uy), _local(V3(car.pos.x, car.pos.y, 0)).xyz, const []),
      for (final s in solids)
        if (s.near(car.pos, _reach))
          switch (s) {
            BoxSolid() => dmg.SkinBlock(
                axes(V3(math.cos(s.yaw), math.sin(s.yaw), 0), V3(-math.sin(s.yaw), math.cos(s.yaw), 0)),
                _local(s.centre).xyz,
                s.half.xyz),
            PoleSolid() => dmg.SkinBlock(
                axes(V3.ux, V3.uy), _local(V3(s.x, s.y, s.height / 2)).xyz, [s.radius, s.radius, s.height / 2],
                round: true),
            _ => dmg.SkinShape((x, y, z) {
                final at = car.pos + car.rot.rotate(V3(x, y, z) - car.com), f = s.face(at), n = turn.rotate(f.normal);
                return (n.x, n.y, n.z, f.distance(at));
              }),
          },
      for (final (i, w) in car.wheels.indexed)
        if (!w.gone)
          () {
            final sin = math.sin(w.steerAngle), cos = math.cos(w.steerAngle), f = V3(sin, cos, 0);
            return dmg.SkinBlock([...f.xyz, 0, 0, 1, cos, -sin, 0], wheelCentre(i).xyz,
                [w.geom.radius - 0.015, w.geom.radius, hubs[i].hub.width / 2 - 0.01],
                round: true);
          }(),
      if (engineDrift case final d?)
        dmg.SkinBlock([
          for (final a in const [V3.ux, V3.uy, V3.uz]) ...d.turn.rotate(a).xyz
        ], d.at(_engineAt).xyz, engineHalf.xyz),
    ];
  }

  static const engineHalf = V3(0.33, 0.27, 0.25);
  V3 get _engineAt => V3(info.engineBone![0], info.engineBone![1], info.engineBone![2] - 0.12);
  late final dmg.MountBinding? _engineMount =
      info.engineBone == null ? null : dmg.bindMount(cage.rawCells, cage.rest, _engineAt.xyz);

  /// The engine does not bend. It moves with the cell it sits in.
  PartDrift? get engineDrift {
    final m = _engineMount;
    if (m == null || !realCage) return null;
    Float64List corners(Float64List x) =>
        Float64List.fromList([for (final p in dmg.cellCorners(cage.rawCells[m.cell], x)) ...p]);
    return PartDrift.of(dmg.fitToRest(corners(cage.rest), corners(soft.x), List.filled(8, 1)));
  }

  // A mount pressed down further than this (m) folds the arm. Else the crash would jam the tyre into the road and the
  // bump stop would throw the car up.
  static const _armGives = 0.04;

  // An arm whose mount was moved further than this (m) has torn off.
  static const _armTears = 1.0;

  V3 mountShift(int wheel) {
    final b = _mounts[wheel];
    V3 at(List<double> x) {
      final p = dmg.trilinearPoint(dmg.cellCorners(cage.rawCells[b.cell], x), b.at.u, b.at.v, b.at.w);
      return V3(p[0], p[1], p[2]);
    }

    return at(soft.x) - at(cage.rest);
  }

  V3 _shiftOf(List<(int, double)> nodes) {
    var out = V3.zero;
    for (final (i, w) in nodes) {
      out = out +
          V3(soft.x[i * 3] - cage.rest[i * 3], soft.x[i * 3 + 1] - cage.rest[i * 3 + 1],
                  soft.x[i * 3 + 2] - cage.rest[i * 3 + 2]) *
              w;
    }
    return out;
  }

  double get maxDent {
    var best = 0.0;
    for (var i = 0; i < soft.x.length; i += 3) {
      final dx = soft.x[i] - cage.rest[i], dy = soft.x[i + 1] - cage.rest[i + 1], dz = soft.x[i + 2] - cage.rest[i + 2];
      best = math.max(best, dx * dx + dy * dy + dz * dz);
    }
    return math.sqrt(best);
  }

  // Joules in the motion of the nodes, which is the whole car: they share its mass.
  double get energy {
    final v = car.rot.unrotate(car.vel), w = car.rot.unrotate(car.angVel);
    var sum = 0.0;
    for (var i = 0; i < _sway.length; i += 3) {
      final u =
          v + w.cross(V3(soft.x[i], soft.x[i + 1], soft.x[i + 2]) - car.com) + V3(_sway[i], _sway[i + 1], _sway[i + 2]);
      sum += u.dot(u) / soft.invMass[i ~/ 3];
    }
    return sum / 2;
  }

  // Fastest node against the motion of the car.
  double get sway {
    var best = 0.0;
    for (var i = 0; i < _sway.length; i += 3) {
      best = math.max(best, V3(_sway[i], _sway[i + 1], _sway[i + 2]).len);
    }
    return best;
  }

  void step(double dt) => stepAll([this], dt);

  /// [props]: loose things that stand around.
  static void stepAll(List<Wreck> wrecks, double dt, {List<LooseBody> props = const []}) {
    final moving = [
      for (final w in wrecks)
        if (!w.asleep || wrecks.any((o) => !identical(o, w) && !o.asleep && w._reaches(o, dt))) w
    ];
    for (final w in moving) {
      w._push(dt);
    }
    final close = [
      for (var i = 0; i < moving.length; i++)
        for (var j = 0; j < i; j++)
          if (moving[i]._reaches(moving[j], dt)) (moving[i], moving[j])
    ];
    for (final w in moving) {
      w._kept.removeWhere((o, _) =>
          !close.any((c) => identical(c.$1, w) && identical(c.$2, o) || identical(c.$2, w) && identical(c.$1, o)));
    }
    for (final (a, b) in close) {
      a._pickAgainst(b, dt);
      b._pickAgainst(a, dt);
    }
    final pairs = [for (final (a, b) in close) _meet(a, b, dt)].nonNulls.toList();
    for (final w in moving) {
      w._from = Pose(w.car.pos, w.car.rot);
      if (w.awake) w._strike();
    }
    for (final p in pairs) {
      p.a._strikeCar(p);
    }
    for (final w in moving) {
      if (w.awake) {
        w._feelKick();
        w._readMotion(w._from);
      }
      w.car.integrate(dt);
      w._to = Pose(w.car.pos, w.car.rot);
    }
    final surfaces = {
      for (final p in pairs)
        for (final w in [p.a, p.b]) w: Float64List.fromList(w.soft.x)
    };
    final returned = <(Wreck, V3, V3)>[];
    for (final w in moving) {
      if (!w.awake && w._live.isEmpty) continue;
      if (!w.awake) w.soft.obstacles.clear();
      w._others = [];
      for (final p in pairs) {
        if (!identical(p.a, w) && !identical(p.b, w)) continue;
        final other = identical(p.a, w) ? p.b : p.a;
        if (!w._yields(other)) continue;
        w.soft.obstacles.add(_CarObstacle(
            w, other, surfaces[other]!, identical(p.a, w) ? p.sideB : p.sideA, identical(p.a, w) ? p.sideA : p.sideB));
        w._others.add(other);
      }
      w.awake ? w._bend(dt, returned) : w._swing(dt);
    }
    for (final p in pairs) {
      _evenOut(p.a, p.b);
    }
    for (final (w, at, j) in returned) {
      final body = w.car.crashBody()..applyCapped(at - w.car.pos, -j);
      w.car.takeCrashBody(body);
    }
    for (final w in moving) {
      w._finish(dt);
    }
    for (final w in wrecks) {
      for (final l in [...w.loose, ...w.fallen]) {
        l.step(dt, w.solids, cars: wrecks);
      }
    }
    for (final p in props) {
      p.step(dt, wrecks.first.solids, cars: wrecks);
    }
    LooseBody.part(props);
  }

  // Each car bends against its own picture of the other, so the two pushes differ. Both cars get the mean of them.
  static void _evenOut(Wreck a, Wreck b) {
    final onA = a._shoved.remove(b), onB = b._shoved.remove(a);
    if (onA == null && onB == null || !a.awake || !b.awake) return;
    final gap = (onA ?? V3.zero) + (onB ?? V3.zero);
    a.car.vel = a.car.vel - gap * (0.5 / a.car.spec.mass);
    b.car.vel = b.car.vel - gap * (0.5 / b.car.spec.mass);
  }

  final Map<Wreck, V3> _shoved = {};

  // The lattice of a vehicle takes no part against something under 100 kg or 15 times lighter than it.
  bool _yields(Wreck o) => realCage && o.car.spec.mass >= 100 && car.spec.mass <= 15 * o.car.spec.mass;

  bool get asleep => parked && !awake && _still >= _sleepAfter;

  bool _reaches(Wreck o, double dt) => (car.pos - o.car.pos).len < _reach + o._reach + (car.vel - o.car.vel).len * dt;

  V3 _local(V3 world) => car.rot.unrotate(world - car.pos) + car.com;

  List<dmg.Part> _partsOf(dmg.ContactPoint cp) => _partsAt[cp] ??= [
        for (final part in parts)
          if (part.cells.any((c) => cp.nodes.every(cage.cells[c].contains))) part
      ];

  bool touches(String part) => !_apart.contains(part) && cage.skin.any((s) => s.part == part);

  // Three corners per collision triangle still on the body, in the frame of the car.
  List<double> get shell {
    final mesh = cage.mesh;
    if (mesh == null) return const [];
    final at = mesh.place(soft.x);
    return [
      for (var t = 0; t < mesh.count; t++)
        if (!_apart.contains(mesh.parts[mesh.partOf[t]]))
          for (var k = 0; k < 3; k++) ...at.sublist(mesh.corners[t * 3 + k] * 3, mesh.corners[t * 3 + k] * 3 + 3)
    ];
  }

  void _takeOff(String part) {
    if (!_apart.add(part)) return;
    _kept.clear();
    _reshaped = true;
  }

  void _pick(double dt) {
    final picker = _picker;
    if (picker == null) return;
    picker.start(soft.x, _apart);
    final margin = params.v('contact.margin') + (car.vel.len + _reach * car.angVel.len) * dt;
    for (final s in _near) {
      picker.add(margin, _deepestWall, (x, y, z) {
        final at = car.pos + car.rot.rotate(V3(x, y, z) - car.com), f = s.face(at);
        return f.distance(at) + _lift(s, f.normal, z);
      }, any: s.round);
    }
    _panes = picker.standing(soft.invMass).toList();
    soft.use(picker.points(soft.invMass));
  }

  void _pickAgainst(Wreck o, double dt) {
    final picker = _picker;
    if (picker == null) return;
    final still = (car.vel - o.car.vel).len < 0.05 && car.angVel.len < 0.05 && o.car.angVel.len < 0.05;
    if (_kept[o] case (final age, final spots)? when age < (still ? 15 * _keepFor : _keepFor)) {
      _kept[o] = (age + 1, spots);
      picker.keep(spots);
      return soft.use(picker.points(soft.invMass));
    }
    final skin = o._skinNow;
    final (lo, hi) = skin.box;
    final margin = params.v('contact.margin') +
        ((car.vel - o.car.vel).len + 3 * (car.angVel.len + o.car.angVel.len)) * dt * _keepFor;
    final turn = o.car.rot.conj * car.rot, x = turn.rotate(V3.ux), y = turn.rotate(V3.uy), z = turn.rotate(V3.uz);
    final from = o._local(car.pos) - turn.rotate(car.com);
    double qx(double a, double b, double c) => from.x + x.x * a + y.x * b + z.x * c;
    double qy(double a, double b, double c) => from.y + x.y * a + y.y * b + z.y * c;
    double qz(double a, double b, double c) => from.z + x.z * a + y.z * b + z.z * c;
    final spots = picker.add(margin, _deepest, (a, b, c) => skin.gap(qx(a, b, c), qy(a, b, c), qz(a, b, c), margin),
        reaches: (a, b, c, r) {
      final px = qx(a, b, c), py = qy(a, b, c), pz = qz(a, b, c), m = margin + r;
      if (px < lo.x - m || px > hi.x + m || py < lo.y - m || py > hi.y + m || pz < lo.z - m || pz > hi.z + m) {
        return false;
      }
      final d = skin.gap(px, py, pz, m);
      return d == double.infinity || d < m && d > -_deepest - r;
    });
    // The two cars of a pair take turns, so that they do not search in the same step.
    _kept[o] = (_kept.containsKey(o) || !o._kept.containsKey(this) ? 1 : 1 + _keepFor ~/ 2, spots);
    soft.use(picker.points(soft.invMass));
  }

  void _push(double dt) {
    _before = car.vel;
    car.stepVelocity(dt);
    if (_boxOf != revision) {
      _boxOf = revision;
      _box = CarShape.box(soft.x);
    }
    _near = [
      for (final s in solids)
        if (s.near(car.pos, _reach + car.vel.len * dt) && (s is! Road || _nearRoad(s, dt))) s,
      if (_nearGround(dt)) _ground,
    ];
    _facing.removeWhere((s, _) => !_near.contains(s));
    if (_skinOf != (revision, _apart.length)) _skinNow = _shape.pose(soft.x);
    _skinOf = (revision, _apart.length);
    _pick(dt);
    impulse = 0;
    _closing = 0;
    contactCount = 0;
    if (_near.isNotEmpty) _pushOut(_near, dt);
  }

  // The cage of many cars reaches below their tyres, so against what they stand on it is cut off at the car's belly.
  double _lift(Solid s, V3 normal, double z) {
    if (!realCage || z >= car.bellyZ || !identical(s, _ground) && !(s is Road && normal.z > _drivable)) return 0;
    final up = car.up.dot(normal);
    return identical(s, _ground) || up > 0 ? (car.bellyZ - z) * up : 0;
  }

  static const _drivable = 0.5;

  bool _nearGround(double dt) {
    final (lo, hi) = _box;
    for (final x in [lo.x, hi.x]) {
      for (final y in [lo.y, hi.y]) {
        for (final z in [realCage ? math.max(lo.z, car.bellyZ) : lo.z, hi.z]) {
          final off = car.rot.rotate(V3(x, y, z) - car.com);
          if (car.pos.z + off.z + math.min(0, car.pointVel(off).z) * dt < 0) return true;
        }
      }
    }
    return false;
  }

  // Whether the body, not only a tyre, is about to meet a ramp.
  bool _nearRoad(Road s, double dt) {
    if (_awakeIn(s)) return true;
    final (lo, hi) = _box;
    final low = math.max(lo.z, car.bellyZ), reach = 0.1 + car.vel.len * dt;
    for (var i = 0; i <= 8; i++) {
      for (var j = 0; j <= 3; j++) {
        for (final z in [low, hi.z]) {
          final p = car.pos + car.rot.rotate(V3(lerp(lo.x, hi.x, j / 3), lerp(lo.y, hi.y, i / 8), z) - car.com);
          if (s.near(p, reach) && s.face(p).distance(p) < reach) return true;
        }
      }
    }
    return false;
  }

  bool _awakeIn(Solid s) => awake && s.near(car.pos, _reach);

  void _wake() {
    if (_bending) return;
    _bending = true;
    _sinceTouch = _sinceKick = 0;
    soft.keepCounter = 0;
  }

  void _rideAlong(Float64List x, Float64List out) {
    final v = car.rot.unrotate(car.vel), w = car.rot.unrotate(car.angVel);
    for (var i = 0; i < x.length; i += 3) {
      final r = w.cross(V3(x[i], x[i + 1], x[i + 2]) - car.com);
      out[i] = v.x + r.x;
      out[i + 1] = v.y + r.y;
      out[i + 2] = v.z + r.z;
    }
  }

  void _readNodeVel() {
    _rideAlong(soft.x, _nodeVel);
    for (var i = 0; i < _nodeVel.length; i++) {
      _nodeVel[i] += _sway[i];
    }
  }

  void _strike() {
    _readNodeVel();
    _unhit.setAll(0, _nodeVel);
    final walls = [
      for (final e in _facing.entries) _FixedSolid(e.key, e.value, this, highSpeedFriction(e.key.friction, car.vel.len))
    ];
    soft.obstacles
      ..clear()
      ..addAll(walls)
      ..addAll(_hardSides());
    _take(soft.strike(_nodeVel, onPush: (o, cp, x, y, z) {
      if (_solidOf(o) case final s?) _note(s, this, cp, _from.rot.rotate(V3(x, y, z)));
    }));
    for (final w in walls) {
      w.friction = params.v('contact.friction');
    }
  }

  void _feelKick() {
    var most = 0.0;
    for (var i = 0; i < _nodeVel.length; i += 3) {
      final x = _nodeVel[i] - _unhit[i], y = _nodeVel[i + 1] - _unhit[i + 1], z = _nodeVel[i + 2] - _unhit[i + 2];
      most = math.max(most, x * x + y * y + z * z);
    }
    if (most > leanSpeed * leanSpeed) _sinceTouch = 0;
    if (most > kickSpeed * kickSpeed) _sinceKick = 0;
  }

  V3 _world(dmg.ContactPoint cp) {
    final l = soft.blend(cp, soft.x);
    return _from.pos + _from.rot.rotate(V3(l[0], l[1], l[2]) - car.com);
  }

  void _strikeCar(_Pair p) {
    final other = p.b;
    final hits = <(Wreck, dmg.ContactPoint, Wreck, dmg.ContactPoint, V3)>[];
    void collect(Wreck from, Wreck into, int side, int ownSide, V3 n) {
      final o = _CarObstacle(from, into, into.soft.x, side, ownSide);
      for (final cp in from.soft.points) {
        final at = from.soft.blend(cp, from.soft.x);
        if (o.planeFor(at[0], at[1], at[2], params.v('contact.touch')) == null) continue;
        hits.add((from, cp, into, into._pointNear(from._world(cp)), n));
      }
    }

    collect(this, other, p.sideB, p.sideA, p.normal);
    collect(other, this, p.sideA, p.sideB, -p.normal);
    final push = Float64List(hits.length), rub = List.filled(hits.length, V3.zero);
    final hard = {
      for (final w in [this, other])
        if (!w.awake || !w._yields(identical(w, this) ? other : this)) w: w.car.crashBody()
    };
    V3 arm(Wreck w, dmg.ContactPoint cp) => w._world(cp) - w._from.pos;
    V3 speed(Wreck w, dmg.ContactPoint cp) {
      if (hard[w] case final body?) return body.pointVel(arm(w, cp));
      final u = w.soft.blend(cp, w._nodeVel);
      return w._from.rot.rotate(V3(u[0], u[1], u[2]));
    }

    double give(Wreck w, dmg.ContactPoint cp, V3 dir) {
      if (hard[w] case final body?) return 1 / body.effMass(arm(w, cp), dir);
      final l = w._from.rot.unrotate(dir);
      return w.soft.give(cp, l.x, l.y, l.z);
    }

    void kick(Wreck w, dmg.ContactPoint cp, V3 j) {
      if (hard[w] case final body?) return body.apply(arm(w, cp), j);
      final l = w._from.rot.unrotate(j);
      w.soft.kick(cp, w._nodeVel, l.x, l.y, l.z);
    }

    for (var it = 0; it < params.v('contact.velocityIterations').toInt(); it++) {
      for (final (i, (w, cp, o, op, n)) in hits.indexed) {
        final k = give(w, cp, n) + give(o, op, n);
        final total = math.max(0.0, push[i] - (speed(w, cp) - speed(o, op)).dot(n) / k);
        final dn = n * (total - push[i]);
        push[i] = total;
        kick(w, cp, dn);
        kick(o, op, -dn);
        final u = speed(w, cp) - speed(o, op);
        final slip = u - n * u.dot(n);
        final grip = slip.len > 1e-9 ? give(w, cp, slip.norm) + give(o, op, slip.norm) : k;
        var want = rub[i] - slip * (1 / grip);
        if (want.len > p.friction * total) want = want * (p.friction * total / want.len);
        kick(w, cp, want - rub[i]);
        kick(o, op, rub[i] - want);
        rub[i] = want;
      }
    }
    hard.forEach((w, body) => w.car.takeCrashBody(body));
    final mine = <dmg.ContactPoint, double>{}, theirs = <dmg.ContactPoint, double>{};
    for (final (i, (w, cp, _, op, n)) in hits.indexed) {
      if (push[i] <= 0) continue;
      final own = identical(w, this);
      final j = n * push[i] + rub[i];
      _note(other, w, cp, own ? j : -j);
      other._note(this, w, cp, own ? -j : j);
      mine.update(own ? cp : op, (q) => q + push[i], ifAbsent: () => push[i]);
      theirs.update(own ? op : cp, (q) => q + push[i], ifAbsent: () => push[i]);
    }
    _take(mine);
    other._take(theirs);
  }

  dmg.ContactPoint _pointNear(V3 world) => _pointAt(_from.rot.unrotate(world - _from.pos) + car.com, soft.x);

  dmg.ContactPoint _pointAt(V3 local, Float64List x) {
    var best = _middles.first, gap = double.infinity;
    for (final cp in _middles) {
      if (_apart.contains(cp.part)) continue;
      final at = soft.blend(cp, x);
      final d = (V3(at[0], at[1], at[2]) - local).len;
      if (d < gap) {
        gap = d;
        best = cp;
      }
    }
    return best;
  }

  void _take(Map<dmg.ContactPoint, double> push) {
    if (push.isEmpty) return;
    var total = 0.0;
    var hardest = push.entries.first;
    for (final e in push.entries) {
      total += e.value;
      if (e.value > hardest.value) hardest = e;
    }
    contactCount = math.max(contactCount, push.length);
    impulse += total;
    peakImpulse = math.max(peakImpulse, impulse);
    hitPoint = _world(hardest.key);
  }

  void _note(Object from, Wreck owner, dmg.ContactPoint cp, V3 j) =>
      (_pushes[from] ??= {}).update((owner, cp), (q) => q + j, ifAbsent: () => j);

  void _readMotion(Pose frame) {
    final m = soft.motion(_nodeVel);
    final w = V3(m.spin[0], m.spin[1], m.spin[2]);
    final arm = car.com - V3(m.centre[0], m.centre[1], m.centre[2]);
    car.vel = frame.rot.rotate(V3(m.velocity[0], m.velocity[1], m.velocity[2]) + w.cross(arm));
    car.angVel = frame.rot.rotate(w);
  }

  void _bend(double dt, List<(Wreck, V3, V3)> returned) {
    final own = <dmg.ContactPoint, double>{};
    final before = Float64List.fromList(soft.x);
    final stats = soft.glide(_nodeVel, dt, car.vel.len, onPush: (o, cp, x, y, z) {
      final j = _from.rot.rotate(V3(x, y, z));
      if (_solidOf(o) case final s?) _note(s, this, cp, j);
      if (o is! _CarObstacle) return;
      _shoved.update(o.other, (q) => q + j, ifAbsent: () => j);
      _note(o.other, this, cp, j);
      o.other._note(this, this, cp, -j);
      if (!o.other.awake) returned.add((o.other, _world(cp), j));
    });
    own.addAll(stats.lambdaSum);
    _take(own);
    _readMotion(_from);
    _stepPanels(dt, before, soft.x);
    _reframe(soft.x);
    for (final p in _live) {
      _reframe(p.soft.x);
    }
    final at = car.pos;
    _absorbDrift();
    car.vel = car.vel + car.angVel.cross(car.pos - at);
    final turn = car.rot, v = turn.unrotate(car.vel), w = turn.unrotate(car.angVel);
    for (var i = 0; i < _sway.length; i += 3) {
      final u = turn.unrotate(_from.rot.rotate(V3(_nodeVel[i], _nodeVel[i + 1], _nodeVel[i + 2])));
      final s = u - v - w.cross(V3(soft.x[i], soft.x[i + 1], soft.x[i + 2]) - car.com);
      _sway[i] = s.x;
      _sway[i + 1] = s.y;
      _sway[i + 2] = s.z;
    }
    _bent++;
    _settlePanels();
    _sinceTouch += dt;
    _sinceKick += dt;
    if (_sinceTouch > touchHold || _sinceKick > kickHold) {
      _bending = false;
      _sway.fillRange(0, _sway.length, 0);
    }
    for (final (i, w) in car.wheels.indexed) {
      final shift = mountShift(i);
      w.bend = V3(shift.x, shift.y, math.max(shift.z, -_armGives));
      if (shift.len > _armTears && !hubs[i].detached) {
        hubs[i].detached = true;
        _drop(i);
      }
    }
    revision++;
  }

  void _swing(double dt) {
    final moved = Float64List(soft.x.length);
    for (var i = 0; i < moved.length; i += 3) {
      final l = _from.rot
              .unrotate(_to.pos + _to.rot.rotate(V3(soft.x[i], soft.x[i + 1], soft.x[i + 2]) - car.com) - _from.pos) +
          car.com;
      moved[i] = l.x;
      moved[i + 1] = l.y;
      moved[i + 2] = l.z;
    }
    _stepPanels(dt, soft.x, moved);
    for (final p in _live) {
      _reframe(p.soft.x);
    }
    _settlePanels();
    revision++;
  }

  void _reframe(Float64List x) {
    for (var i = 0; i < x.length; i += 3) {
      final l =
          _to.rot.unrotate(_from.pos + _from.rot.rotate(V3(x[i], x[i + 1], x[i + 2]) - car.com) - _to.pos) + car.com;
      x[i] = l.x;
      x[i + 1] = l.y;
      x[i + 2] = l.z;
    }
  }

  // Panels fold while the nodes of the body move this fast (m/s).
  static const _folds = 0.5;

  // A tyre dents a part it sits in at this speed (m/s). A part that has set is pushed aside instead, and is dented only
  // when it stays wedged: this deep (m) for this long (s). On its last pin, or wedged up to the limit, it is torn off.
  static const _dents = 2.0, _dentsSet = 0.5, _wedged = 0.015, _patience = 0.3, _limit = 0.8;
  final Map<dmg.Panel, double> _wedge = {};

  // Pins pull a part back much harder than metal could push it. A part moves somewhere between the speed the car had
  // before the hit and the one it has now, give or take this much (m/s), and turns no faster than this (rad/s).
  static const _yank = 4.0, _whirl = 12.0, _forget = 0.15;
  late V3 _carried = car.vel;

  void _tame(dmg.Panel p) {
    final m = p.soft.motion(p.vel), turn = _from.rot;
    final arm = turn.rotate(V3(m.centre[0], m.centre[1], m.centre[2]) - car.com);
    final now = turn.unrotate(car.vel + car.angVel.cross(arm)), back = turn.unrotate(_carried - car.vel);
    final u = V3(m.velocity[0], m.velocity[1], m.velocity[2]);
    final part = back.len < 1e-6 ? 0.0 : clamp((u - now).dot(back) / back.dot(back), 0, 1), near = now + back * part;
    final off = u - near;
    p.steer((off.len > _yank ? near + off.norm * _yank : u).xyz, _whirl);
  }

  double get _fastestSway {
    var most = 0.0;
    for (var i = 0; i < _sway.length; i += 3) {
      most = math.max(most, _sway[i] * _sway[i] + _sway[i + 1] * _sway[i + 1] + _sway[i + 2] * _sway[i + 2]);
    }
    return math.sqrt(most);
  }

  void _stepPanels(double dt, Float64List from, Float64List to) {
    final fall = _from.rot.unrotate(V3.uz * (-g * dt)).xyz, body = _from.rot.unrotate(car.vel);
    final near = [
      for (final s in {..._near, _ground}) _FixedSolid(s, _facing[s], this, params.v('contact.friction'), cut: false),
      for (final o in soft.obstacles.whereType<_CarObstacle>()) _PanelSide(o),
    ];
    final folds = awake && _fastestSway > _folds;
    for (final p in _live) {
      for (var i = 0; i < p.vel.length; i++) {
        p.vel[i] += fall[i % 3];
      }
      final tyres = _ownTyres(p).toList();
      p.step(dt, car.vel.len, near.followedBy(tyres), from, to, folding: folds);
      final stuck =
          _wedge[p] = !folds && tyres.any((t) => _inTyre(p, p.soft.x, t) > _wedged) ? (_wedge[p] ?? 0) + dt : 0.0;
      if (stuck > (p.held == 1 ? _patience : _limit)) {
        p.tearOff();
      } else if (folds || stuck > _patience) {
        for (final t in tyres) {
          _dent(p, t, (folds ? _dents : _dentsSet) * dt);
        }
      }
      _tame(p);
      final v = p.soft.motion(p.vel).velocity;
      final slip = V3(v[0], v[1], v[2]) - body;
      p.chafe(dt, slip.dot(slip));
      p.feelShake(_from.rot.rotate(V3(v[0], v[1], v[2])).xyz);
    }
  }

  final Map<dmg.Panel, List<double>> _spare = {};

  // The lattice of a fender is wider than the fender and reaches into the tyre of a whole car, so that much is let through.
  Iterable<_OwnTyre> _ownTyres(dmg.Panel p) {
    final spare = _spare[p] ??= [
      for (final (i, w) in car.wheels.indexed) _inTyre(p, p.soft.cage.rest, _ownTyre(i, wheelCentre(i) - w.bend, 0))
    ];
    return [
      for (final (i, w) in car.wheels.indexed)
        if (!w.gone) _ownTyre(i, wheelCentre(i), spare[i])
    ];
  }

  // How far the worst hanging part is in a tyre, past where its lattice reaches on a whole car.
  double get tyreOverlap => [
        0.0,
        for (final p in _live)
          for (final t in _ownTyres(p)) _inTyre(p, p.soft.x, t)
      ].reduce(math.max);

  _OwnTyre _ownTyre(int i, V3 centre, double less) {
    final w = car.wheels[i], sin = math.sin(w.steerAngle), cos = math.cos(w.steerAngle);
    return _OwnTyre(centre, V3(sin, cos, 0), V3(cos, -sin, 0) * (w.geom.left ? -1 : 1), w.geom.radius - less,
        hubs[i].hub.width / 2 - less, params.v('contact.friction'));
  }

  static double _inTyre(dmg.Panel p, Float64List x, _OwnTyre tyre) {
    var deep = 0.0;
    for (final skin in p.soft.cage.skins) {
      for (var i = 0; i < x.length ~/ 3; i++) {
        final o = skin![i].at(x), at = V3(x[i * 3] + o[0], x[i * 3 + 1] + o[1], x[i * 3 + 2] + o[2]);
        deep = math.max(deep, tyre.depth(at));
      }
    }
    return deep;
  }

  static void _dent(dmg.Panel p, _OwnTyre tyre, double most) {
    final x = p.soft.x;
    for (final skin in p.soft.cage.skins) {
      for (var i = 0; i < x.length; i += 3) {
        final o = skin![i ~/ 3].at(x), a = x[i] + o[0], b = x[i + 1] + o[1], c = x[i + 2] + o[2];
        final out = tyre.planeFor(a, b, c, 0);
        if (out == null) continue;
        final by = math.min(-out.dist(a, b, c), most);
        x[i] += out.nx * by;
        x[i + 1] += out.ny * by;
        x[i + 2] += out.nz * by;
      }
    }
  }

  Iterable<(String, PartDrift)> get hanging => _live.map((p) => (p.name, PartDrift.of(p.driftFrom(soft.x))));

  Iterable<dmg.Panel> get _live => panels.where((p) => p.state != dmg.PanelState.fixed && !_shed.contains(p)).toList();

  // Four parts at most go soft in one update.
  void _freePanels() {
    final bent = panels.where((p) => p.state == dmg.PanelState.fixed && p.bent(soft.x)).take(4).toList();
    if (bent.isEmpty) return;
    _readNodeVel();
    for (final p in bent) {
      p.release(soft.x, _nodeVel);
      _takeOff(p.name);
    }
  }

  void _dropPanel(dmg.Panel p) {
    _shed.add(p);
    final m = p.soft.motion(p.vel), x = p.soft.x;
    V3 v(List<double> a) => V3(a[0], a[1], a[2]);
    final metal = _metal(p.name), drift = PartDrift.of(p.driftFrom(soft.x));
    final (middle, all, outside) = LooseBody.shape(
        metal.length > 8 ? metal : [for (var i = 0; i < x.length; i += 3) V3(x[i], x[i + 1], x[i + 2])]);
    fallen.add(LoosePart(
        p.name,
        p.mass,
        outside,
        car.pos + car.rot.rotate(middle - car.com),
        car.rot,
        car.rot.rotate(v(m.velocity) + v(m.spin).cross(middle - v(m.centre))),
        car.rot.rotate(v(m.spin)),
        PartDrift(drift.from, drift.to - middle, drift.turn),
        middle,
        solid: all));
  }

  bool _hangs(SmallPart s) => panels.any((p) => p.name == s.parent && p.state != dmg.PanelState.fixed);

  void _hitGlass() {
    for (final pushes in _pushes.values) {
      for (final MapEntry(key: (owner, cp), value: j) in pushes.entries) {
        final mine = identical(owner, this) ? cp : _pointAt(_local(owner._spot(cp)), soft.x);
        glass.touch(mine.part, soft.blend(mine, soft.x), j.len);
      }
    }
    glass.strike(car.time);
    for (final w in glass.windows) {
      if (w.destroyed) _takeOff(w.name);
    }
  }

  void _hitSmall() {
    final felt = <dmg.ContactPoint, double>{};
    for (final pushes in _pushes.values) {
      for (final MapEntry(key: (owner, cp), value: j) in pushes.entries) {
        final mine = identical(owner, this) ? cp : _pointAt(_local(owner._spot(cp)), soft.x);
        felt.update(mine, (v) => v + j.len, ifAbsent: () => j.len);
      }
    }
    final spot = {
      for (final cp in felt.keys)
        cp: () {
          final p = soft.blend(cp, cage.rest);
          return V3(p[0], p[1], p[2]);
        }()
    };
    final whole = felt.values.fold(0.0, (a, b) => a + b);
    for (final s in small) {
      if (s.off || _hangs(s)) continue;
      final own = cage.mesh!.parts.contains(s.name);
      final push = felt.entries.fold(0.0, (sum, e) => s.feels(e.key.part, spot[e.key]!, own) ? sum + e.value : sum);
      if (push > 0 && s.hit(push, push / whole, _hardest)) _dropSmall(s);
    }
  }

  // A light or plate has nothing left to sit in once the metal around it is crushed.
  static const _crushed = 0.6;
  void _crushSmall() {
    for (final s in small) {
      if (s.off || s.mirror || _hangs(s)) continue;
      double size(Float64List x) {
        final j = dmg.trilinearJacobian(dmg.cellCorners(cage.rawCells[s.cell], x), s.at.x, s.at.y, s.at.z);
        final [a, b, c] = [for (final v in j) V3(v[0], v[1], v[2])];
        return a.dot(b.cross(c));
      }

      if (size(soft.x) > _crushed * size(cage.rest)) continue;
      s.off = true;
      _dropSmall(s);
    }
  }

  // What is crushed this deep (m) into the body stays there.
  static const _buried = 0.05;

  void _dropSmall(SmallPart s) {
    final cell = cage.rawCells[s.cell];
    Float64List corners(Float64List x) => Float64List.fromList([for (final n in cell) ...x.sublist(n * 3, n * 3 + 3)]);
    final bent = PartDrift.of(dmg.fitToRest(corners(cage.rest), corners(soft.x), List.filled(cell.length, 1)));
    V3 now(V3 p) => bent.to + bent.turn.rotate(p - bent.from);
    final middle = now(s.middle), off = car.rot.rotate(middle - car.com);
    if ((_skinNow.nearest(middle)?.distance ?? 0) < -_buried && awake) return;
    _takeOff(s.name);
    fallen.add(LoosePart(s.name, s.kg, [for (final p in s.corners) now(p) - middle], car.pos + off, car.rot,
        car.pointVel(off), car.angVel, PartDrift(bent.from, bent.to - middle, bent.turn), middle));
    revision++;
  }

  void _settlePanels() {
    for (final p in _live) {
      for (var i = 0; i < p.vel.length; i += 3) {
        final v = car.rot.unrotate(_from.rot.rotate(V3(p.vel[i], p.vel[i + 1], p.vel[i + 2])));
        p.vel[i] = v.x;
        p.vel[i + 1] = v.y;
        p.vel[i + 2] = v.z;
      }
      if (p.name == 'bonnet' && p.unlatched) doors.firstWhere((d) => d.name == p.name).hinge.open();
      if (p.state == dmg.PanelState.gone) _dropPanel(p);
    }
  }

  late final V3 _com = car.com;
  late final (V3, V3) _balance = _massOf(cage.rest);
  late final V3 _turns = car.invInertia;

  // The middle of the mass and how much of it lies away from each axis.
  (V3, V3) _massOf(Float64List x) {
    var kg = 0.0, middle = V3.zero, a = 0.0, b = 0.0, c = 0.0;
    V3 at(int i) => V3(x[i * 3], x[i * 3 + 1], x[i * 3 + 2]);
    for (var i = 0; i < cage.nodeCount; i++) {
      kg += 1 / soft.invMass[i];
      middle = middle + at(i) * (1 / soft.invMass[i]);
    }
    middle = middle * (1 / kg);
    for (var i = 0; i < cage.nodeCount; i++) {
      final d = at(i) - middle, m = 1 / soft.invMass[i];
      a += m * d.x * d.x;
      b += m * d.y * d.y;
      c += m * d.z * d.z;
    }
    return (middle, V3(b + c, a + c, a + b));
  }

  // A crushed front has its weight further back, else the car would balance on front wheels pushed under it.
  void _rebalance() {
    final com = _com, turns = _turns;
    final (was, spread) = _balance;
    final (now, left) = _massOf(soft.x);
    car.moveCentre(com + now - was);
    car.invInertia = V3(turns.x * spread.x / left.x, turns.y * spread.y / left.y, turns.z * spread.z / left.z);
  }

  void _finish(double dt) {
    if (awake) _rebalance();
    _hardest = awake ? math.max(_hardest, _closing) : _closing;
    if (awake) {
      _freePanels();
    } else {
      for (final s in small) {
        s.settle();
      }
    }
    _carried = _carried + (car.vel - _carried) * math.min(1, dt / _forget);
    _still = car.vel.len < 0.05 && car.angVel.len < 0.05 ? _still + dt : 0;
    _hinges((car.vel - _before) * (1 / dt), dt);
    _runEngine(dt);
    _frame += dt;
    if (_frame >= _frameDt - 1e-9) {
      _frame = 0;
      _frameWork();
    }
  }

  static _Pair? _meet(Wreck a, Wreck b, double dt) {
    final hits = <(V3, V3, double, double, int, bool)>[];
    final reach = 0.05 + ((a.car.vel - b.car.vel).len + 3 * (a.car.angVel.len + b.car.angVel.len)) * dt;
    void collect(Wreck from, Wreck into, bool flip) {
      final skin = into._skinNow;
      final (lo, hi) = skin.box;
      for (final cp in from.soft.points) {
        final l = from.soft.blend(cp, from.soft.x);
        final world = from.car.pos + from.car.rot.rotate(V3(l[0], l[1], l[2]) - from.car.com);
        final p = into._local(world);
        if (p.x < lo.x - reach ||
            p.x > hi.x + reach ||
            p.y < lo.y - reach ||
            p.y > hi.y + reach ||
            p.z > hi.z + reach) {
          continue;
        }
        final near = skin.nearest(p);
        if (near == null || near.distance < -_deepest) continue;
        final n = into.car.rot.rotate(CarShape.normals[near.side]);
        final closing = (into.car.pointVel(world - into.car.pos) - from.car.pointVel(world - from.car.pos)).dot(n);
        final deep = closing * dt - near.distance;
        if (deep > 0) hits.add((world, flip ? -n : n, near.distance, deep, near.side, flip));
      }
    }

    collect(a, b, false);
    collect(b, a, true);
    if (hits.isEmpty) return null;
    final sum = hits.fold(V3.zero, (s, h) => s + h.$2 * h.$4);
    final normal = hits.reduce((p, q) => p.$2.dot(sum) >= q.$2.dot(sum) ? p : q).$2;
    int facing(Wreck w, V3 dir) {
      var best = 0;
      final l = w.car.rot.unrotate(dir);
      for (var s = 1; s < CarShape.normals.length; s++) {
        if (CarShape.normals[s].dot(l) > CarShape.normals[best].dot(l)) best = s;
      }
      return best;
    }

    final mu = grabFriction(combineFriction(Tuning.v('bodyFriction'), Tuning.v('bodyFriction')),
        (a.car.vel - b.car.vel).len, Tuning.v('carCarFrictionCap'));
    final ba = a.car.crashBody(), bb = b.car.crashBody();
    final contacts = [
      for (final (world, n, distance, _, _, _) in hits)
        if (n.dot(normal) >= 0.7)
          PairContact(ba, bb, world - a.car.pos, world - b.car.pos, normal, -distance, mu, _bounce)
    ];
    final closing = contacts.map((c) => -c.relVel().dot(normal)).reduce(math.max);
    if ((a._yields(b) || b._yields(a)) && (a.awake || b.awake || closing >= dmg.softClosingSpeed)) {
      for (final (w, n) in [(a, normal), (b, -normal)]) {
        w._closing = math.max(w._closing, closing);
        w.lastHitSpeed = closing;
        w.peakHitSpeed = math.max(w.peakHitSpeed, closing);
        w.hitNormal = n;
        if (closing >= dmg.softClosingSpeed && w._yields(identical(w, a) ? b : a)) w._wake();
      }
      unsinkPairs(contacts, dt);
      a.car.takeCrashBody(ba);
      b.car.takeCrashBody(bb);
      return _Pair(a, b, normal, facing(a, -normal), facing(b, normal), mu, closing);
    }
    solvePairs(contacts, dt);
    a.car.takeCrashBody(ba);
    b.car.takeCrashBody(bb);
    final hardest = contacts.reduce((p, q) => p.jn >= q.jn ? p : q);
    final point = a.car.pos + hardest.ra;
    a._feel(b, [for (final c in contacts) (c.ra, c.push)], point, normal, closing);
    b._feel(a, [for (final c in contacts) (c.rb, -c.push)], point, -normal, closing);
    return null;
  }

  void _feel(Wreck from, List<(V3, V3)> contacts, V3 point, V3 normal, double closing) {
    final total = contacts.fold(0.0, (s, c) => s + c.$2.dot(normal));
    contactCount += contacts.length;
    if (total > impulse) {
      hitPoint = point;
      hitNormal = normal;
      lastHitSpeed = closing;
      peakHitSpeed = math.max(peakHitSpeed, closing);
    }
    impulse += total;
    _closing = math.max(_closing, closing);
    peakImpulse = math.max(peakImpulse, impulse);
    for (final (offset, j) in contacts) {
      if (j.len <= 0) continue;
      _note(from, this, _pointAt(_local(car.pos + offset), soft.x), j);
    }
  }

  void _pushOut(List<Solid> near, double dt) {
    final contacts = <CrashContact>[];
    final sources = <(Solid, dmg.ContactPoint)>[];
    final points = [
      for (final cp in soft.points)
        () {
          final l = soft.blend(cp, soft.x);
          final off = car.rot.rotate(V3(l[0], l[1], l[2]) - car.com);
          return _Touch(cp, V3(l[0], l[1], l[2]), off, car.pointVel(off));
        }()
    ];
    for (final s in near) {
      final hits = <(_Touch, Face, double)>[];
      for (final t in points) {
        final f = s.face(car.pos + t.offset);
        final deep = -t.vel.dot(f.normal) * dt - f.distance(car.pos + t.offset) - _lift(s, f.normal, t.local.z);
        if (deep > 0) hits.add((t, f, deep));
      }
      if (hits.isEmpty) continue;
      final normal = _manifoldNormal(s, hits);
      _facing[s] = normal;
      for (final (t, _, _) in hits) {
        final f = s.faceAlong(normal, car.pos + t.offset);
        if (f == null) continue;
        final gap = f.distance(car.pos + t.offset) + _lift(s, normal, t.local.z);
        if (gap < -_deepestWall && !s.round) continue;
        contacts.add(CrashContact(t.offset, Wall(normal, f.offset, friction: s.friction), -gap));
        sources.add((s, t.point));
      }
    }
    for (final (s, cp, c) in _hardContacts(dt)) {
      contacts.add(c);
      sources.add((s, cp));
    }
    contactCount = contacts.length;
    if (contacts.isEmpty) return;
    lastHitSpeed = contacts.map((c) => -car.pointVel(c.offset).dot(c.wall.normal)).reduce(math.max);
    peakHitSpeed = math.max(peakHitSpeed, lastHitSpeed);
    _closing = lastHitSpeed;
    if (realCage && (_bending || _closing >= dmg.softClosingSpeed)) {
      hitNormal = contacts
          .reduce(
              (a, b) => car.pointVel(a.offset).dot(a.wall.normal) < car.pointVel(b.offset).dot(b.wall.normal) ? a : b)
          .wall
          .normal;
      _wake();
      final body = car.crashBody();
      unsinkFromWalls(body, contacts, dt);
      car.takeCrashBody(body);
      return;
    }
    final body = car.crashBody();
    final report = solveCrash(body, contacts, dt, car.vel.len);
    car.takeCrashBody(body);
    impulse = report.impulse;
    peakImpulse = math.max(peakImpulse, impulse);
    var strongest = 0;
    for (var i = 0; i < contacts.length; i++) {
      final c = contacts[i];
      if (c.jn > contacts[strongest].jn) strongest = i;
      if (c.jn > 0) _note(sources[i].$1, this, sources[i].$2, c.push);
    }
    hitPoint = car.pos + contacts[strongest].offset;
    hitNormal = contacts[strongest].wall.normal;
  }

  static Solid? _solidOf(dmg.Obstacle o) => switch (o) {
        _FixedSolid(:final solid) || _HardSide(:final solid) => solid,
        _ => null,
      };

  // Tyres and the panes that roll down keep their shape, and what they touch pushes the cell they sit in.
  List<(Solid, dmg.ContactPoint, V3, Face, double)> _hardSpots(double margin) => [
        for (final (i, w) in car.wheels.indexed)
          if (!w.gone)
            for (final s in _near)
              if (!identical(s, _ground) && !_rolls(s, i))
                for (final (at, face, gap) in _tyre(i).deepest(s))
                  if (gap < margin) (s, _tyres[i], at - car.pos, face, gap),
        for (final (cp, at) in _panes)
          if (!_apart.contains(cp.part))
            for (final s in _near)
              () {
                final off = car.rot.rotate(V3(at[0], at[1], at[2]) - car.com), face = s.face(car.pos + off);
                return (s, cp, off, face, face.distance(car.pos + off));
              }()
      ].where((h) => h.$5 < margin && (h.$5 > -_deepestWall || h.$1.round || h.$2.part.isEmpty)).toList();

  List<(Solid, dmg.ContactPoint, CrashContact)> _hardContacts(double dt) => [
        for (final (s, cp, off, face, gap) in _hardSpots(double.infinity))
          if (gap + car.pointVel(off).dot(face.normal) * dt < 0)
            (s, cp, CrashContact(off, Wall(face.normal, face.offset, friction: s.friction), -gap))
      ];

  // Whether the suspension carries this tyre on a ramp.
  bool _rolls(Solid s, int wheel) {
    if (s is! Road) return false;
    final n = s.face(car.pos + car.rot.rotate(wheelCentre(wheel) - car.com)).normal;
    return n.z > _drivable && car.up.dot(n) > 0.2;
  }

  List<_HardSide> _hardSides() {
    final spots = <Solid, List<(double, dmg.ContactPoint, dmg.Plane, List<double>)>>{};
    for (final (s, cp, _, face, gap) in _hardSpots(_reach)) {
      soft.settle(cp);
      final at = soft.blend(cp, soft.x), n = car.rot.unrotate(face.normal);
      final along = n.x * at[0] + n.y * at[1] + n.z * at[2];
      (spots[s] ??= [])
          .add((gap, cp, dmg.Plane(n.x, n.y, n.z, along - gap, params.v('contact.friction')), [at[0], at[1], at[2]]));
    }
    return [for (final MapEntry(key: s, value: list) in spots.entries) _HardSide(s, list)];
  }

  TyreDisc _tyre(int i) {
    final w = car.wheels[i], sin = math.sin(w.steerAngle), cos = math.cos(w.steerAngle);
    return TyreDisc(w.geom.radius, hubs[i].hub.width, car.pos + car.rot.rotate(wheelCentre(i) - car.com),
        car.rot.rotate(V3(sin, cos, 0)), car.up, car.rot.rotate(V3(cos, -sin, 0)));
  }

  static V3 _manifoldNormal(Solid s, List<(_Touch, Face, double)> hits) {
    var sum = V3.zero;
    for (final (_, f, deep) in hits) {
      sum = sum + f.normal * deep;
    }
    if (s.round && sum.len > 1e-9) return sum.norm;
    return hits.reduce((a, b) => a.$2.normal.dot(sum) >= b.$2.normal.dot(sum) ? a : b).$2.normal;
  }

  void _absorbDrift() {
    final fit = dmg.fitToRest(cage.rest, soft.x, dmg.dentWeights(cage.rest, soft.x));
    final r = Quat(fit.quat[0], fit.quat[1], fit.quat[2], fit.quat[3]).normalized;
    final cp = V3(fit.restCentre[0], fit.restCentre[1], fit.restCentre[2]);
    final cq = V3(fit.centre[0], fit.centre[1], fit.centre[2]);
    car.pos = car.pos + car.rot.rotate(cq + r.rotate(car.com - cp) - car.com);
    car.rot = (car.rot * r).normalized;
    fit.undo(Float64List.fromList(soft.x), soft.x);
    for (final p in _live) {
      fit.undo(Float64List.fromList(p.soft.x), p.soft.x);
    }
  }

  // Of all things touched in a frame only the one that pushed most counts.
  (double, V3, Map<dmg.Part, double>)? _hardestHit() {
    (double, V3, Map<dmg.Part, double>)? best;
    for (final pushes in _pushes.values) {
      final sum = dmg.sumPushes([
        for (final MapEntry(key: (owner, cp), value: j) in pushes.entries) ([j.x, j.y, j.z], owner._spot(cp).xyz)
      ]);
      if (sum == null) continue;
      final own = car.rot.unrotate(V3(sum.way[0], sum.way[1], sum.way[2]));
      final total = dmg.liftedTotal(sum.total, sum.way, own.xyz, car.spec.mass, _frameDt);
      if (best != null && total <= best.$1) continue;
      final parts = <dmg.Part, double>{};
      for (final MapEntry(key: (owner, cp), value: j) in pushes.entries) {
        final mine = identical(owner, this) ? cp : _pointAt(_local(owner._spot(cp)), soft.x);
        for (final part in _partsOf(mine)) {
          parts.update(part, (v) => v + j.len, ifAbsent: () => j.len);
        }
      }
      best = (total, _local(V3(sum.at[0], sum.at[1], sum.at[2])), parts);
    }
    return best;
  }

  V3 _spot(dmg.ContactPoint cp) {
    final l = soft.blend(cp, soft.x);
    return car.pos + car.rot.rotate(V3(l[0], l[1], l[2]) - car.com);
  }

  bool get upsideDown => car.up.z <= -0.9;

  void _runEngine(double dt) {
    final e = engine;
    if (e == null || e.damage <= 0) return;
    _misfire.step(dt, e.damage, car.engine.speed / car.engine.max, _wheelRng.next);
    car.engineCut = e.isDead || _misfire.cut;
  }

  void _hinges(V3 accel, double dt) {
    final a = car.rot.unrotate(accel);
    final blocked = awake ? car.rot.unrotate(hitNormal).x : 0.0;
    for (final d in doors) {
      if (_panels[d.name] case (final edge, final hinge)?) {
        final folded = (_shiftOf(hinge).y - _shiftOf(edge).y).abs() * _foldShare / d.hinge.spec.length;
        d.hinge.raise(math.acos(1 - clamp(folded, 0, 1)));
      }
      switch (d.name) {
        case 'bonnet':
          d.hinge.step(dt, along: -a.y, across: g, speed: car.speed);
        case 'boot':
          d.hinge.step(dt, along: a.y, across: g, speed: car.speed, luck: _wheelRng.next);
        default:
          if (blocked * d.hinge.side > -0.5) {
            d.hinge.step(dt, along: a.y, across: a.x, speed: car.speed, luck: d.rule.sag > 0 ? null : _wheelRng.next);
          }
      }
    }
  }

  final List<double> _paces = [];
  double _breakIn = double.infinity;

  void _feelStop() {
    _paces.add(car.vel.dot(car.forward));
    if (_paces.length <= 3) return;
    if (_breakIn == double.infinity && _paces.removeAt(0) - _paces.last > params.v('glass.stop.loss')) {
      _breakIn = params.v('glass.stop.delay');
    }
    if (_breakIn <= 0) return;
    _breakIn -= _frameDt;
    if (_breakIn <= 0) glass.breakWindscreen(car.time);
  }

  void _frameWork() {
    if (!parked) _feelStop();
    if (awake) {
      glass.frame(soft.x, car.time);
      final dead = params.v('health.deadStrain');
      for (final part in parts) {
        final sum = part.cells.map(_strain.of).fold(0.0, (a, b) => a + b);
        part.damage = part.cells.isEmpty ? 0 : clamp(sum / part.cells.length / dead, 0, 1);
      }
      _freePanels();
    }
    if (awake || _pushes.isNotEmpty) _hitGlass();
    if (_hardestHit() case (final total, final at, final struck)?) {
      for (final e in struck.entries) {
        e.key.peakImpulse = math.max(e.key.peakImpulse, e.value);
      }
      _wheelHits(total);
      _collide(dmg.collisionAmount(total, car.spec.mass, _bounce, _frameDt), at, struck);
    }
    if (_pushes.isNotEmpty) _hitSmall();
    if (awake) _crushSmall();
    _pushes.clear();
  }

  void _collide(double amount, V3 at, Map<dmg.Part, double> pushed) {
    if (amount <= 0) return;
    engine?.hit(at.xyz, amount, _wheelRng.next, upsideDown: upsideDown);
    final outer = pushed.entries.where((e) => !_inner.contains(e.key.name));
    if (outer.isEmpty) return;
    final struck = outer.reduce((a, b) => a.value >= b.value ? a : b).key.name;
    for (final d in doors) {
      if (d.name != struck) continue;
      final push = d.rule.hit(amount, d.hinge.latched, _wheelRng.next, upsideDown: upsideDown);
      if (!d.hinge.spec.lid) d.hinge.wear = d.rule.wear;
      d.hinge.crack(d.rule.ajar);
      if (push == null) continue;
      final lid = panels.where((p) => p.name == d.name && !_shed.contains(p));
      for (final p in lid) {
        p.unlatch();
      }
      d.hinge.open(lid.isEmpty ? push : 0);
    }
  }

  void _wheelHits(double total) {
    for (final (i, hub) in hubs.indexed) {
      if (hub.detached) continue;
      final own = _pushes.values.fold(0.0, (sum, p) => sum + (p[(this, _tyres[i])]?.len ?? 0));
      final depth = _tyreDepth(i);
      final push = own + total * depth / (depth + params.v('wheel.shareScale'));
      if (push > 0) _hurtWheel(i, push / car.spec.mass * params.v('wheel.collisionScale'), dmg.WheelSource.crash);
    }
  }

  void _hurtWheel(int i, double amount, dmg.WheelSource source, {bool holds = false}) {
    final limit = params.v('wheel.breakThreshold');
    final event = dmg.trackerEvent(
        _hubDamage[i], [dmg.wheelAmountModifier(amount, max: limit, current: _hubDamage[i], source: source)],
        max: limit);
    _hubDamage[i] = event.stored;
    final hit = hubs[i].hit(
        dmg.buildWheelEvent(event.after, event.before, limit,
            contact: dmg.wheelContactFlag([amount]), other: dmg.wheelOtherFlag(hasRecords: true)),
        _wheelRng,
        carSpeed2: dmg.bodySpeed2(car.vel.x, car.vel.y, car.vel.z),
        magnitude: dmg.wheelHitMagnitude([amount]),
        containerNoBreak: holds);
    if (hit.broke) _drop(i);
  }

  void blast() {
    for (final (i, hub) in hubs.indexed) {
      if (hub.detached) continue;
      _hurtWheel(i, 200 + 800 * _wheelRng.next(), dmg.WheelSource.blast, holds: _wheelRng.next() >= 0.5);
    }
  }

  V3 wheelCentre(int i) => car.com + car.wheels[i].seat + V3.uz * car.wheels[i].compression;

  // How far another car reaches past the outer face of the tyre.
  double _tyreDepth(int i) {
    if (_others.isEmpty) return 0;
    final w = car.wheels[i], c = wheelCentre(i);
    final r = w.geom.radius, out = (w.geom.left ? -1 : 1) * hubs[i].hub.width / 2;
    final skins = [for (final o in _others) (o, o._skinNow)];
    var depth = 0.0;
    for (final x in [0.0, out]) {
      for (final (y, z) in [(r, 0.0), (-r, 0.0), (0.0, 0.0), (0.7 * r, 0.7 * r), (-0.7 * r, 0.7 * r)]) {
        final p = car.pos + car.rot.rotate(c + V3(x, y, z) - car.com);
        for (final (o, skin) in skins) {
          depth = math.max(depth, -(skin.nearest(o._local(p))?.distance ?? 0));
        }
      }
    }
    return depth;
  }

  void _drop(int i) {
    final w = car.wheels[i], off = car.rot.rotate(wheelCentre(i) - car.com);
    w
      ..gone = true
      ..contact = false;
    final turn = car.rot * Quat.axisAngle(V3.uz, -w.steerAngle), axle = turn.rotate(V3.ux);
    loose.add(LooseWheel(i, w.geom.radius, hubs[i].hub.width, car.pos + off, turn,
        car.pointVel(off) + axle * (w.geom.left ? -1.5 : 1.5) + V3.uz, car.angVel - axle * w.spin));
  }

  double get bodyHealth => dmg.bodyHealth(parts.fold(0.0, (a, p) => a + p.damage) / parts.length);
}

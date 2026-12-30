import 'dart:math' as math;
import 'dart:typed_data';

import '../damage/damage.dart' as dmg;
import '../drive/vec.dart';
import 'pane.dart';
import 'solids.dart';

/// Glass that left its frame at this moment.
class GlassFall {
  final V3 at, vel, out;
  final double area;
  final bool laminated;
  const GlassFall(this.at, this.vel, this.out, this.area, this.laminated);
}

/// Where the car and what it can meet are, for one update.
class GlassScene {
  final V3 pos, com, vel, spin;
  final Quat rot;
  final List<Solid> solids;

  /// The metal of the car in its own frame, three numbers per point.
  final Float64List? metal, facing;

  /// The floor of the cabin: glass that falls inside stays in the car.
  final (V3, V3) cabin;
  GlassScene(this.pos, this.com, this.vel, this.spin, this.rot, this.solids, this.metal, this.facing, this.cabin);

  V3 world(V3 p) => pos + rot.rotate(p - com);
  V3 local(V3 p) => rot.unrotate(p - pos) + com;
  V3 speedAt(V3 world) => vel + spin.cross(world - pos);

  late final _Spots _spots = _Spots(metal!);
}

// Points sorted into cubes, to find the one next to a place without looking at all of them.
class _Spots {
  static const _size = 0.09, _lists = 4096;
  final Float64List x;
  final Int32List _first = Int32List(_lists)..fillRange(0, _lists, -1);
  late final Int32List _next = Int32List(x.length ~/ 3);

  _Spots(this.x) {
    for (var i = 0; i < _next.length; i++) {
      final k = _list(_cube(x[i * 3]), _cube(x[i * 3 + 1]), _cube(x[i * 3 + 2]));
      _next[i] = _first[k];
      _first[k] = i;
    }
  }

  static int _cube(double v) => (v / _size).floor();
  static int _list(int a, int b, int c) => (a * 97 + b * 1553 + c * 31) & (_lists - 1);

  /// Where the nearest point starts in [x], -1 when none is within the size of a cube.
  int nearest(V3 p) {
    final a = _cube(p.x), b = _cube(p.y), c = _cube(p.z);
    var best = _size * _size, at = -1;
    for (var i = a - 1; i <= a + 1; i++) {
      for (var j = b - 1; j <= b + 1; j++) {
        for (var k = c - 1; k <= c + 1; k++) {
          for (var q = _first[_list(i, j, k)]; q >= 0; q = _next[q]) {
            final u = x[q * 3] - p.x, v = x[q * 3 + 1] - p.y, w = x[q * 3 + 2] - p.z, d = u * u + v * v + w * w;
            if (d >= best) continue;
            best = d;
            at = q * 3;
          }
        }
      }
    }
    return at;
  }
}

class _Piece {
  final List<int> shards;
  final V3 home;
  final double reach;
  V3 pos, vel, spin;
  Quat rot;
  final V3 face;
  double still = 0, age = 0;
  bool done = false, inside = false;

  /// A crumb of a lump that burst on the ground. It has no more to do with the car.
  final bool crumb;
  _Piece(this.shards, this.home, this.reach, this.pos, this.vel, this.spin, this.rot, this.face, {this.crumb = false});
}

/// One window of one car. Whole it is a stiff sheet. Broken it is a set of stiff pieces: each stays where its part of the
/// frame is, until the frame has moved too far or nothing holds it any more.
class GlassPane {
  static const _across = 7, _down = 5;

  // How far the frame may leave its shape before the glass cracks, and before a cracked piece lets go (m), and how much
  // it may stretch or squeeze the glass at one place.
  static const _cracks = 0.013, _hangsOn = 0.035, _hangsOnHard = 0.016, _strain = 0.16, _strainHard = 0.05;

  final Pane pane;
  final dmg.GlassWindow? window;
  final List<List<int>> _cells;
  final List<dmg.MountBinding> _ties;
  final Float64List _rest, _now;
  late dmg.RigidFit _fit = dmg.fitToRest(_rest, _now, _even);
  static final List<double> _even = List.filled(_across * _down, 1);

  List<Shard> shards = const [];
  List<List<int>> _clumps = const [];
  late List<V3> _homes;
  late List<double> _drop;
  late List<bool> _held;
  final List<_Piece> _loose = [];
  double _time = 0;

  /// Goes up when the glass breaks into new pieces, and when a piece moves.
  int version = 0, revision = 0;

  /// Sixteen numbers per piece: three rows that take a place on the whole car to where the piece has it, then 1 if that
  /// is in the world and 0 if it is in the frame of the car.
  Float32List table = Float32List(0);
  static const stride = 16;

  GlassPane._(this.pane, this.window, this._cells, this._ties, this._rest) : _now = Float64List.fromList(_rest);

  factory GlassPane(Pane pane, dmg.GlassWindow? window, List<List<int>> cells, Float64List cage) {
    final rest = Float64List(_across * _down * 3), ties = <dmg.MountBinding>[];
    for (var i = 0; i < _across * _down; i++) {
      final p = pane.at(_node(pane, i));
      ties.add(dmg.bindMount(cells, cage, p.xyz)!);
      rest.setAll(i * 3, p.xyz);
    }
    return GlassPane._(pane, window, cells, ties, rest).._follow(cage, settle: true);
  }

  static Spot _node(Pane p, int i) => (
        p.left + (p.right - p.left) * (i % _across) / (_across - 1),
        p.low + (p.high - p.low) * (i ~/ _across) / (_down - 1)
      );

  bool get broken => shards.isNotEmpty;
  int get pieces => _held.length;
  int get left => _held.where((h) => h).length;

  late final Float64List _slip = Float64List(_rest.length);

  // A tie can lie a little beside its cell. [settle] takes that out.
  void _follow(Float64List body, {bool settle = false}) {
    for (final (i, t) in _ties.indexed) {
      final p = dmg.trilinearPoint(dmg.cellCorners(_cells[t.cell], body), t.at.u, t.at.v, t.at.w);
      for (var k = 0; k < 3; k++) {
        if (settle) _slip[i * 3 + k] = _rest[i * 3 + k] - p[k];
        _now[i * 3 + k] = p[k] + _slip[i * 3 + k];
      }
    }
    var w = _even;
    for (var round = 0; round < 4; round++) {
      _fit = dmg.fitToRest(_rest, _now, w);
      w = [for (var i = 0; i < _even.length; i++) 1 / (1 + math.pow(_off(i) / 0.01, 2))];
    }
  }

  static V3 _v(List<double> a, [int i = 0]) => V3(a[i], a[i + 1], a[i + 2]);

  V3 _stiff(V3 p) {
    final d = p - _v(_fit.restCentre), r = _fit.rot;
    return _v(_fit.centre) + V3(_v(r[0]).dot(d), _v(r[1]).dot(d), _v(r[2]).dot(d));
  }

  double _off(int node) => (_v(_now, node * 3) - _stiff(_v(_rest, node * 3))).len;

  // Where the frame takes a place of the pane.
  V3 _taken(Spot s) {
    final x = ((s.$1 - pane.left) / (pane.right - pane.left) * (_across - 1)).clamp(0.0, _across - 1.001),
        y = ((s.$2 - pane.low) / (pane.high - pane.low) * (_down - 1)).clamp(0.0, _down - 1.001);
    final i = x.floor(), j = y.floor(), u = x - i, v = y - j, k = (j * _across + i) * 3;
    V3 d(int o) => _v(_now, o) - _v(_rest, o);
    return pane.at(s) +
        (d(k) * (1 - u) + d(k + 3) * u) * (1 - v) +
        (d(k + _across * 3) * (1 - u) + d(k + _across * 3 + 3) * u) * v;
  }

  void update(Float64List body, GlassScene scene, V3 carried, double dt, math.Random luck,
      {required bool moved, required double blow, required List<GlassFall> falls}) {
    if (moved) _follow(body);
    if (!broken) {
      if (!moved && window?.state != 'destroyed') return;
      final hit = _feels();
      if (hit == null) return;
      _shatter(hit, luck, blow);
      moved = true;
    }
    _time += dt;
    if (moved) _strainOut();
    var fell = false;
    for (final (c, at) in _drop.indexed) {
      if (!_held[c] || _time < at) continue;
      _release(c, scene, carried, luck, falls);
      fell = true;
    }
    if (fell) _checkHold(luck);
    if (moved || fell) _placeHeld();
    var any = moved || fell;
    for (var i = 0; i < _loose.length; i++) {
      final p = _loose[i];
      if (p.done) continue;
      any = true;
      _step(p, scene, dt, luck);
      if (p.shards.isEmpty) _loose.removeAt(i--);
    }
    if (any) revision++;
  }

  // The place where the glass gives in, null while it holds.
  Spot? _feels() {
    var worst = 0, most = 0.0;
    for (var i = 0; i < _even.length; i++) {
      final d = _off(i);
      if (d > most) (worst, most) = (i, d);
    }
    final state = window?.state ?? 'intact';
    if (state == 'intact' && most < _cracks) return null;
    if (state == 'damaged' && !pane.laminated && most < _cracks / 2) return null;
    if (window?.struck case final at?) {
      final r = _fit.rot, d = _v(at) - _v(_fit.centre);
      final home = _v(_fit.restCentre) +
          V3(r[0][0] * d.x + r[1][0] * d.y + r[2][0] * d.z, r[0][1] * d.x + r[1][1] * d.y + r[2][1] * d.z,
              r[0][2] * d.x + r[1][2] * d.y + r[2][2] * d.z);
      return pane.within(pane.flat(home));
    }
    return pane.within(_node(pane, worst));
  }

  void _shatter(Spot hit, math.Random luck, double blow) {
    final aim = pane.laminated ? (hit.$1 * 0.8, hit.$2 * 0.8 + 0.2 * (pane.low + pane.high) / 2) : hit;
    shards = pane.shatter(aim, luck);
    if (window case final w? when w.hits == 0) w.hits = 1;
    final n = shards.fold(0, (a, s) => math.max(a, s.clump + 1));
    _clumps = [for (var c = 0; c < n; c++) []];
    for (final (i, s) in shards.indexed) {
      _clumps[s.clump].add(i);
    }
    _homes = [for (final s in shards) pane.at(s.middle)];
    _held = List.filled(n, true);
    _drop = List.filled(n, double.infinity);
    table = Float32List(shards.length * stride);
    _time = 0;
    version++;
    final hole = pane.laminated ? ((blow - 9) * 0.014).clamp(0.0, 0.3) : 0.0;
    for (final (c, list) in _clumps.indexed) {
      final d = list.map((i) => _far(shards[i].middle, aim)).reduce(math.min);
      if (pane.laminated) {
        if (d < hole * (0.8 + 0.4 * luck.nextDouble())) _drop[c] = 0.02 + 0.25 * luck.nextDouble();
      } else {
        final stays = d > 0.22 && list.any((i) => shards[i].onRim) && luck.nextDouble() < 0.55;
        if (!stays) _drop[c] = d / 5 + 0.35 * math.pow(luck.nextDouble(), 2);
      }
    }
  }

  static double _far(Spot a, Spot b) => math.sqrt((a.$1 - b.$1) * (a.$1 - b.$1) + (a.$2 - b.$2) * (a.$2 - b.$2));

  void _strainOut() {
    final far = pane.laminated ? _hangsOn : _hangsOnHard, much = pane.laminated ? _strain : _strainHard;
    for (final (c, list) in _clumps.indexed) {
      if (!_held[c] || _drop[c] < _time + 0.2) continue;
      final (x, y) = shards[list.first].middle;
      const e = 0.03;
      final a = _taken((x, y)), off = (a - _stiff(pane.at((x, y)))).len;
      double pull(Spot s) => ((_taken(s) - a).len / (pane.at(s) - pane.at((x, y))).len - 1).abs();
      if (off > far || pull((x + e, y)) > much || pull((x, y + e)) > much) _drop[c] = _time + (c % 7) * 0.02;
    }
  }

  // What no longer hangs on to the frame through other pieces has nothing to keep it up.
  void _checkHold(math.Random luck) {
    final safe = List.filled(_clumps.length, false), open = <int>[];
    void keep(int c) {
      if (safe[c] || !_held[c]) return;
      safe[c] = true;
      open.add(c);
    }

    for (final s in shards) {
      if (s.onRim) keep(s.clump);
    }
    while (open.isNotEmpty) {
      for (final i in _clumps[open.removeLast()]) {
        for (final b in shards[i].beside) {
          keep(shards[b].clump);
        }
      }
    }
    for (var c = 0; c < safe.length; c++) {
      if (_held[c] && !safe[c]) _drop[c] = math.min(_drop[c], _time + 0.05 + 0.15 * luck.nextDouble());
    }
  }

  // Three axes on the glass at a place: at rest, or as the frame holds it now.
  List<V3> _axes(Spot s, V3 Function(Spot) at) {
    const e = 0.02;
    final o = at(s), a = (at((s.$1 + e, s.$2)) - o).norm, n = a.cross(at((s.$1, s.$2 + e)) - o).norm;
    return [a, n.cross(a), n];
  }

  // The turn from the first axes to the second, as three rows.
  static List<V3> _rows(List<V3> from, List<V3> to) => [
        for (final e in const [V3.ux, V3.uy, V3.uz])
          from[0] * to[0].dot(e) + from[1] * to[1].dot(e) + from[2] * to[2].dot(e)
      ];

  static Quat _quat(List<V3> r) {
    final t = r[0].x + r[1].y + r[2].z;
    if (t > 0) return Quat(1 + t, r[2].y - r[1].z, r[0].z - r[2].x, r[1].x - r[0].y).normalized;
    if (r[0].x > r[1].y && r[0].x > r[2].z) {
      return Quat(r[2].y - r[1].z, 1 + r[0].x - r[1].y - r[2].z, r[0].y + r[1].x, r[0].z + r[2].x).normalized;
    }
    if (r[1].y > r[2].z) {
      return Quat(r[0].z - r[2].x, r[0].y + r[1].x, 1 + r[1].y - r[0].x - r[2].z, r[1].z + r[2].y).normalized;
    }
    return Quat(r[1].x - r[0].y, r[0].z + r[2].x, r[1].z + r[2].y, 1 + r[2].z - r[0].x - r[1].y).normalized;
  }

  void _write(int shard, List<V3> rows, V3 home, V3 to, bool world) {
    for (var q = 0; q < 3; q++) {
      final o = shard * stride + q * 4, r = rows[q];
      table[o] = r.x;
      table[o + 1] = r.y;
      table[o + 2] = r.z;
      table[o + 3] = to.xyz[q] - r.dot(home);
    }
    table[shard * stride + 12] = world ? 1 : 0;
  }

  void _placeHeld() {
    for (final (c, list) in _clumps.indexed) {
      if (!_held[c]) continue;
      for (final i in list) {
        final s = shards[i].middle;
        _write(i, _rows(_axes(s, pane.at), _axes(s, _taken)), _homes[i], _taken(s), false);
      }
    }
  }

  void _release(int c, GlassScene scene, V3 carried, math.Random luck, List<GlassFall> falls) {
    _held[c] = false;
    final list = _clumps[c], s = shards[list.first].middle;
    var home = V3.zero, now = V3.zero, area = 0.0;
    for (final i in list) {
      home = home + _homes[i] * (1 / list.length);
      now = now + _taken(shards[i].middle) * (1 / list.length);
      area += shards[i].area;
    }
    final turn = scene.rot * _quat(_rows(_axes(s, pane.at), _axes(s, _taken)));
    double wild(double v) => (luck.nextDouble() - 0.5) * 2 * v;
    final out = turn.rotate(pane.normalAt(s)), at = scene.world(now);
    final vel = scene.speedAt(at) * 0.35 + carried * 0.65 + out * wild(0.5) + V3(wild(0.4), wild(0.4), wild(0.3));
    _loose.add(
        _Piece([...list], home, _reachOf(list, home), at, vel, V3(wild(4), wild(4), wild(4)), turn, pane.normalAt(s)));
    falls.add(GlassFall(at, vel, out, area, pane.laminated));
  }

  double _reachOf(List<int> list, V3 home) => [
        for (final i in list)
          for (final c in shards[i].corners) (pane.at(c) - home).len
      ].reduce(math.max);

  static const _thick = 0.003, _tooDeep = 0.25;

  void _step(_Piece p, GlassScene scene, double dt, math.Random luck) {
    p.age += dt;
    p.vel = (p.vel - V3.uz * (g * dt)) * math.exp(-0.25 * dt);
    p.pos = p.pos + p.vel * dt;
    p.rot = p.rot.integrate(p.spin, dt);
    var n = p.rot.rotate(p.face), hard = 0.0, touching = false;
    void meet(V3 normal, double gap, V3 speed, double grip) {
      if (gap >= 0) return;
      touching = true;
      p.pos = p.pos - normal * gap;
      final v = p.vel - speed, into = v.dot(normal);
      if (into >= 0) return;
      hard = math.max(hard, -into);
      final slide = v - normal * into;
      p.vel = speed + slide * math.exp(-grip * dt) * (1 - 0.35 * math.min(1, -into)) - normal * (into * 0.18);
      final flat = n.dot(normal) < 0 ? -normal : normal, turn = n.cross(flat);
      p.spin = p.spin * 0.6 + turn * (6 * math.min(1.0, p.vel.len + 0.4));
    }

    double lying(V3 normal) => p.reach * math.sqrt(math.max(0, 1 - math.pow(n.dot(normal), 2))) * 0.8 + _thick;
    for (final s in scene.solids) {
      if (!s.near(p.pos, p.reach)) continue;
      final f = s.face(p.pos), gap = f.distance(p.pos);
      if (gap > -_tooDeep) meet(f.normal, gap - lying(f.normal), V3.zero, 4);
    }
    if (!p.crumb) _meetCar(p, scene, meet, lying);
    if (p.inside) return;
    final low = p.pos.z - lying(V3.uz);
    if (low < 0) {
      meet(V3.uz, low, V3.zero, 5);
      n = p.rot.rotate(p.face);
      final up = n.z < 0 ? -V3.uz : V3.uz, tilt = n.cross(up);
      p.rot = p.rot.integrate(tilt * 10, dt);
      if (!pane.laminated && p.shards.length > 1 && hard > 1.2) return _crumble(p, luck);
    }
    final rests = touching && p.vel.len < 0.12 && n.z.abs() > 0.995;
    p.still = rests ? p.still + dt : 0;
    if (p.still > 0.15 || p.age > 12) {
      p.done = true;
      p.pos = V3(p.pos.x, p.pos.y, math.max(p.pos.z, 0.002 + 0.0015 * luck.nextDouble()));
    }
    _writeLoose(p, null);
  }

  void _writeLoose(_Piece p, GlassScene? inside) {
    final turn = inside == null ? p.rot : inside.rot.conj * p.rot, to = inside == null ? p.pos : inside.local(p.pos);
    final x = turn.rotate(V3.ux), y = turn.rotate(V3.uy), z = turn.rotate(V3.uz);
    final rows = [V3(x.x, y.x, z.x), V3(x.y, y.y, z.y), V3(x.z, y.z, z.z)];
    for (final i in p.shards) {
      _write(i, rows, p.home, to, inside == null);
    }
  }

  // Hardened glass falls in lumps that burst on the ground.
  void _crumble(_Piece p, math.Random luck) {
    double wild(double v) => (luck.nextDouble() - 0.5) * 2 * v;
    for (final i in p.shards) {
      final at = p.pos + p.rot.rotate(_homes[i] - p.home), away = (at - p.pos).norm;
      _loose.add(_Piece(
          [i],
          _homes[i],
          _reachOf([i], _homes[i]),
          V3(at.x, at.y, math.max(at.z, 0.01)),
          p.vel * 0.8 + away * 0.5 + V3(wild(0.6), wild(0.6), 0.3 + luck.nextDouble() * 0.9),
          V3(wild(12), wild(12), wild(12)),
          p.rot,
          p.face,
          crumb: true));
    }
    p.shards.clear();
  }

  void _meetCar(_Piece p, GlassScene scene, void Function(V3, double, V3, double) meet, double Function(V3) lying) {
    final l = scene.local(p.pos);
    final (lo, hi) = scene.cabin;
    if (l.x > lo.x && l.x < hi.x && l.y > lo.y && l.y < hi.y && l.z < lo.z && l.z > lo.z - 0.5) {
      p.inside = p.done = true;
      p.pos = scene.world(V3(l.x, l.y, lo.z - 0.02));
      return _writeLoose(p, scene);
    }
    final x = scene.metal, n = scene.facing;
    if (x == null || n == null || l.len > 4) return;
    final at = scene._spots.nearest(l);
    if (at < 0) return;
    final normal = scene.rot.rotate(_v(n, at)), gap = (p.pos - scene.world(_v(x, at))).dot(normal);
    if (gap > -0.06) meet(normal, gap - math.min(lying(normal), 0.03), scene.speedAt(p.pos), 2.5);
  }
}

/// All the windows of one car.
class Glazing {
  final List<GlassPane> panes;
  final math.Random _luck;
  final List<GlassFall> falls = [];
  V3? _carried;
  int _seen = -1;

  Glazing(this.panes, {int seed = 1}) : _luck = math.Random(seed);

  void update(Float64List body, int bodyRevision, GlassScene scene, double blow, double dt) {
    // Glass still has the speed the car had just before the hit.
    final was = _carried ?? scene.vel;
    _carried = was + (scene.vel - was) * math.min(1, dt / 0.08);
    final moved = _seen != bodyRevision;
    _seen = bodyRevision;
    falls.clear();
    for (final p in panes) {
      p.update(body, scene, _carried!, dt, _luck, moved: moved, blow: blow, falls: falls);
    }
  }
}

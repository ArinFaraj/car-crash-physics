import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:car_crash_physics/damage.dart';

/// Writes the tables of three made-up cars to data/.
void main() {
  final out = Tables();
  for (final c in [sedan, hatch, suv]) {
    _writeDriving(out, c);
    _Body(c).write(out);
  }
  _writeTyres(out);
  out.save('data');
}

typedef P3 = List<double>;

class Tables {
  final Map<String, List<Map<String, Object>>> _rows = {};

  void add(String file, Map<String, Object> row) => (_rows[file] ??= []).add(row);

  void save(String dir) {
    Directory(dir).createSync(recursive: true);
    for (final MapEntry(key: file, value: rows) in _rows.entries) {
      final head = {for (final r in rows) ...r.keys}.toList();
      final text = [head.join('\t'), for (final r in rows) head.map((k) => _text(r[k])).join('\t')].join('\n');
      File('$dir/$file.tsv').writeAsStringSync('$text\n');
    }
  }

  static String _text(Object? v) => switch (v) {
        null => '',
        double() => v == 0 ? '0' : _short(v),
        List() => v.map(_text).join(' '),
        _ => '$v',
      };

  static String _short(double v) => double.parse(v.toStringAsPrecision(7)).toString();
}

class CarPlan {
  final String name, shape;
  final double mass, ahead, behind, width, height, clearance, wheelbase, radius, tyreWidth, track;
  final double belt, cowl, screen, back, rearGlass, nose, tail, roofWidth, doorF, doorB, mirrorY, mirrorZ;
  final bool fourDoors, lid;
  final Map<String, Object> handling, detail;
  const CarPlan(this.name, this.shape,
      {required this.mass,
      required this.ahead,
      required this.behind,
      required this.width,
      required this.height,
      required this.clearance,
      required this.wheelbase,
      required this.radius,
      required this.tyreWidth,
      required this.track,
      required this.belt,
      required this.cowl,
      required this.screen,
      required this.back,
      required this.rearGlass,
      required this.nose,
      required this.tail,
      required this.roofWidth,
      required this.doorF,
      required this.doorB,
      required this.mirrorY,
      required this.mirrorZ,
      required this.fourDoors,
      required this.lid,
      required this.handling,
      required this.detail});

  double get length => wheelbase + ahead + behind;
}

// Sizes measured on the models in web/cars, so what is drawn is what collides. Heights stand above the ground, places
// along the car count from the middle between the axles.
const sedan = CarPlan('sedan', 'sedan',
    mass: 1550,
    ahead: 0.95,
    behind: 1.23,
    width: 1.92,
    height: 1.49,
    clearance: 0.2,
    wheelbase: 2.92,
    radius: 0.35,
    tyreWidth: 0.23,
    track: 1.65,
    belt: 1.06,
    cowl: 0.72,
    screen: 0.16,
    back: -1.95,
    rearGlass: -1.1,
    nose: 0.83,
    tail: 1.05,
    roofWidth: 0.72,
    doorF: 0.83,
    doorB: -0.27,
    mirrorY: 0.38,
    mirrorZ: 1.1,
    fourDoors: true,
    lid: true,
    handling: {
      'torque_nm': 320,
      'gears_fwd': 5,
      'gear_ratios': '-3.0 3.2 1.95 1.35 1.0 0.8',
      'gearbox_max_speed_ms': 66,
      'drive_bias_front': 0,
      'traction_bias': 0.49,
      'steer_lock_deg': 38,
    },
    detail: {
      'dr_ramp': 0.4,
      'dr_max': 0.4,
      'dr_acc': 1,
      'free_engine': 1
    });

const hatch = CarPlan('hatch', 'compact',
    mass: 1250,
    ahead: 0.84,
    behind: 0.78,
    width: 1.8,
    height: 1.4,
    clearance: 0.18,
    wheelbase: 2.7,
    radius: 0.345,
    tyreWidth: 0.23,
    track: 1.54,
    belt: 0.97,
    cowl: 1.0,
    screen: 0.2,
    back: -1.98,
    rearGlass: -1.55,
    nose: 0.8,
    tail: 0.98,
    roofWidth: 0.75,
    doorF: 0.84,
    doorB: -0.2,
    mirrorY: 0.73,
    mirrorZ: 1.0,
    fourDoors: true,
    lid: false,
    handling: {
      'torque_nm': 190,
      'gears_fwd': 5,
      'gear_ratios': '-3.2 3.5 2.1 1.45 1.1 0.88',
      'gearbox_max_speed_ms': 55,
      'drive_bias_front': 1,
      'traction_bias': 0.5,
      'steer_lock_deg': 37,
    },
    detail: {
      'df_ramp': 0.2,
      'df_max': 0.2,
      'df_acc': 1,
      'free_engine': 0
    });

const suv = CarPlan('suv', 'suv',
    mass: 2150,
    ahead: 0.86,
    behind: 1.0,
    width: 1.95,
    height: 1.62,
    clearance: 0.29,
    wheelbase: 2.96,
    radius: 0.4,
    tyreWidth: 0.26,
    track: 1.68,
    belt: 1.11,
    cowl: 0.98,
    screen: 0.2,
    back: -2.3,
    rearGlass: -1.9,
    nose: 0.95,
    tail: 1.1,
    roofWidth: 0.74,
    doorF: 0.83,
    doorB: -0.23,
    mirrorY: 0.68,
    mirrorZ: 1.13,
    fourDoors: true,
    lid: false,
    handling: {
      'torque_nm': 480,
      'gears_fwd': 6,
      'gear_ratios': '-3.4 4.0 2.4 1.55 1.15 0.85 0.7',
      'gearbox_max_speed_ms': 60,
      'drive_bias_front': 0.4,
      'traction_bias': 0.5,
      'steer_lock_deg': 36,
    },
    detail: {
      'dc_lock': 1,
      'df_ramp': 0.2,
      'df_max': 0.2,
      'df_acc': 1,
      'dr_ramp': 0.4,
      'dr_max': 0.4,
      'dr_acc': 1,
      'free_engine': 1
    });

void _writeDriving(Tables out, CarPlan c) {
  out.add('vehicle_registry', {
    'model': c.name,
    'cls': c.shape,
    'handling': c.name,
    'tyre_front': 'road',
    'tyre_rear': 'road',
  });
  out.add('handling', {
    'handling': c.name,
    'class': c.shape,
    'mass_kg': c.mass,
    'com_x': 0,
    'com_y': 0,
    'com_z': 0,
    'inertia_mult': '1 1 1',
    'drag_coeff': 0.0005,
    'linear_c': 0.01,
    'linear_v': 0.01,
    'final_drive': -1,
    'upshift_delay': 0.3,
    'downshift_delay': 0.1,
    'electric': 'False',
    'engine_braking': 70,
    'rev_rate': 6200,
    'rev_rate_engaged': 6200,
    'engine_inertia': 0.2,
    'torque_curve': '0:0 800:0.6 1500:0.8 2500:0.92 3500:1 4500:0.98 5500:0.88 6200:0.76',
    'brake_force': 0.45,
    'brake_bias': 0.55,
    'abs_bias': 0.5,
    'handbrake_force': 0.4,
    'low_speed_traction_loss': 0.8,
    'wheel_mass': 20,
    'front_diff_ramp': 0,
    'rear_diff_ramp': 0,
    'rear_diff_locked': 'False',
    'tyre_front': 'road',
    'tyre_rear': 'road',
    for (final a in ['f', 'r']) ...{
      'comp_damp_$a': 0.3,
      'rebound_damp_$a': 0.55,
      'upper_$a': 0.12,
      'lower_$a': -0.16,
      'raise_$a': 0,
      'arb_$a': a == 'f' ? 0.06 : 0.03,
      'roll_centre_$a': 0,
      'roll_arm_$a': 0.7,
      'pitch_arm_$a': 0.4,
    },
    'downforce_max_speed': 85,
    'downforce_bias': 0.45,
    'downforce_max_scale': 0.5,
    ...c.handling,
  });
  out.add('handling_detail', {
    'handling': c.name,
    'clutch_kin': 0.85,
    'clutch_static': 3.5,
    'clutch_close': 1.2,
    'clutch_open': 2.3,
    'clutch_delay': 0,
    'clutch_exp_launch': 1.7,
    'clutch_exp_full': 0.35,
    'rev_thr_mult': 0.9,
    'launch_gain': 5,
    'launch_surface': 0.8,
    'launch_pitch': 3,
    'shift_blend_first': 0.5,
    'shift_blend_gear': 0.45,
    'slide_cap': 0.35,
    'slide_cap_full': 0,
    'tyre_squash': 0.13,
    'tyre_soft': 0.7,
    'eng_match_gain': 1,
    'fast_reb_f': 0.5,
    'fast_reb_v_f': 0.7,
    'fast_reb_r': 0.3,
    'fast_reb_v_r': 0.7,
    'air_pitch': 0.8,
    'air_roll': 0.5,
    'air_yaw': 0.8,
    'air_pitch_cap': 1,
    'air_roll_cap': 1,
    'air_yaw_cap': 1,
    ...c.detail,
  });
  out.add('wheel_sizes', {
    'model': c.name,
    'rim_ratio': 0.68,
    'front_tyre_radius_m': c.radius,
    'rear_tyre_radius_m': c.radius,
    'front_width_mm': c.tyreWidth * 1000,
    'rear_width_mm': c.tyreWidth * 1000,
  });
  out.add('vehicle_collision',
      {'vehicle': c.name, 'chassis_box': '[${c.width},${c.length},${c.height - c.clearance}]', 'wheel_r': c.radius});
  final k = c.mass / 12, l2 = c.length * c.length, w2 = c.width * c.width, h2 = c.height * c.height;
  out.add('vehicle_inertia',
      {'model': c.name, 'ix_pitch': k * (l2 + h2), 'iy_roll': 0.75 * k * (w2 + h2), 'iz_yaw': k * (l2 + w2)});
  out.add('performance', {'model': c.name, 'class': c.shape});
}

void _writeTyres(Tables out) {
  for (final key in ['road', 'default']) {
    out.add('tyres', {
      'key': key,
      'road_peak_angle': 7,
      'road_limit_angle': 65,
      'road_side_mult': 1,
      'road_peak_ratio': 0.25,
      'road_limit_ratio': 1.6,
      'road_long_mult': 1,
      'road_peak_grip': 1.5,
      'road_slide_grip': 1.35,
      'off_peak_angle': 9,
      'off_limit_angle': 45,
      'off_side_mult': 1,
      'off_peak_ratio': 0.4,
      'off_limit_ratio': 1,
      'off_long_mult': 1,
      'off_peak_grip': 1.1,
      'off_slide_grip': 1.1,
      'road_grip_loss': 0.2,
      'road_rolling_drag': 0.2,
      'road_wet_loss': 0.25,
      'off_grip_loss': 0.7,
      'load_sensitivity': 0.1,
      'load_stability': 0.15,
      'load_shape_scale': 0,
      'damage_shape_scale': 1,
      'damage_grip_scale': 1,
      'puncture_loss': 0.3,
      'burst_loss': 0.5,
      'speed_stiffness': 0,
      'speed_stiffness_cap': 5,
    });
  }
}

typedef Sheet = P3 Function(double u, double v);

class _Steel {
  static const quad = [1e9, 0.03, 0.05, 0.01, 0.5, 0.0], fold = 5e-8, twist = 2e-8, foldYield = [0.005, 0.5, 5000.0];
}

class _Plastic {
  static const quad = [1e6, 0.03, 0.3, 0.1, 0.5, 10000.0], fold = 5e-5, twist = 2e-5, foldYield = [0.1, 0.5, 10000.0];
}

class _Body {
  static const _across = 4, _along = 10, _up = 3, _mirror = 5;
  final CarPlan c;
  late final double ground = -0.28 - c.radius, belly = ground + c.clearance, top = ground + c.height;
  late final double axleF = c.wheelbase / 2, axleR = -c.wheelbase / 2, wheelZ = -0.28;
  late final double half = c.width / 2, front = axleF + c.ahead, rear = axleR - c.behind;
  late final double belt = ground + c.belt, nose = ground + c.nose, tail = ground + c.tail;
  late final double cowl = c.cowl, roofF = c.screen, deck = c.back, roofB = c.rearGlass;
  late final double doorF = c.doorF, doorB = c.doorB, mirrorY = c.mirrorY, mirrorZ = ground + c.mirrorZ;
  final Float64List nodes = Float64List(_across * _along * _up * 3);
  final List<List<int>> cells = [];
  late final double Function(double) _line = _through([
    (rear, tail),
    (deck, belt),
    (roofB, top - 0.035),
    (roofF, top - 0.02),
    (cowl, belt),
    (front, nose),
  ]);

  _Body(this.c) {
    _cage();
  }

  static double Function(double) _through(List<(double, double)> p) => (x) {
        for (var i = 1; i < p.length; i++) {
          if (x > p[i].$1 && i < p.length - 1) continue;
          final t = ((x - p[i - 1].$1) / (p[i].$1 - p[i - 1].$1)).clamp(0.0, 1.0);
          return p[i - 1].$2 + (p[i].$2 - p[i - 1].$2) * t;
        }
        return p.last.$2;
      };

  double _side(double z) => half * (z <= belt ? 1 : 0.9 + (c.roofWidth - 0.9) * (z - belt) / (top - belt));

  static int _node(int a, int b, int up) => (a * _across + b) * _up + up;

  // Cell corner i takes the far side along the car with bit 2, the left side with bit 1 and the upper one with bit 0.
  void _cage() {
    final from = rear - 0.03, to = front + 0.03, wall = math.max(cowl, mirrorY + 0.3), last = axleR + 0.1;
    final y = [
      from,
      (from + last) / 2,
      last,
      last + (mirrorY - last) / 3,
      last + (mirrorY - last) * 2 / 3,
      mirrorY,
      wall,
      wall + (to - wall) * 0.36,
      wall + (to - wall) * 0.7,
      to
    ];
    final roof = [for (final at in y) _line(at) + 0.03];
    for (var i = 0; i < 400; i++) {
      final at = from + (to - from) * i / 399, k = math.min(y.lastIndexWhere((v) => v <= at + 1e-9), y.length - 2);
      final t = (at - y[k]) / (y[k + 1] - y[k]), short = _line(at) + 0.03 - (roof[k] + (roof[k + 1] - roof[k]) * t);
      if (short > 0) {
        roof[k] += short;
        roof[k + 1] += short;
      }
    }
    for (var a = 0; a < _along; a++) {
      final low = belly - 0.03, middle = a == _mirror ? mirrorZ : low + (roof[a] - low) * 0.5;
      for (var b = 0; b < _across; b++) {
        for (var up = 0; up < _up; up++) {
          final wide = half + (a == _mirror && up == 1 ? 0.3 : 0.04);
          final x = [wide, half * 0.4, -half * 0.4, -wide][b];
          nodes.setAll(_node(a, b, up) * 3, [
            x,
            y[a],
            [low, middle, roof[a]][up]
          ]);
        }
      }
    }
    for (var a = 0; a < _along - 1; a++) {
      for (var b = 0; b < _across - 1; b++) {
        for (var up = 0; up < _up - 1; up++) {
          cells.add([for (var k = 0; k < 8; k++) _node(a + (k >> 2 & 1), b + (k >> 1 & 1), up + (k & 1))]);
        }
      }
    }
  }

  MountBinding _tie(P3 p) {
    final m = bindMount(cells, nodes, p)!;
    if (m.at.residual > 1e-6) throw StateError('${c.name}: $p lies outside the cage by ${math.sqrt(m.at.residual)}');
    return m;
  }

  List<int> _at(P3 p, int steps) {
    final m = _tie(p);
    return [
      m.cell,
      for (final u in [m.at.u, m.at.v, m.at.w]) (u * steps).round()
    ];
  }

  void write(Tables out) {
    _writeCage(out);
    _writeShell(out);
    _writePanels(out);
    _writeSmall(out);
    out.add('vehicle_geometry', {
      'model': c.name,
      for (final (w, x, y) in [('lf', -1, axleF), ('rf', 1, axleF), ('lr', -1, axleR), ('rr', 1, axleR)]) ...{
        '${w}_x': x * c.track / 2,
        '${w}_y': y,
        '${w}_z': wheelZ,
      },
      'wheel_radius_front_m': c.radius,
      'wheel_radius_rear_m': c.radius,
      'wheel_bound_width_front_m': c.tyreWidth,
      'wheel_bound_width_rear_m': c.tyreWidth,
      'ground_z_m': ground,
      'chassis_box_min_x': -half,
      'chassis_box_min_y': rear,
      'chassis_box_min_z': belly,
      'chassis_box_max_x': half,
      'chassis_box_max_y': front,
      'chassis_box_max_z': top,
      'chassis_box_centre_z': (belly + top) / 2,
      'perf_mass_kg': c.mass,
    });
    out.add('engine_bones', {'car': c.name, 'x': 0.0, 'y': axleF + 0.2, 'z': 0.0});
    out.add('hinged_masses',
        {'vehicle': c.name, 'door_front': 28, 'door_rear': c.fourDoors ? 24 : '', 'bonnet': 20, 'boot': 18});
  }

  void _writeCage(Tables out) {
    out.add('cage_cars', {
      'vehicle': c.name,
      'lattice_mass_kg': c.mass,
      'damage_map_scale': 0.6,
      'damage_offset_scale': 1,
      'body_nodes': nodes.length ~/ 3,
      'body_cells': cells.length,
    });
    for (var i = 0; i < nodes.length ~/ 3; i++) {
      out.add('lattice_body_cage',
          {'vehicle': c.name, 'kind': 'v', 'index': i, for (var k = 0; k < 3; k++) 'f$k': nodes[i * 3 + k]});
    }
    int cell(int a, int b, int up) => a < 0 || b < 0 || up < 0 || a >= _along - 1 || b >= _across - 1 || up >= _up - 1
        ? -1
        : (a * (_across - 1) + b) * (_up - 1) + up;
    for (final (i, corners) in cells.indexed) {
      final up = i % (_up - 1), b = i ~/ (_up - 1) % (_across - 1), a = i ~/ ((_up - 1) * (_across - 1));
      final beside = [
        cell(a - 1, b, up),
        cell(a + 1, b, up),
        cell(a, b - 1, up),
        cell(a, b + 1, up),
        cell(a, b, up - 1),
        cell(a, b, up + 1)
      ];
      out.add('lattice_body_cage', {
        'vehicle': c.name,
        'kind': 'c',
        'index': i,
        for (final (k, v) in [...corners, ...beside].indexed) 'f$k': v,
      });
      out.add('hex_cells', {
        'vehicle': c.name,
        'cell': i,
        for (var k = 0; k < 8; k++) 'c$k': corners[k],
        'volume': _volume(corners),
        'young': 1e6 * _strength(a, b, up),
        'density': _density(a, b, up),
        'nu': 0.0075,
        'zeta': 1,
        'yield': 0.01,
        'yield_max': 2,
        'creep': 10000,
      });
    }
    out.add('body_folds', {
      'vehicle': '',
      for (var i = 0; i < 6; i++) 'n$i': '',
      'length': '',
      'rest': '',
      'compliance': '',
      'yield': '',
      'yield_max': '',
      'creep': ''
    });
  }

  // The nose and the tail give way, the cabin holds. The engine sits low in the middle of the second cell behind the nose.
  // The front is matched to full width barrier tests of real cars, which stay about (km/h - 8) / 107 metres shorter:
  // 0.2 m from 30 km/h, 0.45 m from 56. Its top is as strong as its bottom, a weaker top folds over at town speeds.
  static bool _engine(int a, int b, int up) => a == 7 && b == 1 && up == 0;
  static double _strength(int a, int b, int up) {
    if (_engine(a, b, up)) return 99;
    final along = const [13.0, 22.0, 90.0, 90.0, 90.0, 90.0, 60.0, 30.0, 16.0][a];
    final level = a >= 6 ? (up == 1 ? 1.0 : 0.8) : (up == 1 ? 0.5 : 1.0);
    return along * level * (along > 50 && b != 1 ? 0.6 : 1);
  }

  static double _density(int a, int b, int up) => _engine(a, b, up) ? 5 : (up == 1 ? 0.5 : 1.2);

  double _volume(List<int> cell) {
    final x = cellCorners(cell, nodes);
    var sum = 0.0;
    for (final u in [0.2113, 0.7887]) {
      for (final v in [0.2113, 0.7887]) {
        for (final w in [0.2113, 0.7887]) {
          final j = trilinearJacobian(x, u, v, w);
          sum += _dot(j[0], _cross(j[1], j[2])) / 8;
        }
      }
    }
    return sum;
  }

  void _writeShell(Tables out) {
    final parts = <String, (List<int>, List<int>)>{};
    void sheet(String part, int nu, int nv, Sheet f) {
      final (verts, triangles) = parts[part] ??= ([], []);
      final base = verts.length ~/ 4;
      for (var i = 0; i <= nu; i++) {
        for (var j = 0; j <= nv; j++) {
          verts.addAll(_at(f(i / nu, j / nv), 999));
        }
      }
      for (var i = 0; i < nu; i++) {
        for (var j = 0; j < nv; j++) {
          final a = base + i * (nv + 1) + j, b = a + nv + 1;
          triangles.addAll([a, a + 1, b + 1, a, b + 1, b]);
        }
      }
    }

    final sill = belly + 0.12, arch = c.radius * 1.14;
    sheet('chassis', 8, 3, (u, v) => [_mix(-0.9, 0.9, v) * half, _mix(rear + 0.1, front - 0.15, u), belly]);
    sheet('chassis', 3, 3,
        (u, v) => [_mix(-1, 1, v) * (_side(top) - 0.03), _mix(roofB, roofF, u), _line(_mix(roofB, roofF, u))]);
    sheet('chassis', 2, 2, (u, v) => [_mix(-0.6, 0.6, v) * half, front - 0.25, _mix(belly + 0.05, nose - 0.06, u)]);
    sheet('chassis', 2, 2, (u, v) => [_mix(-0.6, 0.6, v) * half, rear + 0.2, _mix(belly + 0.05, tail - 0.06, u)]);
    sheet('chassis', 1, 2, (u, v) => [_mix(-0.5, 0.5, v) * half, front - 0.03, _mix(nose - 0.17, nose - 0.02, u)]);
    sheet('chassis', 1, 3, (u, v) => [_mix(-0.95, 0.95, v) * half, rear + 0.02, _mix(tail - 0.24, tail - 0.02, u)]);
    final rearDoor = c.fourDoors ? axleR + arch : doorB;
    for (final s in [-1.0, 1.0]) {
      sheet('chassis', 4, 1, (u, v) => [s * half * 0.98, _mix(axleR + arch, axleF - arch, u), _mix(belly, sill, v)]);
      sheet('chassis', 5, 2, (u, v) {
        final y = _mix(rear + 0.05, rearDoor, u),
            low = (y - axleR).abs() < arch ? wheelZ + math.sqrt(arch * arch - (y - axleR) * (y - axleR)) : sill;
        return [s * half * (y < rear + 0.3 ? 0.95 : 0.99), y, _mix(low, math.min(belt, _line(y)) - 0.01, v)];
      });
    }
    if (!c.lid) {
      sheet('chassis', 2, 3,
          (u, v) => [_mix(-0.9, 0.9, v) * half, _mix(rear + 0.02, deck, u), _line(_mix(rear + 0.02, deck, u))]);
    }
    for (final p in _panels) {
      sheet(p.name, p.nu * 2, p.nv * 2, p.at);
    }
    if (c.lid) {
      sheet('boot', 3, 4,
          (u, v) => [_mix(-0.85, 0.85, v) * half, _mix(rear + 0.02, deck, u), _line(_mix(rear + 0.02, deck, u))]);
    }
    for (final (s, n, w) in [(-1.0, 'dside', 'l'), (1.0, 'pside', 'r')]) {
      sheet('door_${n}_f', 3, 3, (u, v) => [s * half, _mix(doorB, doorF, u), _mix(sill, belt, v)]);
      if (c.fourDoors) sheet('door_${n}_r', 3, 3, (u, v) => [s * half, _mix(rearDoor, doorB, u), _mix(sill, belt, v)]);
      sheet('headlightcase_${w}f', 1, 1,
          (u, v) => [s * _mix(0.5, 0.86, v) * half, front - 0.02, _mix(nose - 0.17, nose - 0.02, u)]);
      sheet('mirror_$w', 1, 1,
          (u, v) => [s * _mix(half + 0.02, half + 0.16, u), mirrorY + 0.03, mirrorZ + _mix(-0.05, 0.05, v)]);
      sheet('mirror_$w', 1, 1,
          (u, v) => [s * (half + 0.16), mirrorY + _mix(-0.03, 0.03, u), mirrorZ + _mix(-0.05, 0.05, v)]);
    }
    for (final g in _glass) {
      sheet(g.name, 2, 3, g.at);
      out.add(
          'glass_windows', {'vehicle': c.name, 'window': g.name, 'cols': g.cols, 'rows': g.rows, 'pane_mass': g.mass});
      if (!g.bound) continue;
      for (var j = 0; j < g.rows; j++) {
        for (var i = 0; i < g.cols; i++) {
          final at = _at(g.at(j / (g.rows - 1), i / (g.cols - 1)), 65535);
          out.add('window_lattice',
              {'vehicle': c.name, 'kind': 'p', 'name': g.name, for (final (k, v) in at.indexed) 'f$k': v});
        }
      }
    }
    for (final MapEntry(key: part, value: (verts, triangles)) in parts.entries) {
      out.add('collision_mesh', {'vehicle': c.name, 'part': part, 'verts': verts, 'triangles': triangles});
    }
  }

  late final List<_Pane> _glass = [
    _Pane('windscreen', 13, 7, 9, true, (u, v) {
      final y = _mix(cowl - 0.02, roofF, u), z = _line(y);
      return [_mix(-1, 1, v) * (_side(z) - 0.06), y, z];
    }),
    _Pane('windscreen_r', 13, 7, 7, true, (u, v) {
      final y = _mix(deck + 0.02, roofB, u), z = _line(y);
      return [_mix(-1, 1, v) * (_side(z) - 0.06), y, z];
    }),
    for (final (s, n) in [(-1.0, 'l'), (1.0, 'r')]) ...[
      _Pane('window_${n}f', 7, 5, 3, false, _pane(s, doorB + 0.03, cowl)),
      if (c.fourDoors)
        _Pane('window_${n}r', 7, 5, 3, false, _pane(s, math.max(axleR + 0.02, roofB - 0.05), doorB - 0.03)),
    ],
  ];

  // A side window ends where the roof line comes down to it. The door skin stands 3 cm further out than the pane.
  Sheet _pane(double s, double from, double to) => (u, v) {
        final z = _mix(belt + 0.01, top - 0.09, u);
        final edge = to > roofF ? _mix(cowl, roofF, (z + 0.03 - belt) / (top - belt)) : to;
        return [s * (_side(z) - 0.03), _mix(from, math.min(to, edge) - 0.02, v), z];
      };

  late final List<_Sheet> _panels = [
    _Sheet('bonnet', 4, 4, 20, 0, true, (u, v) {
      final y = _mix(cowl + 0.02, front - 0.05, u);
      return [_mix(0.8, -0.8, v) * half, y, _line(y)];
    }, const [(0.03, 0.08, 20000), (0.03, 0.92, 20000), (0.97, 0.5, 2000)]),
    for (final (s, n) in [(-1.0, 'l'), (1.0, 'r')])
      _Sheet('wing_${n}f', 3, 2, 5, 0.2, true, (u, v) {
        final y = _mix(doorF + 0.02, front - 0.12, u), high = _line(y) - 0.01;
        final low = math.min(high - 0.06, wheelZ + c.radius * 1.14 + 0.02);
        return v < 0.5 ? [s * _mix(0.82, 1, v * 2) * half, y, high] : [s * half, y, _mix(high, low, v * 2 - 1)];
      }, const [(0.05, 0.1, 1500), (0.95, 0.1, 1500), (0.05, 0.9, 1000)]),
    _Sheet(
        'bumper_f', 6, 1, 14, 0.2, false, _bumper(1, front, nose - 0.19), const [(0.25, 0.5, 2000), (0.75, 0.5, 2000)]),
    _Sheet(
        'bumper_r', 6, 1, 14, 0, false, _bumper(-1, -rear, tail - 0.26), const [(0.25, 0.5, 2000), (0.75, 0.5, 2000)]),
  ];

  Sheet _bumper(double way, double end, double high) {
    final x = _through([(0, 1), (0.17, 0.98), (0.34, 0.6), (0.66, -0.6), (0.83, -0.98), (1, -1)]);
    final back = _through([(0, 0.4), (0.17, 0.1), (0.34, 0), (0.66, 0), (0.83, 0.1), (1, 0.4)]);
    return (u, v) => [x(u) * half, way * (end - back(u)), _mix(belly + 0.04, high, v)];
  }

  void _writePanels(Tables out) {
    for (final p in _panels) {
      void row(String kind, List<Object> f) => out.add(
          'part_lattices', {'vehicle': c.name, 'part': p.name, 'kind': kind, for (final (i, v) in f.indexed) 'f$i': v});
      final rest = Float64List.fromList([
        for (var i = 0; i <= p.nu; i++)
          for (var j = 0; j <= p.nv; j++) ...p.at(i / p.nu, j / p.nv)
      ]);
      int id(int i, int j) => i * (p.nv + 1) + j;
      P3 at(int n) => rest.sublist(n * 3, n * 3 + 3);
      final quads = [
        for (var i = 0; i < p.nu; i++)
          for (var j = 0; j < p.nv; j++) [id(i, j), id(i, j + 1), id(i + 1, j), id(i + 1, j + 1)]
      ];
      double area(List<int> q) => _long(_cross(_minus(at(q[3]), at(q[0])), _minus(at(q[1]), at(q[2])))) / 2;
      row('p', [p.mass, p.wear, 1.7]);
      for (var n = 0; n < rest.length ~/ 3; n++) {
        row('n', at(n));
      }
      final stiff = p.steel ? _Steel.quad : _Plastic.quad;
      for (final q in quads) {
        final size = math.sqrt(area(q)), twist = QuadTwist(q, size, 0, 0).measure(rest) ?? 0;
        row('q', [...q, size, ...stiff]);
        row('t', [...q, size, twist * math.sqrt(size), p.steel ? _Steel.twist : _Plastic.twist]);
      }
      void fold(List<int> n, List<int> a, List<int> b, {double ease = 1}) {
        final rise = Fold(n, 1, 0, 1, const Yield(0, 1, 0)).measure(rest), edge = _long(_minus(at(n[3]), at(n[2])));
        if (rise.isNaN) return;
        row('f', [
          ...n,
          3 * edge * edge / (area(a) + area(b)),
          rise,
          (p.steel ? _Steel.fold : _Plastic.fold) * ease,
          ...(p.steel ? _Steel.foldYield : _Plastic.foldYield)
        ]);
      }

      for (var i = 0; i < p.nu; i++) {
        for (var j = 0; j < p.nv; j++) {
          final q = quads[i * p.nv + j];
          if (i + 1 < p.nu) {
            fold([
              id(i, j),
              id(i, j + 1),
              id(i + 1, j),
              id(i + 1, j + 1),
              id(i + 2, j),
              id(i + 2, j + 1)
            ], q, quads[(i + 1) * p.nv + j], ease: p.name == 'bonnet' && i + 1 == p.nu ~/ 2 ? 30 : 1);
          }
          if (j + 1 < p.nv) {
            fold([id(i, j), id(i + 1, j), id(i, j + 1), id(i + 1, j + 1), id(i, j + 2), id(i + 1, j + 2)], q,
                quads[i * p.nv + j + 1]);
          }
        }
      }
      for (var n = 0; n < rest.length ~/ 3; n++) {
        final quad = quads.indexWhere((q) => q.contains(n)), up = _normal(quads[quad].map(at).toList());
        row('d', [
          0,
          quad,
          0,
          0,
          0,
          for (final s in [0.01, -0.01]) ..._at([for (var k = 0; k < 3; k++) at(n)[k] + s * up[k]], 65535)
        ]);
      }
      for (final (u, v, strength) in p.pins) {
        row('a', _pin(p, quads, at, u, v, strength));
      }
    }
  }

  // The pin's frame is the car's own: both the part and the body cell see the unit axes at rest.
  List<Object> _pin(_Sheet p, List<List<int>> quads, P3 Function(int) at, double u, double v, num strength) {
    final i = math.min((u * p.nu).floor(), p.nu - 1), j = math.min((v * p.nv).floor(), p.nv - 1);
    final a = u * p.nu - i, b = v * p.nv - j, q = quads[i * p.nv + j];
    final w = [(1 - a) * (1 - b), (1 - a) * b, a * (1 - b), a * b];
    P3 sum(List<double> k) => [
          for (var x = 0; x < 3; x++) [for (var n = 0; n < 4; n++) k[n] * at(q[n])[x]].reduce((s, e) => s + e)
        ];
    final point = sum(w), d0 = sum([b - 1, -b, 1 - b, b]), d1 = sum([a - 1, 1 - a, -a, a]);
    final own = _inverse([d0, d1, _cross(d0, d1)]), m = _tie(point);
    final held = _inverse(trilinearJacobian(cellCorners(cells[m.cell], nodes), m.at.u, m.at.v, m.at.w));
    final uvw = [m.at.u, m.at.v, m.at.w];
    return [
      4,
      ...q,
      0,
      0,
      0,
      0,
      ...w,
      0,
      0,
      0,
      0,
      for (final r in own) ...r,
      0,
      0,
      0,
      m.cell,
      for (final (k, r) in held.indexed) ...[...r, uvw[k]],
      p.name == 'bonnet' ? -1 : (p.steel ? 0.01 : 0.001),
      0.0001,
      0,
      0,
      0,
      0,
      0,
      0,
      100,
      strength,
    ];
  }

  void _writeSmall(Tables out) {
    void part(String name, String parent, double kg, P3 lo, P3 hi) {
      final m = _tie([for (var k = 0; k < 3; k++) (lo[k] + hi[k]) / 2]);
      out.add('small_parts', {
        'vehicle': c.name,
        'part': name,
        'parent': parent,
        'kg': kg,
        'lo': lo,
        'hi': hi,
        'cell': m.cell,
        'at': [m.at.u, m.at.v, m.at.w],
      });
    }

    for (final (s, n, door) in [(-1.0, 'l', 'door_dside_f'), (1.0, 'r', 'door_pside_f')]) {
      P3 lo(double a, double b, double y, double z) => [math.min(s * a, s * b), y, z];
      P3 hi(double a, double b, double y, double z) => [math.max(s * a, s * b), y, z];
      part('headlightcase_${n}f', 'chassis', 2, lo(0.5 * half, 0.86 * half, front - 0.2, nose - 0.17),
          hi(0.5 * half, 0.86 * half, front - 0.02, nose - 0.02));
      part('mirror_$n', door, 0.8, lo(half + 0.02, half + 0.16, mirrorY - 0.03, mirrorZ - 0.05),
          hi(half + 0.02, half + 0.16, mirrorY + 0.03, mirrorZ + 0.05));
    }
    part('plate_f', 'bumper_f', 0.1, [-0.2, front - 0.01, belly + 0.08], [0.2, front, belly + 0.18]);
    part('plate_r', c.lid ? 'boot' : 'chassis', 0.1, [-0.2, rear + 0.01, tail - 0.2], [0.2, rear + 0.02, tail - 0.1]);
  }
}

class _Pane {
  final String name;
  final int cols, rows;
  final double mass;
  final bool bound;
  final Sheet at;
  const _Pane(this.name, this.cols, this.rows, this.mass, this.bound, this.at);
}

class _Sheet {
  final String name;
  final int nu, nv;
  final double mass, wear;
  final bool steel;
  final Sheet at;
  final List<(double, double, num)> pins;
  const _Sheet(this.name, this.nu, this.nv, this.mass, this.wear, this.steel, this.at, this.pins);
}

double _mix(double a, double b, double t) => a + (b - a) * t;
double _dot(P3 a, P3 b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
double _long(P3 a) => math.sqrt(_dot(a, a));
P3 _minus(P3 a, P3 b) => [for (var k = 0; k < 3; k++) a[k] - b[k]];
P3 _cross(P3 a, P3 b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];

P3 _normal(List<P3> quad) {
  final n = _cross(_minus(quad[3], quad[0]), _minus(quad[1], quad[2])), l = _long(n);
  return [for (final v in n) v / l];
}

List<P3> _inverse(List<P3> rows) {
  final [a, b, c] = rows;
  final x = _cross(b, c), y = _cross(c, a), z = _cross(a, b), det = _dot(a, x);
  return [
    for (var k = 0; k < 3; k++) [x[k] / det, y[k] / det, z[k] / det]
  ];
}

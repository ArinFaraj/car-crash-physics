import 'dart:convert';
import 'dart:io';

import 'package:car_crash_physics/car_crash_physics.dart';
import 'package:car_crash_physics/io.dart';

/// Compiles the demo into web/: dart run tool/build_web.dart, then open web/index.html.
void main() {
  void tables(String to, String name, List<String> files) =>
      File('web/$to').writeAsStringSync('window.$name = ${jsonEncode(readTables(files))};\n');
  tables('data.js', 'CAR_DATA', CarData.files);
  tables('damage_data.js', 'DAMAGE_DATA', DamageData.files);
  final js = Process.runSync(
      Platform.resolvedExecutable, ['compile', 'js', '-O4', '--no-source-maps', '-o', 'web/sim.js', 'web/main.dart']);
  stdout.write(js.stdout);
  stderr.write(js.stderr);
  File('web/sim.js.deps').deleteSync();
  exitCode = js.exitCode;
}

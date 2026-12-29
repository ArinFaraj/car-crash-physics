import 'dart:io';

import 'car_crash_physics.dart';

const _own = 'data';

/// The folder with the car tables: [dir], else the CAR_DATA variable, else the stand-in cars of this repo.
String dataDir([String? dir]) => dir ?? Platform.environment['CAR_DATA'] ?? _own;

CarData loadCarData([String? dir]) => CarData.fromSources(readTables(CarData.files, dir));

DamageData loadDamageData([String? dir]) => DamageData(readTables(DamageData.files, dir));

Map<String, String> readTables(List<String> files, [String? dir]) => {
      for (final f in files)
        if (File('${dataDir(dir)}/$f') case final file when file.existsSync()) f: file.readAsStringSync(),
    };

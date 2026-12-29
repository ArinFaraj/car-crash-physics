# Car crash physics

Car handling and soft body crash damage in plain Dart, with a demo in the browser. The body is a lattice that bends for
good, bonnets and bumpers hang on pins that tear, glass cracks and breaks, and the driving model runs on the same car.
No dependencies, no engine needed.

The three cars in `data/` (sedan, hatch, suv) are made up and come from `tool/make_cars.dart`.

![Four crashes in the demo](docs/demo.jpg)

## Try it

Open the demo: https://arinfaraj.github.io/car-crash-physics/

Or build it yourself:

```
dart pub get
dart run tool/build_web.dart
```

Then open `web/index.html` in a browser. Drive with W A S D or a gamepad, or press 1 to 9 for a set crash at the speed on
the slider. F repairs, R resets, T is slow motion, V orbits the camera. Settings also work in the address:
`index.html#car=suv&test=pole&kmh=80`. `web/look.html` shows only the paint, light and glass shading.

```
dart run bin/crash.dart suv offset angle 60 100    # crash tests as a table
dart test                                          # about half a minute
```

## Use it in another project

```yaml
dependencies:
  car_crash_physics:
    git: https://github.com/ArinFaraj/car-crash-physics.git
```

```dart
import 'package:car_crash_physics/car_crash_physics.dart';
import 'package:car_crash_physics/io.dart';

final data = loadCarData('path/to/data');
final damage = loadDamageData('path/to/data');

final wall = BoxSolid(const V3(0, 40, 1.5), const V3(12, 0.6, 1.5));
final wreck = Wreck(Car(data.car('sedan')!)..settle(1), damage, [wall]);

wreck.car.input.throttle = 1;
Wreck.stepAll([wreck], 1 / 120);

wreck.car.pos;       // where the car is, z up, y forward, metres
wreck.soft.x;        // the bent lattice, x y z per node, in the frame of the car
wreck.glass.windows; // state of each pane
wreck.fallen;        // parts that came off
```

`io.dart` is the only file that touches the disk. In a browser or a Flutter app pass the table texts yourself:
`CarData.fromSources({...})` and `DamageData({...})`.

Only want the driving? Use `Car` without `Wreck`: call `car.step(1 / 120)`.

## What is where

| folder | what |
|---|---|
| `lib/src/drive` | tyres, suspension, engine, gearbox, differentials, brakes, player steering, chase camera |
| `lib/src/damage` | the soft lattice and its solver, dents, panels on pins, glass, wheels, engine damage |
| `lib/src/crash` | joins both: contacts with walls, posts, the ground and other cars, loose parts, the test lot |
| `web` | the demo page, the car body it draws and its shading |
| `docs/how-it-works.md` | what happens in a crash, step by step |
| `docs/data.md` | the tables a car needs, for adding your own |

Values you may want to change are named in `lib/src/drive/tuning.dart` and `lib/src/damage/params.dart`.

## Known gaps

- Grass and gravel give too much side grip. The tyre table has off road values (`off_*`), but the model does not use them
  fully yet.
- Two cars that hit each other lose too much speed between them, up to 40 percent of the momentum in a slow hit, because
  each car solves its own side.
- Car against car is the slow case. In Node on a desktop, single steps can take up to 24 ms at 100 km/h with detailed
  tables.
- Tyres stay solid while the body bends.
- A side hit on a post at 180 km/h folds the car too far.
- No sound, dust or cracked mirror glass.

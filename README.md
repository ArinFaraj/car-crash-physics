# Car crash physics

Car handling and soft body crash damage in plain Dart, with a demo in the browser. The body is a lattice that crushes
from the ends inward, with a layer of sheet metal on top that buckles, stretches, creases and tears. Bonnets, wings and
bumpers hang on pins that wear out, glass cracks from the point of the hit and falls out in pieces, and the driving
model runs on the same car.
No dependencies, no engine needed.

The three cars (sedan, hatch, suv) are made up. A program that draws cars from rules made the models in `web/cars`, and
`tool/make_cars.dart` writes the tables in `data/` that give them their shape, weight and engine.

![Four crashes in the demo](docs/demo.jpg)

## Try it

Open the demo: https://arinfaraj.github.io/car-crash-physics/

Or build it yourself:

```
dart pub get
dart run tool/build_web.dart
```

Then serve the folder `web` with any static file server, for example `npx serve web`. A page opened straight from the disk
may not load its models. Drive with W A S D or a gamepad, or press 1 to 9 for a set crash at the speed on the slider. F
repairs, R resets, T is slow motion, V switches the camera, L shows the lattice. Settings also work in the address:
`index.html#car=suv&test=pole&kmh=80&paint=blue`.

```
dart run bin/crash.dart suv offset angle 60 100    # crash tests as a table
dart run tool/sweep.dart                           # 462 crashes from 10 to 200 km/h, about a minute
dart test                                          # about 15 seconds
```

The sweep runs every car through every crash and names what cannot be right: energy from nowhere, a car thrown into the
air, metal inside a wall, parts that keep bending after the crash. A small version of it is part of the tests.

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

Glass that falls out in pieces is optional, because it needs the shape of each window from your model. Call
`wreck.glaze(panes)` once, then `wreck.moveGlass(dt)` once per frame, and draw the pieces in `wreck.glazing`.
`web/main.dart` and `web/glass.js` show how.

`io.dart` is the only file that touches the disk. In a browser or a Flutter app pass the table texts yourself:
`CarData.fromSources({...})` and `DamageData({...})`.

Only want the driving? Use `Car` without `Wreck`: call `car.step(1 / 120)`.

## What is where

| folder | what |
|---|---|
| `lib/src/drive` | tyres, suspension, engine, gearbox, differentials, brakes, player steering, chase camera |
| `lib/src/damage` | the soft lattice and its solver, the sheet metal (`skin.dart`), panels on pins, glass, wheels, engine damage |
| `lib/src/crash` | joins both: contacts with walls, posts, the ground and other cars, loose parts, how a window breaks (`pane.dart`) and where its pieces go (`glazing.dart`), the test lot |
| `web` | the demo page in three.js: `car.js` ties a model to the metal and bends it, `engine.js` fills the engine bay, `glass.js` draws broken windows, `effects.js` and `scars.js` do debris and scratches |
| `docs/how-it-works.md` | what happens in a crash, step by step |
| `docs/data.md` | the tables a car needs, for adding your own |

Values you may want to change are named in `lib/src/drive/tuning.dart` and `lib/src/damage/params.dart`.

## Known gaps

- Grass and gravel give too much side grip. The tyre table has off road values (`off_*`), but the model does not use them
  fully yet.
- Car against car is the slow case. While the two cars fold, single frames of the demo can take more than 30 ms.
- The sheet metal stops at walls, the ground, the tyres and the engine, but not at itself, so deep folds can cross.
- Tyres stay solid while the body bends.
- A side hit on a post above 160 km/h folds the car too far, and a car that reverses into a wall that fast ends up to
  30 cm inside it.
- No sound and no cracked mirror glass.

## Credits

Sky (Wide Street 01), asphalt and concrete pictures in `web/sky` and `web/tex` are from [Poly Haven](https://polyhaven.com),
CC0. The page loads [three.js](https://threejs.org) from a CDN.

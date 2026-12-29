# The tables behind a car

Tab separated text, one header line, empty cells use a default. `tool/make_cars.dart` writes all of them from about thirty
numbers per car and is the best example. To use another folder, pass it to `loadCarData` and `loadDamageData`, or set
`CAR_DATA` for the commands in `bin` and `tool`.

Frame of the car: x right, y forward, z up, metres. The origin is about at the centre of mass.

## Driving (`CarData`)

| file | needed | what |
|---|---|---|
| `vehicle_registry.tsv` | yes | the list of cars: `model`, class, which `handling` row, tyres |
| `handling.tsv` | yes | mass, torque curve, gears, brakes, steering lock, suspension, drag |
| `tyres.tsv` | yes | grip, slip angles and wear effects per tyre, road and off road. Needs a `default` row |
| `vehicle_collision.tsv` | yes | size of the body box |
| `performance.tsv` | yes | which cars a list shows, with target figures if there are any |
| `wheel_sizes.tsv` | yes | tyre radius and width, rim ratio |
| `vehicle_geometry.tsv` | no | wheel positions, body box, ground height. Without it they are estimated from the box |
| `handling_detail.tsv` | no | clutch, differentials, shift points, launch control, air control |
| `vehicle_inertia.tsv` | no | pitch, roll and yaw inertia |
| `handling_assists.tsv`, `bike_handling.tsv` | no | ABS strength, motorcycles |

## Damage (`DamageData`)

A car without these gets a plain 5 x 3 x 2 box lattice and still crumples.

| file | what |
|---|---|
| `cage_cars.tsv` | lattice mass and dent scale |
| `lattice_body_cage.tsv` | the nodes (`v`) and hex cells (`c`: 8 corners, then 6 neighbours or -1) |
| `hex_cells.tsv` | volume, stiffness and yield per cell |
| `body_folds.tsv` | bending springs of the lattice, can be empty |
| `collision_mesh.tsv` | the triangles that touch things, per part. Each vertex is a cell and three positions in it, 0 to 999 |
| `glass_windows.tsv`, `window_lattice.tsv` | the panes, and for fixed ones where their vertices sit in the lattice |
| `part_lattices.tsv` | bonnet, wings and bumpers: nodes, sheets, folds and the pins that hold them |
| `small_parts.tsv` | mirrors, headlights and number plates |
| `hinged_masses.tsv`, `engine_bones.tsv` | weight of doors and lids, where the engine is |

Corner k of a cell takes the far side along its first axis with bit 2, its second axis with bit 1 and its third with bit 0.

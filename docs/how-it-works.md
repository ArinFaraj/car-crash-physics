# How it works

The frame of a car is x right, y forward, z up, in metres. Everything runs in fixed steps, 1/120 s in the demo.

## Driving

Each wheel has a spring, a damper and a tyre. A step takes the forces in order: gravity and drag, downforce, suspension,
engine and gearbox, brakes, then the spin of the wheels together with their grip.

- **Tyres** have a peak grip, a sliding grip, and the slip angle and slip ratio where each is reached. Load, camber,
  damage and the road surface scale them. Wheel spin is solved together with the tyre force, so a light wheel stays
  stable at low speed.
- **Engine and gearbox**: a torque curve, a clutch that slips and locks, shifts that open the clutch and match revs, and
  limited slip diffs that move torque between the wheels.
- **Player input**: steering range shrinks with speed, the wheel follows the stick at a limited rate, and the car helps
  to catch a slide.

`lib/src/drive/tuning.dart` can switch most of these off one by one, which is handy for finding out what each one does.

## A crash

1. The car is rigid until something pushes on it hard enough. Then its lattice wakes up, and it goes back to sleep about
   half a second after the last hard push.
2. The lattice is made of hex cells with a volume, a stiffness and a yield point, plus folds between them. Each step is
   cut into substeps by speed, and each substep solves cells, folds and contacts in a few passes (XPBD).
3. A cell strained past its yield point keeps part of the new shape. That is the dent.
4. The collision mesh is tied to the cells, so a bent car also collides with its bent shape. Its deepest points against
   walls, posts, the ground and other cars become the contacts.
5. The nodes carry the mass of the car. Their mean motion and spin give the motion of the whole car after the hit.

Two cars that meet share one list of contacts, but each solves its own side.

## Parts

- **Bonnet, wings and bumpers** are thin lattices of their own, held to the body by pins. A pin wears with each push and
  breaks when it is used up. A part that lost all pins falls off in its bent shape.
- **Doors and lids** can lose their latch in a hit and then swing on their hinge. Air pushes a door shut and a bonnet
  open.
- **Glass**: a pane cracks or breaks when its frame bends, when something hits it, and the windscreen also when the car
  stops hard. One hit does not take every pane.
- **Mirrors, lights and plates** come off after one hard push, sooner if earlier hits loosened them.
- **Wheels** collect damage, lean, wobble and come off. Tyres stay solid.

`lib/src/damage/params.dart` holds the numbers behind all of this.

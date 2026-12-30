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
- **Ramps**: each wheel finds the road under it, flat ground or the top of a ramp, and all its forces follow the slope
  there.
- **Player input**: steering range shrinks with speed, the wheel follows the stick at a limited rate, and the car helps
  to catch a slide.

`lib/src/drive/tuning.dart` can switch most of these off one by one, which is handy for finding out what each one does.

## A crash

1. The car is rigid until something pushes on it hard enough. Then its lattice wakes up, and it goes back to sleep about
   half a second after the last hard push.
2. The lattice is made of hex cells with a volume, a stiffness and a yield point, plus folds between them. Each step is
   cut into substeps by speed, and each substep solves cells, folds and contacts in a few passes (XPBD).
3. A cell pushed past its yield point gives way at a fixed force and keeps the new shape. That force is capped inside
   the solver pass, so a car crushes at the same force at any speed. A cell that has lost a third of its length packs
   solid and pushes back harder, and it never loses the last tenth of its volume.
4. The collision mesh is tied to the cells, so a bent car also collides with its bent shape. Its deepest points against
   walls, posts, the ground and other cars become the contacts.
5. The nodes carry the mass of the car. Their mean motion and spin give the motion of the whole car after the hit.

Strength differs along the car: soft nose and tail, a stiff cabin, and a hard, heavy cell where the engine sits. The nose
folds first and the cabin mostly keeps its shape. Into a wall at 56 km/h the sedan crushes about 0.6 m in 90 ms.

The centre of mass and the inertia of the car follow the bent lattice. After a hard frontal hit the weight sits further
back, so the car drops on its wheels again and does not balance on a front axle that was pushed under it.

A mount that is pressed down folds the arm of its wheel, so the crash cannot jam a tyre into the road and throw the car up.

Two cars that meet share one list of contacts. Each solves its own side, then both get the mean of the two pushes, so no
momentum is lost.

## Sheet metal

The lattice is coarse, so it only says where the metal has to go. `lib/src/damage/skin.dart` puts a few thousand points
on the outside of the car, about 6 cm apart, and moves them once per frame:

1. Each point is carried along by its lattice cell, or by its panel once that hangs loose.
2. Links between neighbours keep their length. When the lattice under them gets shorter, the metal has nowhere to go and
   buckles. Longer links across two neighbours resist folding.
3. Past a few percent the links yield: folds stay, stretched metal stays stretched, and a link pulled past 1.55 times its
   length tears and leaves a hole.
4. Points stop at walls, posts, the ground, the tyres and the engine, so metal wraps around what it hits.

Metal far from the hit stays asleep and costs almost nothing. Every point has a small frame that turns and stretches with
its neighbours, and the page blends four of them for each vertex of the model. Vertices deeper inside follow the lattice.

## Parts

- **Bonnet, wings and bumpers** are thin lattices of their own, held to the body by pins. A pin wears with each push and
  breaks when it is used up. A part that lost all pins falls off in its bent shape. Steel does not flap: a part moves as
  one stiff piece, and only a push that bends it fast enough changes its shape. Once the body stops folding the part sets
  hard and keeps its dents, until something hits it again. Its pins then hold it where it ended up, a pin pulled out too
  far counts as torn, and a part that stays wedged in a tyre is dented or torn off. A part that comes off keeps a speed
  between the one the car had before the hit and the one it has now.
- **Doors and lids** can lose their latch in a hit and then swing on their hinge. Air pushes a door shut and a bonnet
  open.
- **Glass**: a pane cracks or breaks when its frame bends, when something hits it, and the windscreen also when the car
  stops hard. One hit does not take every pane. The next section says how a broken pane comes apart.
- **Mirrors, lights and plates** come off after one hard push, sooner if earlier hits loosened them. Lights and plates
  also drop when the metal around them is crushed.
- **Airbags** (demo only) fire in a hard frontal hit.
- **Wheels** collect damage, lean, wobble and come off, at the latest when their mount has moved a metre. Tyres stay solid.
- **What came off** is a stiff body of its own. Its centre of mass, inertia and contact points come from the metal it is
  made of as it is bent now. It keeps its angular momentum in the air, feels the wind, and meets the ground, walls and
  cars. A part the wreck has closed around stays put.

`lib/src/damage/params.dart` holds the numbers behind most of this.

## Broken glass

Glass does not bend. A window stays flat until it breaks, then it is cut into flat, stiff pieces around the point that was
hit.

- **The windscreen** is laminated. Cracks run out from the hit as rays with short arcs between them, and most pieces stay
  in place, held by the film. A hard blow opens a hole, and pieces also let go where the frame folds away from them.
- **The other windows** are hardened glass. They break into small grains all over. Grains near the hit fall first, some
  hang together in lumps, and a few stay on the rim.

A piece lets go when its edge of the frame moved too far, or when no chain of pieces ties it to the frame any more. Then
it falls, slides over the metal and comes to rest on the ground. Lumps of hardened glass burst when they land.

# Fracture Lab: destructible props for Godot 4

Shoot it, blow it up, drive through it. Fracture Lab bakes any static GLB into a pre-fractured physics scene
with textured cut faces. Rifles chip it, grenades blow it apart, a car ploughs through a row of it, and a
thousand copies can stand in one level because an intact copy costs one mesh and one collider until something
hits it. It's a Godot 4.7.2 editor addon in pure GDScript, on Jolt physics: no native library, no autoload,
no external service.

Made by **[MadManBroz](https://madmanbroz.com)**. Free to use under the MIT license.

![An impact grenade blows apart a row of props](media/fracturelab.gif)

https://github.com/user-attachments/assets/d67b1617-df7f-4d8b-9e46-08e85b9b0e91

[Download the source](https://github.com/madmanbros/godot-fracture-lab/archive/refs/heads/main.zip) ·
[madmanbroz.com](https://madmanbroz.com)

## Everything it does, in motion

The clips come from the demo project in this repository: the yard (`yard.tscn`, the main scene), the
single-model lab (`lab.tscn`, Tab) and the 1000-object field (`field.tscn`).

### Rifle

https://github.com/user-attachments/assets/16cb4d71-e8df-4236-8cfe-440222e8518d

Holding the trigger on the front row. Each round is a hitscan shot (`Damage.shoot`, strength 110) and every hit
that beats a prop's break strength releases a section, which falls as its own rigid body.

### Shotgun

https://github.com/user-attachments/assets/4612b494-c35c-4fee-a3ee-cce30f9ff571

Eight pellets per shot, each a weaker hit (54). Close up, they tear sections off where they land.

### Pistol: chipping

https://github.com/user-attachments/assets/873ccd6b-2d76-4e17-9b5e-38032596853b

Small hits (28) take chips off the Beacon without bringing it down. In *Chipping + full destruction* mode, light
hits chip and strong hits release sections. When the baked cuts run out, a weak hit splits the struck piece
locally.

### Impact grenade

https://github.com/user-attachments/assets/8a59f7ae-610f-4938-9b58-66a19f77bd64

`Damage.explode` finds every prop within 7 m, checks each one has a line of sight to the blast, applies distance
falloff and releases what's inside the radius. In this clip three grenades break 13 of the 25 props into about 145 pieces.

### Car

https://github.com/user-attachments/assets/16295c1a-275f-436c-a2a3-cec6c9be635e

Add `impact_driver.gd` under a rigid vehicle and it breaks props it rams. Damage depends on its speed, mass and
angle. The car loses momentum on each hit (resistance 1.55 in the demo), so a row of props slows it down instead
of acting like paper.

### Glass, fully destructible

https://github.com/user-attachments/assets/09c05d3d-6151-4fff-b2bd-a184bc138808

Material presets set the piece count, particle count, chip and break strengths, fragment mass and particle tint.
Glass and ceramic in *Fully destructible* mode shatter completely on any qualifying shot.

### Metal, heavy impact only

https://github.com/user-attachments/assets/b02dda80-f991-49b4-b78a-d911511b724f

*Heavy impact only* ignores bullets. Only explosions or rams of at least 140 strength that beat the break
threshold get through. The rifle does nothing; one grenade does.

### Irregular stone cuts

https://github.com/user-attachments/assets/ad0a0f4a-630d-4b50-ba19-b2670603d1ef

The *Irregular stone (Voronoi)* cut style uses clusters of Voronoi cells with wider cut angles and uneven
secondary chip surfaces, instead of the default fast planes. The seed repeats the pattern for every copy of a
baked asset; *New seed* gives a different one.

### 500 objects, one long lane

https://github.com/user-attachments/assets/aa8143aa-e29b-406c-b7b7-fcaddde4a1da

Press P for the playground panel: up to 1000 objects, 5 to 1000 pieces each, 0 to 200 particles each, damage
mode, material and cut style. With 500 objects the car drives a 100-row lane. Intact copies are drawn as shared
MultiMesh batches, loose rubble is capped by the debris service, and sleeping fragments keep their mesh and pose
but lose their physics body.

### Strike, piece by piece

https://github.com/user-attachments/assets/1bbf0a16-c7c1-4f70-8614-8b17b859871c

In the lab, one model, 40 pieces. Each strike (strength 100) releases one piece, and the support graph decides
what still stands: pieces lose support when what held them up is gone.

### Blast and collapse

https://github.com/user-attachments/assets/f5af2c26-ae56-4ab5-9f40-bc568edf2fe9

Blast (320) releases every piece within its radius and throws them outward; C collapses the whole model.

### Knife and gun: chipping a model that stays standing

https://github.com/user-attachments/assets/4d4962d2-021d-4487-b3f4-afc47028b9e5

With Chipping on, the gun (35) and the knife (12) take chips off. After half the initial count in successful
chips (minimum four), further hits only throw particles, so a prop can't be whittled away to nothing.

### From 5 to 1000 pieces

https://github.com/user-attachments/assets/f3101337-5c5f-4d65-b227-82f0480cb757

The parts view (V) colours every baked piece. Set the count anywhere from 2 to 1000 in the editor; 30 to 72 suits
nearby props.

### Cut style: planes or irregular stone

https://github.com/user-attachments/assets/79b40999-e1e3-496e-80f9-2c615790b6a2

The same Beacon at the same count, cut with fast planes and then with irregular stone cells, then struck.

### The Bench, 862 pieces

https://github.com/user-attachments/assets/f9141086-fca5-4107-9aec-9632383e03dc

Any closed static mesh with thickness works: here the Bench is baked at 862 pieces and a blast takes out the middle of the seat.

### 1000 objects in one field

https://github.com/user-attachments/assets/e5bdff90-612f-4537-9ad5-1471ab2883ee

1000 copies of one baked Beacon share one library of meshes, convex shapes and support links. Until a copy is
hit it's one batched mesh instance and one static collider, with nothing running per frame. Only hit copies
activate, so strikes and blasts here wake just the copies they reach.

### One by one

https://github.com/user-attachments/assets/9e90accc-31ac-4d4a-bf3e-b2ede642262d

The field's stress test: the highest attached piece of one model is struck from above once per physics frame
until all 50 pieces are loose.

## Using it in your game?

Go ahead. It's MIT, so you can use it anywhere, commercial games included, and change it however you like.

**One small request:** if Fracture Lab makes it into your game, please give us a line in your credits, for example:

> Fracture Lab by MadManBroz studio — http://madmanbroz.com

It isn't required, but it means a lot to us. The license itself asks you to keep the copyright notice in
[`LICENSE`](LICENSE) with the code.

## Run the demo

1. Install [Godot 4.7.2](https://godotengine.org/download) (Standard; Jolt is the default 3D physics).
2. Download or clone this repository, import `project.godot`, wait for the assets to finish importing and
   press F5.

| Key | What it does |
| --- | --- |
| WASD, mouse | Move and aim |
| Left click | Fire |
| 1 / 2 / 3 / 4 | Rifle / shotgun / impact grenade / pistol |
| E | Get in or out of the car (WASD drive, Space brake) |
| P | Playground panel: objects, pieces, particles, damage mode, material, cut style |
| R | Restore the yard |
| O | Load a saved Fracture Lab prop into the first model slot |
| Tab | Single-model lab: Strike, Launch, Blast, Parts view, Open GLB, 1000-object field |
| Esc | Release the mouse |

## Install in your own project

1. Copy the `addons` folder into your project. Keep the path `res://addons/Fracture Lab 1.6 - GODOT BETA/`.
2. Enable Fracture Lab in **Project Settings > Plugins**.
3. In the Fracture Lab bottom panel, choose a GLB or select a static mesh and press **Use selected node**.
4. Pick a damage mode and a material, then **Generate scene** and save the new `.scn` in your project.
5. Drag the `.scn` into your level. For a first test choose Stone and *Chipping + full destruction* and enable
   *Click to break*. Disable test clicks when you connect your own weapons.

The [addon guide](addons/Fracture%20Lab%201.6%20-%20GODOT%20BETA/README.md) covers every option, the level
services, project settings for many pieces, and memory numbers.

## Hooking up your weapons

```gdscript
const Damage = preload("res://addons/Fracture Lab 1.6 - GODOT BETA/damage.gd")

# Hitscan from your weapon, excluding the shooter.
var hit = Damage.shoot(get_world_3d(), muzzle.global_position, -muzzle.global_basis.z, 110.0, 150.0, [shooter.get_rid()])

# Once at detonation: radius 7 m, strength 490.
Damage.explode(get_world_3d(), position_world, 7.0, 490.0)

# A CharacterBody3D controller ramming something.
Damage.ram(collider, point, incoming_velocity, mass_kg, normal)
```

For vehicles, select your RigidBody3D or VehicleBody3D and press **Connect vehicle**, or add a Node child with
`impact_driver.gd`. Strengths are gameplay values, independent of damage to characters. Each instance can be set
in the Inspector: Invulnerable, Chipping, break and chip strength, Shot / Explosion / Impact Response.

## Damage modes

| Mode | Result |
| --- | --- |
| Static | Original visual and solid collider. No impact effects. |
| Cosmetic damage only | Repeatable tinted particle bursts. No physical chips or permanent holes. |
| Chipping only | Local pieces come off without structural collapse. |
| Chipping + full destruction | Light hits chip. Stronger hits release sections and can cause support failure. |
| Fully destructible | No weak chipping. Glass and ceramic shatter on a qualifying shot. Other materials lose sections. |
| Heavy impact only | Bullets can't break it. Explosions or rams need at least 140 strength and must beat the break threshold. |

| Material | Starting pieces | Particles | Chip | Break |
| --- | ---: | ---: | ---: | ---: |
| Ceramic | 24 | 16 | 5 | 24 |
| Glass | 32 | 20 | 3 | 12 |
| Soft wood | 28 | 12 | 7 | 42 |
| Hard wood | 44 | 16 | 10 | 72 |
| Stone | 72 | 24 | 14 | 95 |
| Concrete | 60 | 24 | 16 | 108 |
| Metal | 36 | 12 | 24 | 180 |

## Keeping big scenes smooth

Four optional level services, found through groups, so no autoload is needed:

| Script | What it does |
| --- | --- |
| `warm.gd` | Builds collision hulls and the support graph ahead of time, 1.5 ms per frame, so the first hit doesn't stall. |
| `crowd.gd` | Draws intact copies as shared MultiMesh batches instead of one mesh instance each. |
| `debris.gd` | Caps the number of loose rigid bodies. |
| `effects.gd` | Dust and chips when a piece comes loose, at most 24 per model by default, two draw calls in total. |

A shared **release budget** (1.5 ms per frame on generated props) spreads a big break over several frames: the
first piece of a frame always gets its body at once, the rest stay drawn and colliding where they are and get
their bodies on the following frames.

## Tests

The demo project carries headless tests in `tests/` and a performance gate (`perf.tscn`); each exits with the
number of failed checks.

```
Godot --headless --fixed-fps 60 --path . tests/budget_test.tscn
Godot --headless --fixed-fps 60 --path . tests/debris_test.tscn
Godot --headless --fixed-fps 60 --path . tests/effects_test.tscn -- --test
Godot --headless --fixed-fps 60 --path . tests/crowd_test.tscn
Godot --headless --fixed-fps 60 --path . tests/warm_test.tscn
Godot --headless --fixed-fps 60 --path . tests/bake_test.tscn
Godot --headless --fixed-fps 60 --path . yard.tscn -- --endurance
Godot --headless --fixed-fps 60 --path . perf.tscn
```

The gate's millisecond limits were calibrated on an AMD Ryzen 9 9950X3D; on slower hardware add
`-- --perf-scale=1.5`.

## Constraints

Use static triangle meshes with thickness, preferably closed solids. Skeletal meshes and blend shapes aren't
supported. This is a finite pre-fracture system, not a stress simulation: support is estimated from bounding
boxes near the bottom and touching neighbours. High counts cost memory, colliders and draw calls, so benchmark on
your target hardware. Save-game persistence and mission logic are left to your game.

## License

[MIT](LICENSE) © 2026 [MadManBroz studio](https://madmanbroz.com). If you use Fracture Lab, a credit line is
warmly appreciated.

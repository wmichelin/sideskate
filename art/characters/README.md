# slashFM skateboarding character

The live portrait and gameplay use the same character in a T-shirt and loose jeans. The beanie, both cap orientations, bucket hat, hair and shades share the body rig. Each hairstyle splits at the hat line. The crown mesh is visible only without a hat. `scenes/main.tscn` uses this character
on the existing board, with gameplay-driven skeletal animation.

## Open and pose

Blender **5.0.1** is installed at `/usr/bin/blender`, with its desktop application
launcher. Ubuntu's `blender` and `python3-numpy` packages provide the application
and the dependency needed by its glTF exporter.

From the repository root:

```bash
blender art/characters/ssk_skater.blend
```

The file opens in Pose Mode on the `ride_idle` action, with the left hand control
selected. Use **G** to move controls and **R** to rotate them.

| Control | Purpose |
| --- | --- |
| `root` | Move or rotate the entire character |
| `pelvis` | Lower the body into a crouch; IK feet remain planted |
| `spine`, `chest`, `neck`, `head` | Torso lean and head direction |
| `CTRL_hand.L/R` | Hand position and orientation |
| `CTRL_foot.L/R` | Foot position and orientation relative to the board |
| `CTRL_elbow.L/R`, `CTRL_knee.L/R` | Steer elbow and knee bend direction |
| `thumb/index/middle/ring/pinky_01/02.L/R` | Two joints per finger for grips |

The rig object's custom properties `arm_ik` and `leg_ik` blend between IK controls
at **1** and direct FK bone rotation at **0**. Bone collections separate the
deform skeleton, fingers and controls. Left and right bones have different colors.

The home screen uses `street_idle`. The gameplay actions are `ride_idle`, `ollie_charge`, `ollie_charge_hold`,
`ollie_pop`, `kickflip`, `heelflip`, `scoop_flip`, `scoop_heel`, `fs_shove`, `bs_shove`, `impossible`, `airborne`, `landing`,
`heavy_landing`, `grind`, `manual`, `nose_manual` and `fall`. The manual clips load opposite feet
and open the arms across the direction of travel while the deck tilts about one truck. The heel flick crosses the opposite edge
and the scoop clips tuck the rear foot higher. All four flicks meet the same
rear-foot catch. Hard drops use a deeper knee bend with planted shoes. `crouch_preview` and `rig_check` remain authoring
previews. Gameplay clips use a sideways stance with knees bending forward inside
the foot positions through the crouch, airborne tuck and landing.
Charge eases into a rearward hip shift and arm backswing, then holds a gentle
balance loop at full charge. In the `ollie_pop` clip, the back foot stays over
the tail bolts. At the snap, the front knee rises and the front sole slides along the
deck toward the nose. The chest turns toward the front knee and the forearms
fold forward. The hips follow as the board levels and the front shoe settles
over its bolts. The legs extend for contact, then the knees absorb the
landing before the wrists settle. The poses use Deckhand Lab’s four-step ollie
as a reference. [Watch the Short](https://www.youtube.com/shorts/TXai_3tW-N0)

A charged ollie uses `ollie_pop` and `airborne`. An airborne Flip press
blends into the V3 `kickflip` clip over the remaining flight. The hips turn toward the nose as the left
knee rises. The lower leg extends forward to flick the nose, then draws back
over the front bolts. The rear foot catches the tail bolts first on a slightly
nose-down deck. The lead foot joins before landing. The shoe targets cancel the
rotating board marker during the flip. [Dan Corrigan’s reference](https://www.youtube.com/watch?v=jC47GDAPyOs&t=2s)

The looping `melon`, `nosegrab` and `indy` clips use board-relative hand targets.
The Blender builder checks hand contact against the animated edge on every baked frame.
The free arm balances the rider while the knees tuck and both shoes follow the deck.

The `board_pose` animation marker drives the existing game's board tilt from the
same baked clip as the feet. It adds no gameplay translation or collision motion.
The face has static geometry, without facial controls or expressions.

## Files

| File | Contents |
| --- | --- |
| [ssk_skater.blend](ssk_skater.blend) | Editable model, weighted rig, controls, actions, camera and studio lighting |
| [street_skater.glb](../../assets/street/street_skater.glb) | Game mesh, materials, skeleton and baked clips |
| [validation.json](validation.json) | Blender geometry, weights and sampled rig checks |
| [godot_validation.json](godot_validation.json) | Actual Godot import, skin and animation checks |

The Blender report lists the vertex count, skeleton and animation checks.
The rig uses feet on Z=0, +Z up and -Y forward. The GLB converts to +Y up / +Z forward.
Flat normals and material boundaries may split vertices during export.

Materials use no external textures. The GLB excludes the studio, widgets and IK
control bones; the exporter samples constraints into the deform skeleton at
60 FPS so foot placement stays accurate through the fast pop.
The gameplay scene retains its original 1.738 m to 0.55 m scale and
rotates the sideways stance to match the board and logical facing. The larger
visual fall bounds contain the rider while tumbling; sim collision is unchanged.

## Rebuild and verify

The build recipe is [tools/art/build_skater.py](../../tools/art/build_skater.py).
It replaces generated files, so save hand-edited versions under another name.

```bash
blender --background --factory-startup --python-exit-code 1 \
  --python tools/art/build_skater.py
./tools/check.sh tests --test test_logical_pose.gd --out artifacts/checks/character
./tools/check.sh tests --test test_skater_animation.gd --out artifacts/checks/character
./tools/check.sh gameplay --scenario animation --out artifacts/checks/character
GODOT="$(python3 tools/godot.py)" # Or set your Godot 4.7 executable path.
"$GODOT" --headless --path . --script res://tools/art/verify_skater.gd
```

The build checks every vertex's bone membership and normalized weights, verifies
mesh deformation, and samples all actions for finite geometry and IK target
tracking. Godot checks the imported skin, absence of authoring control bones,
clip availability and bone movement when playing the exported animation.

`art/.gdignore` keeps Blender authoring files and validation reports out of Godot's
asset import. Only the `.glb` under `assets/street/` is imported by the game.

## Reviewing a trick together

Start with a YouTube link or a clip. The animator proposes a name, marks the frames
that distinguish the trick, and calls out any foot or board motion hidden by the camera.
Keep the reference and the in-game take as separate recordings. Post each revision in
the local review room and use frame notes to discuss changes to the rider, board or timing.

Prepare a recording with FFmpeg, then open the address printed by the server.
Frame numbers start at zero. `--first` selects the start in the source at the chosen
frame rate. Each `--pose` marks a frame relative to that start.

```bash
python3 tools/art/trick_review.py prepare ollie.mp4 --name Ollie --revision 1 \
  --frames 75 --pose '0=Load' --pose '5=Pop' --pose '26=Apex' --pose '48=Touchdown'
python3 tools/art/trick_review.py serve
```

Add `--reference` with a timestamped video URL when available. Increment
`--revision` for a new take. Notes are saved in `artifacts/trick-review/notes.sqlite3`
in this workspace and stay attached to the original revision and frame. A paused
frame has a shareable local address such as `/?take=ollie-v1&frame=5`. Each
revision's discussion is also readable at `/api/<take>/notes`.

The `fs_shove` and `bs_shove` clips scoop the rear foot in opposite directions.
Godot adds the half-turn and keeps the ends swapped at the catch.
The `impossible` clip moves the board marker around the rear toe as the
lead knee rises. Its offset is local to the rig and never moves the player.

The eight directional grab clips are `nosegrab`, `shifty_mute`, `indy`,
`one_foot_tail`, `tailgrab`, `crossbone`, `method` and `benihana`. The
one-foot tailgrab kicks the front foot forward. Benihana extends the rear
foot behind the deck. The original `melon` clip remains for recorded sessions.

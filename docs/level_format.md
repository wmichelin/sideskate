# SideSkate level format (`.ssk`)

ASCII-first layout language. World size is derived from the glyph grid × global cell size.  
Top row = **far** (high Z). Bottom row = **near** (low Z). X increases left → right.

## Structure

```text
ssk 2
name my_level
# optional header comments / keys:
# pipe_radius 150
# deck_height 150
---
layer 0
height 0
(((==========================)))
(((=============@============)))
(((==========================)))
```

1. **Header** — `ssk 2`, keys, `#` comments, blank lines  
2. **`---`** — required separator before layer blocks  
3. **Layer blocks** — one or more `layer N` / `height H` / ASCII map grids  

Files in `levels/` whose names start with `_` (e.g. `_template.ssk`) are templates only — the start menu ignores them.

Daily Spot courses live in `levels/daily/`. The map’s `name` matches a title in [DailySpots](../scripts/daily_spots.gd), and its filename uses the same title in snake case. Keep these names distinct from the school and free skate parks because the simulation selects goals by name. The calendar uses the order of `SPOTS` and repeats every 16 UTC days. Reordering it changes which course a saved date refers to.

The renderer uses the title to select a skyline, sky and surface colors. It paints gold takeoff marks before raised rails. Leave six cells of clear approach on the left of each such rail. The [daily route tests](../tests/sim/test_daily_spots.gd) check the opening obstacle and bank a gold combo in every course.

All map rows in a layer must be the **same length**. Every layer shares the same W×H. Uneven widths are a hard error.

`ssk 1` (single map, no layers) is **rejected**.

## World size

Level extents are automatic:

- `width = columns × cell_size_x` (default cell X = **47**)
- `depth = rows × cell_size_z` (default cell Z = **47**, matching X so glyphs are square)

Add glyphs to grow the plaza; do not set `width` / `depth` in the header (ignored if present). Cell sizes are game-wide (RampLevel exports + TUNING sliders `cell x` / `cell z`).

The pipe/ramp X footprint follows run width (`(((` → 3 × cell_x). Height rise
follows run width × `step_height`, or the legacy `pipe_radius` override. Pipe
cross-sections are elliptical when footprint and rise differ; coping height is
`base + rise`. The 3D mesh samples the same compiled shape used by simulation.
Deck bands use their compiled top heights.

The active view uses `CameraRig3D` (distance, pitch, yaw and field of view).
Legacy projection parameters remain in presentation/debug helpers; they are not
`.ssk` geometry or gameplay inputs.

## Header keys

| Key | Required | Meaning |
|-----|----------|---------|
| `ssk 2` | yes (first line) | Format version |
| `name` | no | Level id (default: filename) |
| `pipe_radius` | no | Legacy height override for pipe/ramp rise; footprint still from glyph run × `cell_w` |
| `deck_height` | no | Override **rise** for all `#` decks (added to layer height) |
| `step_height` | no | Per-glyph-cell height rise for pipes/ramps (default = **40**, under `cell_w` so ramps are flatter than 45°). Debug TUNING `step height` / `RampLevel.step_height` forces this at load. |
| `layout round` | no | Single square floor at height 0, equal cell sizes, at least 42 cells per side. The outside nine cells form a circular bank. Use floor, spawn, hips, rails and curbs only. Each raised bar (`-` or `R`) sits on a rounded funbox extending 2.8 cells to either side and past both ends. Leave the full footprint clear. |
| `rim wall <center> <width>` | no | Repeat on a round floor to add curved wallrides. Angles are degrees measured from +X toward +Z, with a full width of 10–180°. Arcs may cross ±180° and must not overlap. |
| `rim quarter <center> <width>` | no | Uses the same angle and width as a wall. The quarter rises beyond the bank, so put it in a corner with room for the whole lip. Wall and quarter arcs must stay separate. |
| `challenge endless_line` | no | Continuous flat, curb and wall rows. A central spawn and at least 160 columns leave room for the camera on both sides. The period is one quarter of the width. |
| `challenge endless_spines` or `challenge endless_rails` | no | Six identical bays of at least 40 cells each. Joins must be clear flat or continuous rear wall. The period covers two bays so adjacent rails have distinct IDs even across the join. |
| `challenge rail_line` | no | Optional rightward practice line with one or more parallel rails of equal X span and base height. The lane nearest spawn sets the takeoff line. Any lane counts. Charge and pop, grind, leave the rail, and keep rolling beyond its far end for 15 grounded physics ticks. |
| `spawn_facing` | no | Spawn horizontal facing: `l` or `r` (default `r`) |

`@` may sit on any layer; the skater spawns at that layer’s `height` (`LevelSpec.spawn_height`).

Deprecated (ignored with a warning): `width`, `depth`, `perspective_inset`, `far_geometry_scale`, `reference_depth`, `reference_width`.

## Layer blocks

```text
---
layer 0
height 0
(((======)))
(((==@===)))
(((======)))
---
layer 1
height 120
....====....
....====....
....====....
```

| Directive | Meaning |
|-----------|---------|
| `layer N` | Story index (unique; usually 0, 1, …) |
| `height H` | Absolute logical floor height for this story |

- Layer **0** defines the playable **footprint**: any non-space cell is playable.  
- Upper layers must use `.` for holes **inside** that footprint — never space (space = solid invisible wall).
- One `@` spawn total across all layers (player starts at that story’s `height`).

## Glyphs

| Glyph | Kind | Height |
|-------|------|--------|
| `=` | Floor at layer height | `layer.height` |
| `x` / `X` | Lava pad (solid; lethal when grounded) | `layer.height` |
| `.` | Hole (nil) on this layer — fall through | — |
| `#` | Deck (spine / coping flat) | `layer.height + pipe/ramp rise` |
| `@` | Spawn + floor | `layer.height` |
| `w` | Freestanding wall | Solid deck four steps tall with a landable top. Run along X with open floor alongside for wallrides. No adjoining ramp required. |
| `c` | Slappy curb (along-X run over floor) | 10 high, 13 wide. Roll onto either end, steer in from the side or land on top at speed for an automatic grind. |
| `o` / `O` | Small / large hip in a round layout | One center glyph creates a smooth bank with a flat top, radius 5.5 or 8.5 cells. Keep hips, rails and spawn clear of one another and inside the flat. |
| `R` / `C` | Straight grind bar / slappy curb in any of eight directions | Use at least two matching cells in a row, column or diagonal. Matching runs must not touch, even at corners. Ends extend half a step past the endpoint centers. Height and catch match the corresponding horizontal obstacles. |
| `-` | Grind rail (along-X run) | top = `layer.height + RAIL_OFFSET`; thickness tunable |
| `(` | Left-facing pipe (lip on **right** edge of run) | `base + rise·(1−cosθ)` |
| `)` | Right-facing pipe (lip on **left** edge of run) | `base + rise·(1−cosθ)` |
| `<` | Left-facing **ramp** (lip on **right** edge of run) | `base + rise·u` (straight incline) |
| `>` | Right-facing **ramp** (lip on **left** edge of run) | `base + rise·u` (straight incline) |

Pipe/ramp **footprint X** = `run_cells × cell_w`. **Height rise** = `run_cells × step_height` (shared header; default `step_height = 40`). Examples: `)` / `>` → 1×H; `))` / `>>` → 2×H. When `step_height ≠ cell_w`, pipes are elliptical (rx ≠ ry) and ramps are not 45°.
| space | Solid invisible wall (never enter; not a kill) | — |

## Deck height

For each connected `#` component on a layer:

1. Header `deck_height` → one flat deck at `layer.height + deck_height` (no Z split).  
2. Otherwise, each grid row of the component takes the abutting pipe/ramp **rise**
   (4-neighbor `()` / `<>` on that layer). Contiguous equal-rise rows form a **Z-band**;
   each band emits one flat deck at `layer.height + rise`.  
3. Same row with unequal left/right abutting rises → **compile error** (no silent max).  
4. Error if a deck row (or the whole component under override rules) has no neighboring
   pipe/ramp and no header override.

Hard step between bands: tall→short is an open ledge (free air / fall); short→tall is a
riser crash via the tall deck’s open-side feature wall. Matching run widths are required
**per Z band**, not for the whole `#` strip.

Ramp peak height uses the same rise as a pipe of equal run width (`base + R`), so
`>===<` and `)===(` both lift the deck to matching coping height.

## Spine example

```text
ssk 2
name spine_demo
---
layer 0
height 0
(((=========)))##(((=========)))
(((=========)))##(((=========)))
(((=============@============)))
(((==========================)))
(((==========================)))
```

`)))##(((` = right-pipe → elevated deck spine → left-pipe.  
Left and right pipe runs in each Z band must share the same width so coping height matches.

## Ramp example

```text
ssk 2
name ramp_demo
---
layer 0
height 0
>>>=======<<<
>>>=======<<<
>>>===@===<<<
>>>=======<<<
>>>=======<<<
```

`>>>=======<<<` = right-ramp → floor → left-ramp.  
`>===(` = right-ramp → floor → left-pipe. Use `#` for a raised deck.

Riding off a ramp peak launches free air along the incline tangent — **no X-lock /
hang**. Stick fly-out / spine / acid do not originate from ramps.

## Multi-story example

See `debug_levels/layered_demo.ssk`: ground halfpipe plus an upper floor with a hole. Ride the pipe to the upper story, or fall through `.` cells with gravity.

## Sampling

`RampLevel.sample(...)` is a **presentation / debug** helper for cell highlight and mesh projection. It is **not** gameplay contact authority — the analytical sim uses `SurfaceQuery` over the compiled `ParkModel`.

Optional sticky preferences exist only so debug underfoot labels can stay on a pipe footprint while inspecting; they do not drive `PlayerSim`.

## Scaling

Grid `W`×`H`, cell size `cw = cell_size_x`, `ch = cell_size_z`.

Tile `(col, row)` with `row=0` at top/far:

- `x ∈ [col·cw, (col+1)·cw]`
- `z ∈ [(H-1-row)·ch, (H-row)·ch]`

## Derived topology (analytical sim)

The glyph language is unchanged. The analytical compiler (`scripts/sim/idl_compiler.gd`)
derives an immutable park model from the grid:

### Pipe lofts

Same-side contiguous `(` / `)` cells form a pipe component. Per ASCII row:
**footprint** `radius` = run width × `cell_w`; **height** `rise` = run width ×
`step_height` (default `40`; header `pipe_radius` forces rise only). Across Z,
`lip(z)`, `radius(z)`, `rise(z)`, and `base(z)` are joined with monotone
interpolation that does not overshoot. Runtime logic never branches on layer
index — layers only contribute absolute heights at compile time.

### Ramp lofts

Same-side contiguous `<` / `>` cells form a triangular ramp component with the same
footprint/rise rules as pipes. Profile is linear (45° when `radius == rise`):
`u ∈ [0,1]` from lip→peak, `height = base + rise·u`, `x` = lip ± `radius·u`. Peak leave is
ordinary free air (no hang).

### Coping classification

Every pipe coping edge is classified exactly once:

| Class | When | Behavior |
|-------|------|----------|
| `OPEN` | No outward solid at coping height | Explicit fly-out allowed |
| `SUPPORT_SEAM` | Outward `=` floor matches coping height (within seam eps) | Auto-roll onto that floor |
| `WALL_EXTENSION` | Outward floor above coping, or taller opposite pipe (cross-story) | Climb to effective lip; mount floor or air/fly |
| `SHARED_SPINE` | Opposite-facing coping at matching height (`)))##(((`, `)))(((`) | Spine target relation |

An outward `#` deck remains `OPEN` even when its top matches the coping. It does
not become a support seam: fly-out and descending deck contact use the movement
contract's explicit air-contact rules. See [`movement_contract.md`](movement_contract.md).

### Support footprints and consumers

Support patches retain their outer polygon and interior holes. A hole is absent
support, even when surrounded by one connected floor/deck component. Sim queries
and generated mesh triangles must agree on that footprint.

`RampLevel` supplies the compiled `ParkModel` to `PlayerSim` and the shared
`MeshPart` geometry pipeline. Visual and Godot collision consumers use that model;
Godot collision remains non-authoritative. Geometry agreement is checked with
sampled positions/normals and footprint tests, not by copying a model-hash label.

### Validation

Ambiguous geometry is a hard compile error with layer/row/column/glyph context:
self-intersecting lofts, mismatched shared-spine heights, unclassifiable deck–pipe
contacts, and duplicate nondeterministic targets.

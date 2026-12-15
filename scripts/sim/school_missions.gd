class_name SchoolMissions
extends RefCounted
## Actions demonstrated this tick. Profile eligibility never affects the replay.

const PARK := "Rail School"
enum { ROLL = 1, LANES = 2, OLLIE = 4, FLIP = 8, GRIND = 16, GRAB = 32, LINK = 64, TRANSFER = 128,
	CHANGE = 256, TRIO = 512, MANUAL = 1024, REVERT = 2048, COMBO = 4096, SCORE = 8192,
	WALL = 16384, SPIN = 32768 }
const COMBO_TARGET := 2000
const SCORE_TARGET := 5000
const ALL_GRABS := 0x1ff # Eight current grabs and the saved Melon bit.
const BASICS := ROLL | LANES | OLLIE | FLIP
const STREET := BASICS | GRIND | CHANGE | WALL | REVERT | MANUAL
const AIR := GRAB | SPIN | LINK | TRIO | TRANSFER | COMBO | SCORE
const NAMES := {
	ROLL: "Get Rolling", LANES: "Change Lanes", OLLIE: "Ollie", FLIP: "First Flip",
	GRIND: "First Slappy", WALL: "Wallride", CHANGE: "Switch Grinds",
	REVERT: "Flat Revert", MANUAL: "Manual Combo",
	TRANSFER: "Spine Transfer", GRAB: "Grab Some Air", SPIN: "Spin 180",
	TRIO: "Grab Trio", LINK: "Link It Up", COMBO: "High Combo", SCORE: "High Score",
}
var lesson := STREET
const FIELDS := ["events", "roll", "near_z", "far_z", "ground_pop", "landed_parts",
	"changed_grind", "grabs"]
var changed_grind := false
var grabs := 0
var events := 0
var roll := 0.0
var near_z := 0.0
var far_z := 0.0
var ground_pop := false
var landed_parts := 0


static func count(done: int) -> int:
	var total := 0
	for id in NAMES:
		if done & id:
			total += 1
	return total


static func available(done: int) -> int:
	return (STREET | AIR) & ~done


## An ollie alone does not add a multiplier. Require a trick on each side.
static func manual_combo(parts: Array) -> bool:
	var trick := false
	var linked := false
	for part in parts:
		if part in ["Manual", "Nose Manual"] and trick:
			linked = true
		elif part in TrickRun.GRAB_NAMES or part in ["Slappy", "Wallride"] or part in TrickRun.GRIND_NAMES or TrickRun.NAMES.find(part) in TrickRun.SWIPES:
			if linked:
				return true
			trick = true
	return false


func observe(model: ParkModel, state: SimState, run: TrickRun, previous: Vector3,
		wish: Vector2, flat_pop: bool, landed: bool, switched: bool, reverted: bool) -> void:
	events = 0
	grabs = 0
	if state.falling or not state.alive:
		changed_grind = false
		ground_pop = false
		landed_parts = 0
		roll = 0.0
		return
	if switched:
		changed_grind = true
	if reverted:
		events |= REVERT
	if run.award > 0:
		if "Revert" in run.parts:
			events |= REVERT
		if run.best_combo >= COMBO_TARGET:
			events |= COMBO
		if run.score >= SCORE_TARGET:
			events |= SCORE
		if manual_combo(run.parts):
			events |= MANUAL
		if not landed:
			landed_parts = 0
	if flat_pop:
		ground_pop = true
	if state.is_grounded() and model.patches.has(state.surface_id) and run.stance == TrickRun.Stance.RIDE:
		var dx := state.position.x - previous.x
		if is_zero_approx(state.tangent_velocity.x):
			if absf(roll) >= 2.0 * model.cell_w and wish.x * roll < 0.0:
				events |= ROLL
			roll = 0.0
		else:
			if roll == 0.0:
				near_z = previous.y
				far_z = previous.y
			roll += dx
			near_z = minf(near_z, state.position.y)
			far_z = maxf(far_z, state.position.y)
			if far_z - near_z >= model.cell_h:
				events |= LANES
	else:
		roll = 0.0
	if state.is_grinding():
		ground_pop = false
	if not landed:
		return
	# A manual preserves earlier moves. Count only the newly landed segment.
	var flipped := false
	var grabbed := false
	for part in run.parts.slice(landed_parts):
		if part == "Ollie" and ground_pop:
			events |= OLLIE
		elif TrickRun.NAMES.find(part) in TrickRun.SWIPES:
			flipped = true
			events |= FLIP
		elif part in TrickRun.GRAB_NAMES:
			events |= GRAB
			grabbed = true
			grabs |= 1 << TrickRun.GRAB_NAMES.find(part)
		elif part == "Slappy" or part in TrickRun.GRIND_NAMES:
			events |= GRIND
			if changed_grind:
				events |= CHANGE
		elif part == "Spine":
			events |= TRANSFER
		elif part.ends_with("°"):
			events |= SPIN
		elif part == "Wallride":
			events |= WALL
	changed_grind = false
	if flipped and grabbed:
		events |= LINK
	ground_pop = false
	landed_parts = run.parts.size() if run.stance != TrickRun.Stance.RIDE else 0

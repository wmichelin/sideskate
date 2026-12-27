class_name SchoolMissions
extends RefCounted
## Actions demonstrated this tick. Profile eligibility never affects the replay.

const PARK := "Rail School"
# Reserve retired bits 2, 1024 and 2048. A past manual combo is not a rail link.
enum { ROLL = 1, OLLIE = 4, FLIP = 8, GRIND = 16, GRAB = 32, LINK = 64, TRANSFER = 128,
	CHANGE = 256, TRIO = 512, COMBO = 4096, SCORE = 8192, WALL = 16384, SPIN = 32768,
	FIFTY = 65536, SLIDE = 131072, EXIT = 262144, CHAIN = 524288 }
const LEGACY_BASICS := ROLL | 2 | OLLIE | FLIP
const COMBO_TARGET := 2000
const SCORE_TARGET := 5000
const ALL_GRABS := 0x1ff # Eight current grabs and the saved Melon bit.
const TUTORIAL := ROLL | OLLIE | FLIP
const BASICS := TUTORIAL | WALL
const STREET := BASICS | GRIND | CHANGE
const AIR := GRAB | SPIN | LINK | TRIO | TRANSFER
const RAILS := FIFTY | SLIDE | EXIT | CHAIN | COMBO | SCORE
const NAMES := {
	ROLL: "Get Rolling", OLLIE: "Ollie", FLIP: "First Flip", WALL: "Wallride",
	GRIND: "First Slappy", CHANGE: "Switch Grinds",
	TRANSFER: "Spine Transfer", GRAB: "Grab Some Air", SPIN: "Spin 180",
	TRIO: "Grab Trio", LINK: "Link It Up",
	FIFTY: "First 50-50", SLIDE: "Boardslide", EXIT: "Flip Out", CHAIN: "Rail to Rail",
	COMBO: "High Combo", SCORE: "High Score",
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
	return (STREET | AIR | RAILS) & ~done


## Read the banked combo in order. Two different rails must bracket a manual.
static func rail_chain(run: TrickRun) -> bool:
	var index := 0
	var manual := false
	for part in run.parts:
		if part in ["Manual", "Nose Manual"] and index > 0:
			manual = true
		elif part in TrickRun.GRIND_NAMES:
			if index >= run.rails.size():
				return false
			if manual and run.rails[index] != run.rails[index - 1]:
				return true
			index += 1
			manual = false
	return false


func observe(model: ParkModel, state: SimState, run: TrickRun, previous: Vector3,
		wish: Vector2, flat_pop: bool, landed: bool, switched: bool) -> void:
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
	if run.award > 0:
		if rail_chain(run):
			events |= CHAIN
		if run.best_combo >= COMBO_TARGET:
			events |= COMBO
		if run.score >= SCORE_TARGET:
			events |= SCORE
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
			roll += dx
	else:
		roll = 0.0
	if state.is_grinding():
		ground_pop = false
	if not landed:
		return
	# A manual preserves earlier moves. Count only the newly landed segment.
	var rail_exit := false
	var flipped := false
	var grabbed := false
	for part in run.parts.slice(landed_parts):
		if part == "Ollie" and ground_pop:
			events |= OLLIE
		elif TrickRun.NAMES.find(part) in TrickRun.SWIPES:
			flipped = true
			events |= FLIP
			if rail_exit:
				events |= EXIT
		elif part in TrickRun.GRAB_NAMES:
			events |= GRAB
			grabbed = true
			grabs |= 1 << TrickRun.GRAB_NAMES.find(part)
		elif part == "Slappy" or part in TrickRun.GRIND_NAMES:
			events |= GRIND
			rail_exit = true
			if part == "Grind" and lesson == RAILS:
				events |= FIFTY
			elif part == "Boardslide":
				events |= SLIDE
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

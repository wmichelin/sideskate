class_name SchoolMissions
extends RefCounted
## Actions demonstrated this tick. Profile eligibility never affects the replay.

const PARK := "Rail School"
enum { ROLL = 1, LANES = 2, OLLIE = 4, FLIP = 8, GRIND = 16, GRAB = 32, LINK = 64, TRANSFER = 128 }
const BASICS := ROLL | LANES | OLLIE | FLIP
const NAMES := {
	ROLL: "Get Rolling", LANES: "Change Lanes", OLLIE: "Ollie", FLIP: "First Flip",
	GRIND: "First Grind", GRAB: "Grab Some Air", LINK: "Link It Up", TRANSFER: "Transfer",
}
const FIELDS := ["events", "roll", "near_z", "far_z", "ground_pop", "landed_parts"]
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
	var open := ROLL
	if done & ROLL:
		open |= LANES | OLLIE
	var basics := count(done & BASICS)
	if basics >= 2:
		open |= FLIP
	if basics >= 3:
		open |= GRIND | GRAB
	if basics == 4:
		open |= LINK | TRANSFER
	return open & ~done


func observe(model: ParkModel, state: SimState, run: TrickRun, previous: Vector3,
		wish: Vector2, flat_pop: bool, landed: bool) -> void:
	events = 0
	if state.falling or not state.alive:
		ground_pop = false
		landed_parts = 0
		roll = 0.0
		return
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
			if far_z - near_z >= RailLine.depth_target(model) - model.spawn_z:
				events |= LANES
	else:
		roll = 0.0
	if state.is_grinding():
		ground_pop = false
	if not landed:
		return
	# A manual preserves earlier moves. Count only the newly landed segment.
	var flips := 0
	for part in run.parts.slice(landed_parts):
		if part == "Ollie" and ground_pop:
			events |= OLLIE
		elif TrickRun.NAMES.find(part) in TrickRun.SWIPES:
			flips += 1
			events |= FLIP
		elif part in TrickRun.GRAB_NAMES:
			events |= GRAB
		elif part in TrickRun.GRIND_NAMES:
			events |= GRIND
		elif part == "Spine":
			events |= TRANSFER
	if flips >= 2:
		events |= LINK
	ground_pop = false
	landed_parts = run.parts.size() if run.stance != TrickRun.Stance.RIDE else 0

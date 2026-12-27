class_name BridgeTrial
extends RefCounted
## Assisted courses use the same movement and landing rules for both goals.
## Ground steering and rail catch are assisted. All movement goes through PlayerSim.

const COURSE := "res://levels/bridge/bridge_run.ssk"
const SPLIT := "res://levels/bridge/neon_split.ssk"
const RELAY := "res://levels/bridge/pier_relay.ssk"
const COURSES := [COURSE, SPLIT, RELAY]
const TITLES := ["Bridge Run", "Neon Split", "Pier Relay"]
# Three stamps per course. Keep the original bits for saved Bridge Run lines.
const STREET := 1
const BOTH := 2
const MIX := 4
const PAIR := 1
const TRIPLE := 2
const SPIN := 4
const LINK := 1
const FLIP_IN := 2
const FLIP_OUT := 4
const ALL := LINK | FLIP_IN | FLIP_OUT
# Full charge on this curb clears the gap when released in the last 2.5 m.
const WINDOW := 250.0
# On Neon Split, release 3–4.3 m before the end for the street, or
# inside the last 2.5 m for the second rail. Both assume a full charge.
const STREET_FAR := 430.0
const STREET_NEAR := 300.0
const EXIT_WINDOW := 240.0

var course: String
var rails: Array[RailSurface] = []
var rail_number := 0
var last_jump := -1.0
var charged := false
var start: float
var edge: float
var end: float
var curb_id := ""
var takeoff := -1.0
var rail_start: float
var started := false
var caught: bool:
	get:
		return rail_number > 0
var finished := false
var bank := 0
var marks := 0
var names: Array = []
var early := false


func _init(model: ParkModel) -> void:
	var index := TITLES.find(model.name)
	course = COURSES[index] if index >= 0 else COURSE
	start = model.spawn_x
	for rail: RailSurface in model.rails.values():
		if rail.curb:
			curb_id = rail.id
			edge = rail.x_max
		else:
			rails.append(rail)
	rails.sort_custom(func(a: RailSurface, b: RailSurface): return a.x_min < b.x_min)
	if not rails.is_empty():
		rail_start = rails[0].x_min
		end = rails[0].x_max


func has_next_rail() -> bool:
	return rail_number < rails.size()


func split_choice() -> bool:
	return course == SPLIT and rail_number == 1


func _contact(id: String) -> void:
	if id == curb_id:
		# An early jump may land back on the curb. Offer the gap again.
		takeoff = -1.0
		early = false
	elif has_next_rail() and id == rails[rail_number].id:
		rail_start = rails[rail_number].x_min
		end = rails[rail_number].x_max
		rail_number += 1
		last_jump = -1.0


func step(sim: PlayerSim, held: bool, release: bool, trick := TrickRun.NONE, spin := 0) -> void:
	if finished or (not started and not held):
		return
	started = true
	var state := sim.state
	var pop := release and state.has_support()
	if pop:
		last_jump = state.position.x
	if pop and not caught:
		takeoff = state.position.x
		early = takeoff < edge - WINDOW
	var beyond := state.position.x >= edge and not state.is_grinding()
	sim.set_input(Vector2.RIGHT, false, false, held and state.has_support(), pop,
			spin < 0, spin > 0, true, false, 0.0, trick if pop else TrickRun.NONE)
	sim.tick()
	charged = is_equal_approx(sim.ollie_charge, 1.0)
	if state.is_grinding():
		_contact(state.grind_rail_id)
	if sim.tricks.award > 0:
		bank = sim.tricks.award
		names = sim.tricks.parts.duplicate()
		marks = _stamps(sim.tricks.rails)
		finished = true
	elif state.falling or not state.alive or state.tick >= 480 or (beyond and state.is_grounded() and not caught):
		finished = true


func _stamps(contacts: Array) -> int:
	if not caught or not contacts.has(curb_id) or not contacts.has(rails[0].id):
		return 0
	if course == COURSE:
		return _measure(names)
	# Repeating the same rail cannot stand in for a different obstacle.
	if contacts.size() != rail_number + 1 or contacts[0] != curb_id:
		return 0
	for i in rail_number:
		if contacts[i + 1] != rails[i].id:
			return 0
	if course == RELAY:
		if rail_number < 2:
			return 0
		if has_next_rail():
			return PAIR
		var spun := names.any(func(part: String): return part.ends_with("°"))
		return PAIR | TRIPLE | (SPIN if spun else 0)
	var result := 0
	if not has_next_rail():
		result = BOTH
	elif _measure(names) & FLIP_OUT:
		result = STREET
	var flips := {}
	for part in names:
		if TrickRun.NAMES.find(part) > TrickRun.Kind.OLLIE:
			flips[part] = true
	if result != 0 and flips.size() >= 2:
		result |= MIX
	return result


static func _measure(parts: Array) -> int:
	var result := LINK
	var flip := false
	var passed_rail := false
	for part in parts:
		if part == "Slappy":
			flip = false
		elif TrickRun.GRIND_NAMES.has(part):
			if not passed_rail and flip:
				result |= FLIP_IN
			passed_rail = true
			flip = false
		elif TrickRun.NAMES.find(part) > TrickRun.Kind.OLLIE:
			flip = true
	# A regrind is still part of the rail. Only the last exit counts.
	if flip and passed_rail:
		result |= FLIP_OUT
	return result

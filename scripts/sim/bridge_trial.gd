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
const FLIP_POINTS := 300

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
var first_flip := TrickRun.NONE
var mixed := false
var _hop_points := 0
var _moves_at_grind := 0
var _repeat_moves := 0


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


# Keep the base points for a hop back onto the same obstacle. Only a
# new obstacle or a clean exit can grow the Quick Lines multiplier.
func _record_grind(run: TrickRun) -> void:
	var moves := run.parts.size() - run.parts.count(TrickRun.NAMES[TrickRun.Kind.OLLIE])
	if run.rails.size() > 1 and run.rails[-1] == run.rails[-2]:
		_repeat_moves += moves - _moves_at_grind
	_moves_at_grind = moves


func repeated_grind() -> bool:
	return _repeat_moves > 0


# A single swipe, number or pad button does the same work in Quick Lines.
# Keep park trick values intact and equalize flips only in this score.
func _flip_credit(kind: int) -> int:
	return FLIP_POINTS - TrickRun.POINTS[kind] if kind > TrickRun.Kind.OLLIE else 0


# Count different flips only when landing on a new obstacle or riding away.
# At contact the trick has landed, but the new grind starts on the next tick.
func _land(run: TrickRun, start: int, before: int, rail: String) -> void:
	var repeat: bool = not rail.is_empty() and not run.rails.is_empty() and rail == run.rails.back()
	var added := 0
	for i in range(start, run.parts.size()):
		var kind := TrickRun.NAMES.find(run.parts[i])
		if kind <= TrickRun.Kind.OLLIE:
			continue
		if repeat:
			added += _flip_credit(kind)
		elif first_flip == TrickRun.NONE:
			first_flip = kind
		elif first_flip != kind:
			mixed = true
	if repeat:
		# Keep the trick and spin once, outside the line's multiplier.
		_hop_points += run.base - before + added


func multiplier(combo: Dictionary) -> int:
	return maxi(1, combo.multiplier - _repeat_moves) + int(mixed)


func points(combo: Dictionary) -> int:
	var subtotal: int = combo.points
	for part in combo.names:
		subtotal += _flip_credit(TrickRun.NAMES.find(part))
	return subtotal + maxi(0, subtotal - _hop_points) * (multiplier(combo) - 1)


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
	var grinds := sim.tricks.rails.size()
	var airborne := state.is_airborne()
	var start_move := sim.tricks.parts.size()
	var before := sim.tricks.base
	sim.tick()
	if airborne and state.has_support() and not state.falling:
		_land(sim.tricks, start_move, before, state.grind_rail_id if state.is_grinding() else "")
	if sim.tricks.rails.size() > grinds:
		_record_grind(sim.tricks)
	charged = is_equal_approx(sim.ollie_charge, 1.0)
	if state.is_grinding():
		_contact(state.grind_rail_id)
	if sim.tricks.award > 0:
		# The approach curb scores in Free Skate. Here the player has
		# to reach the raised rail to post a solo score or win a turn.
		if caught and sim.tricks.rails.has(rails[0].id):
			bank = points(sim.tricks.combo())
			names = sim.tricks.parts.duplicate()
			marks = _stamps(sim.tricks.rails)
		finished = true
	elif state.falling or not state.alive or state.tick >= 480 or (beyond and state.is_grounded() and not caught):
		finished = true


func _stamps(contacts: Array) -> int:
	if not caught or not contacts.has(curb_id) or not contacts.has(rails[0].id):
		return 0
	if course == COURSE:
		return _measure(contacts)
	# A second attempt on the approach curb is fine. Each raised rail
	# must then appear exactly once in route order.
	var approach := 0
	while approach < contacts.size() and contacts[approach] == curb_id:
		approach += 1
	if approach == 0 or contacts.size() != rail_number + approach:
		return 0
	for i in rail_number:
		if contacts[i + approach] != rails[i].id:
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
	elif _measure(contacts) & FLIP_OUT:
		result = STREET
	if result != 0 and mixed:
		result |= MIX
	return result


func _measure(contacts: Array) -> int:
	var result := LINK
	var flip := false
	var passed_rail := false
	var contact := 0
	for part in names:
		if part == "Slappy" or TrickRun.GRIND_NAMES.has(part):
			# TrickRun records one ID per grind. A Boardslide can be a
			# curb landing too, so the pose alone cannot identify a rail.
			if contacts[contact] == rails[0].id and not passed_rail:
				if flip:
					result |= FLIP_IN
				passed_rail = true
			contact += 1
			flip = false
		elif TrickRun.NAMES.find(part) > TrickRun.Kind.OLLIE:
			flip = true
	# A regrind is still part of the rail. Only the last exit counts.
	if flip and passed_rail:
		result |= FLIP_OUT
	return result

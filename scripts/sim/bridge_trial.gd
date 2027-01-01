class_name BridgeTrial
extends RefCounted
## Assisted courses use the same movement and landing rules for both goals.
## Hold alone takes the straight approach. Steering takes over for the rest of the run.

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
var takeoff_charge := 0.0
var rail_start: float
var started := false
var caught: bool:
	get:
		return rail_number > 0
var finished := false
var timed_out := false
var bank := 0
var marks := 0
var names: Array = []
var early := false
var first_flip := TrickRun.NONE
var mixed := false
var _hop_points := 0
var _repeated_rail := false
var _flip_marks := 0
var _repeat_moves := 0
var _steering := SteeringInput.new()
var _heading := Vector2.RIGHT
var _assisted := true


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
		takeoff_charge = 0.0
		early = false
	elif has_next_rail() and id == rails[rail_number].id:
		rail_start = rails[rail_number].x_min
		end = rails[rail_number].x_max
		rail_number += 1
		last_jump = -1.0


func repeated_grind() -> bool:
	return _repeated_rail or _repeat_moves > 0


# A single swipe, number or pad button does the same work in Quick Lines.
# Keep park trick values intact and equalize flips only in this score.
func _flip_credit(kind: int) -> int:
	return FLIP_POINTS - TrickRun.POINTS[kind] if kind > TrickRun.Kind.OLLIE else 0


# Count different flips only when landing on a new obstacle or riding away.
# At contact the trick has landed, but the new grind starts on the next tick.
func _land(run: TrickRun, start: int, before: int, rail: String) -> void:
	# Only a scored grind can be repeated. Touching the beginning of
	# the curb and immediately jumping has not earned that grind yet.
	var repeat: bool = not rail.is_empty() and not run.rails.is_empty() and rail == run.rails.back()
	if repeat:
		# An immediate jump can leave the rail without recording any
		# grind distance. Count the hop at contact even in that case.
		if rail != curb_id:
			_repeated_rail = true
		_hop_points += run.base - before
	for i in range(start, run.parts.size()):
		var kind := TrickRun.NAMES.find(run.parts[i])
		if repeat:
			_hop_points += _flip_credit(kind)
			if kind != TrickRun.Kind.OLLIE:
				_repeat_moves += 1 # Includes spins.
		elif kind > TrickRun.Kind.OLLIE:
			if not rails.is_empty() and rail == rails[0].id:
				_flip_marks |= FLIP_IN
			elif rail.is_empty() and caught:
				_flip_marks |= FLIP_OUT
			if first_flip == TrickRun.NONE:
				first_flip = kind
			elif first_flip != kind:
				mixed = true


func multiplier(combo: Dictionary) -> int:
	return maxi(1, combo.multiplier - _repeat_moves) + int(mixed)


func points(combo: Dictionary) -> int:
	var subtotal: int = combo.points
	for part in combo.names:
		subtotal += _flip_credit(TrickRun.NAMES.find(part))
	return subtotal + maxi(0, subtotal - _hop_points) * (multiplier(combo) - 1)


func step(sim: PlayerSim, held: bool, release: bool, trick := TrickRun.NONE, spin := 0,
		axis := Vector2.ZERO) -> void:
	if finished:
		return
	if maxf(absf(axis.x), absf(axis.y)) >= 0.15:
		_assisted = false
	if not started and not held and _assisted:
		return
	started = true
	var state := sim.state
	var pop := release and state.has_support()
	if pop:
		last_jump = state.position.x
	if pop and not caught:
		takeoff = state.position.x
		takeoff_charge = sim.ollie_charge
		early = takeoff < edge - WINDOW
	var beyond := state.position.x >= edge and not state.is_grinding()
	_heading = SteeringInput.travel_direction(sim, _heading)
	_steering.sample(sim, axis, false, _heading, held)
	# A re-hold in flight prepares the next rail jump without starting a
	# manual on the street. Use the original straight-line timing for the
	# assisted run. The first manual input hands over to park carving.
	sim.set_input(Vector2.RIGHT if _assisted else _steering.wish, _steering.transfer, false,
			held and state.has_support(), pop, spin < 0 or _steering.spin < 0,
			spin > 0 or _steering.spin > 0, true, false, 0.0, trick if pop else TrickRun.NONE,
			Vector2.ZERO, TrickRun.NONE, _steering.turn, 0.0, _steering.stick_held, not _assisted)
	var grinds := sim.tricks.rails.size()
	var airborne := state.is_airborne()
	var start_move := sim.tricks.parts.size()
	var before := sim.tricks.base
	sim.tick()
	if airborne and state.has_support() and not state.falling:
		_land(sim.tricks, start_move, before, state.grind_rail_id if state.is_grinding() else "")
	# TrickRun adds the grind itself only after moving along the rail.
	if grinds > 0 and sim.tricks.rails.size() > grinds and sim.tricks.rails[-1] == sim.tricks.rails[-2]:
		_repeat_moves += 1
	charged = is_equal_approx(sim.ollie_charge, 1.0)
	if state.is_grinding():
		_contact(state.grind_rail_id)
	# A grounded revert on the approach isn't a failed jump.
	if sim.tricks.award > 0 and (airborne or caught or not sim.tricks.rails.is_empty()):
		# The approach curb scores in Free Skate. Here the player has
		# to reach the raised rail to post a solo score or win a turn.
		if caught and sim.tricks.rails.has(rails[0].id):
			bank = points(sim.tricks.combo())
			names = sim.tricks.parts.duplicate()
			marks = _stamps(sim.tricks.rails)
		finished = true
	elif state.falling or not state.alive or (beyond and state.is_grounded() and not caught):
		finished = true
	elif state.tick >= 480:
		timed_out = true
		finished = true


func _stamps(contacts: Array) -> int:
	if not caught or not contacts.has(curb_id) or not contacts.has(rails[0].id):
		return 0
	if course == COURSE:
		return LINK | _flip_marks
	if _repeated_rail:
		return 0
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
	elif _flip_marks & FLIP_OUT:
		result = STREET
	if result != 0 and mixed:
		result |= MIX
	return result

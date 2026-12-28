class_name SkateLesson
extends RefCounted
## One attempt on an authored run-up. Observe the ordinary PlayerSim tick.
## The skater uses the same turning, launch, contact and scoring rules as a park.

enum { BRAKE, CARVE, OLLIE, FLIP, GRAB, SPIN, SWITCH_FLIP, FLIP_GRAB,
	MANUAL, NOSE, PIVOT, LINK, SLAPPY, CHANGE, FIFTY, SLIDE, EXIT, CHAIN,
	WALL, QUARTER, REVERT, SPINE, FLY_OUT, ACID }
enum Result { RIDING, MISSED, LANDED }
const ROOT := "res://levels/tutorial/spots/"
const NAMES := [
	"Push & brake", "Carve", "Ollie", "First flip",
	"Grab", "Spin 180°", "Switch flip", "Flip + grab",
	"Manual", "Nose manual", "Pivot", "Manual link",
	"Slappy", "Change grind", "50-50", "Boardslide",
	"Flip out", "Rail to rail", "Wallride", "Quarter pipe",
	"Revert", "Spine", "Fly-out", "Acid",
]
const RETRY_TICKS := 36
# All distances are measured from the compiled spawn in logical park units.
const STOP := Vector2(435, 1100)
const GATE := Vector2(610, -194)
const GATE_HALF := 147.0
const MANUAL_END := 1490.0
const LANE_HALF := 157.0

var move: int
var result := Result.RIDING
var reason := ""
var retry_ticks := 0
var elapsed := 0
var x := 0.0
var depth := 0.0
var target := 0.0
var pad: SupportPatch
var stairs := false
var window := Vector2.ZERO
var second_window := Vector2.ZERO
var crossed := false
var follow_up := false
var mounted := false
var changed := false
var turned := false
var _last_grind := -1
var _grind_ticks := 0
var _flick_exit := false
var _stopped := 0
var _landed_x := 0.0
var _cleared := false
var _popped := false
var _on_lip := false
var _drop := false


static func path_for(id: int) -> String:
	match id:
		BRAKE, CARVE: return ROOT + "plaza.ssk"
		OLLIE, FLIP: return ROOT + "hurdle.ssk"
		GRAB, SPIN, SWITCH_FLIP, FLIP_GRAB: return ROOT + "stairs.ssk"
		MANUAL, NOSE, PIVOT, LINK: return ROOT + "pad.ssk"
		SLAPPY, EXIT: return ROOT + "ledge.ssk"
		CHANGE: return ROOT + "box.ssk"
		FIFTY, SLIDE: return ROOT + "bar.ssk"
		CHAIN: return ROOT + "double.ssk"
		WALL: return ROOT + "wall.ssk"
		QUARTER, REVERT: return ROOT + "quarter.ssk"
		SPINE: return ROOT + "spine.ssk"
		FLY_OUT: return ROOT + "deck.ssk"
		ACID: return ROOT + "drop.ssk"
	return ""


func _init(id: int, model: ParkModel) -> void:
	move = id
	if id == BRAKE:
		window = STOP
	elif id == CARVE:
		target = GATE.x
	elif id in [MANUAL, NOSE, PIVOT, LINK]:
		for patch: SupportPatch in model.patches.values():
			if patch.kind == SimKinds.SurfaceKind.DECK:
				pad = patch
				target = pad.x_min - model.spawn_x
				window = Vector2(target - 392.0, target - 89.0)
				break
	elif id in [ACID, GRAB, SPIN, SWITCH_FLIP, FLIP_GRAB]:
		var deck := model.get_patch(SurfaceQuery.new(model).top_support(
				model.spawn_x, model.spawn_z, model.spawn_height + 1.0).surface_id)
		target = deck.x_max - model.spawn_x
		stairs = id != ACID
		window = Vector2(target - 366.0, target - 76.0) if stairs else Vector2(target - 165.0, target - 34.0)
	elif not model.rails.is_empty():
		target = INF
		var far := 0.0
		for rail: RailSurface in model.rails.values():
			target = minf(target, rail.x_min - model.spawn_x)
			far = maxf(far, rail.x_min - model.spawn_x)
		if id in [FIFTY, SLIDE, CHAIN]:
			window = Vector2(target - 418.0, target - 142.0)
			if id == CHAIN:
				second_window = Vector2(far - 416.0, far - 145.0)
		elif id not in [SLAPPY, CHANGE, EXIT]:
			window = Vector2(target - 440.0, target - 105.0)


func in_gold() -> bool:
	var zone := second_window if move == CHAIN and follow_up else window
	return zone != Vector2.ZERO and x >= zone.x and x <= zone.y


func _miss(message: String) -> void:
	result = Result.MISSED
	reason = message
	retry_ticks = RETRY_TICKS


func _pass() -> void:
	result = Result.LANDED


## The retry delay is counted only while the game is actually running.
func retry_due() -> bool:
	if result != Result.MISSED:
		return false
	retry_ticks = maxi(0, retry_ticks - 1)
	return retry_ticks == 0


func step(sim: PlayerSim) -> void:
	if result != Result.RIDING:
		return
	var s := sim.state
	var air := s.is_airborne()
	sim.tick()
	x = s.position.x - sim.model.spawn_x
	depth = s.position.y - sim.model.spawn_z
	if s.falling or not s.alive or s.request_fall:
		_miss("Pop sooner" if move in [FIFTY, SLIDE, CHAIN, ACID] else "Try a straighter approach")
		return
	if elapsed == 0 and s.is_grounded() and s.tangent_velocity.is_zero_approx():
		return
	elapsed += 1
	_stopped = _stopped + 1 if s.is_grounded() and s.tangent_velocity.length() < 10.0 else 0
	if pad != null and not crossed and not s.is_airborne() and x >= target - 28.0:
		_miss("Lift in gold to get onto the pad")
		return
	if _stopped >= 24 or elapsed > 480 or x < -75.0:
		_miss("Keep rolling toward the target")
		return
	if sim.model.plaza == null and s.is_grounded() and sim.model.patches.has(s.surface_id) \
			and s.tangent_velocity.x < -50.0:
		_miss("Stay on the approach")
		return
	if sim.model.plaza == null and absf(depth) > (400.0 if move == CARVE else LANE_HALF):
		_miss("Stay between the markers")
		return
	var landed := air and s.is_grounded()
	_popped = _popped or sim.ollie_just_popped
	match move:
		BRAKE:
			if not s.is_grounded():
				_miss("Use the steering side to brake")
			elif x > STOP.y:
				_miss("Brake a little sooner")
			elif s.tangent_velocity.is_zero_approx() and sim.last_wish.x < 0:
				if x >= STOP.x:
					_pass()
				else:
					_miss("Roll farther before braking")
		CARVE:
			if not s.is_grounded():
				_miss("Keep all four wheels down")
			elif x >= GATE.x:
				if absf(depth - GATE.y) <= GATE_HALF:
					_pass()
				else:
					_miss("Turn right sooner" if depth > GATE.y else "Use a shorter turn")
		SLAPPY, CHANGE, EXIT, FIFTY, SLIDE, CHAIN:
			_grind(sim, landed)
		WALL, QUARTER, REVERT, SPINE, FLY_OUT, ACID:
			_transition(sim, landed)
		_:
			_hurdle(sim, landed)
	_last_grind = s.grind_kind if s.is_grinding() else -1


func _hurdle(sim: PlayerSim, landed: bool) -> void:
	var s := sim.state
	var run := sim.tricks
	if s.is_grinding() or (x >= target and not crossed and not s.is_airborne()):
		_miss("Jump before the pad" if pad else ("Jump before the stairs" if stairs else "Jump before the curb"))
		return
	if not crossed and x >= target:
		var height := pad.height if pad else (sim.model.spawn_height if stairs else RailSurface.CURB_HEIGHT)
		if not _popped or s.position.z <= height:
			_miss("Lift earlier in the gold")
			return
		crossed = true
	if landed and not crossed:
		_miss("Wait for the gold before lifting")
		return
	if follow_up:
		_balance_or_exit(sim, landed)
		return
	if not landed:
		return
	if pad != null and s.surface_id != pad.id:
		_miss("Land on the pink pad")
		return
	if stairs and s.position.z > SimTolerances.CONTACT_EPS:
		_miss("Wait longer to clear all four steps")
		return
	if run.landed == TrickRun.NONE:
		_miss("Give the board time to finish")
		return
	var flipped := run.landed in TrickRun.SWIPES
	var grabbed := false
	for part in run.parts:
		if part in TrickRun.GRAB_NAMES:
			grabbed = true
			break
	if move == OLLIE and flipped:
		_miss("Lift without a flick for an Ollie")
	elif move in [FLIP, FLIP_GRAB, LINK] and not flipped:
		_miss("Flick sideways as you lift")
	elif move in [GRAB, FLIP_GRAB] and not grabbed:
		_miss("Flick again in the air")
	elif move in [SPIN, SWITCH_FLIP] and run.half_turns != 1:
		_miss("Release the turn sooner" if run.half_turns > 1 else "Hold the turn a little longer")
	elif move in [MANUAL, NOSE, PIVOT, LINK, SWITCH_FLIP]:
		follow_up = true
		_landed_x = x
		_balance_or_exit(sim, false)
	else:
		_pass()


func _balance_or_exit(sim: PlayerSim, landed: bool) -> void:
	var run := sim.tricks
	if move == SWITCH_FLIP:
		if landed:
			if run.landed in TrickRun.SWIPES:
				_pass()
			else:
				_miss("Flick after landing the 180°")
		elif x > 2380.0:
			_miss("Flip on the way out")
		return
	if move == LINK and landed:
		var carried := "Manual" in run.parts or "Nose Manual" in run.parts
		if run.landed in TrickRun.SWIPES and carried and run.award > 0:
			_pass()
		else:
			_miss("Flick out and land with both thumbs up")
		return
	if move == LINK and sim.state.is_airborne():
		return
	if run.stance != TrickRun.Stance.MANUAL:
		_miss("Hold again before you land")
	elif move == PIVOT and ("Pivot to Nose Manual" in run.parts or "Pivot to Manual" in run.parts):
		_pass()
	elif move in [MANUAL, NOSE] and run.nose_manual != (move == NOSE):
		_miss("Hold up through landing" if move == NOSE else "Hold still through landing")
	elif move in [MANUAL, NOSE] and x >= MANUAL_END and x - _landed_x >= 200.0:
		_pass()
	elif x >= 2310.0:
		_miss("Sweep a full half-circle" if move == PIVOT else "Flick out of the manual")


func _grind(sim: PlayerSim, landed: bool) -> void:
	var s := sim.state
	var run := sim.tricks
	if _last_grind >= 0 and sim.ollie_just_popped:
		_flick_exit = run.active in TrickRun.SWIPES
	if s.is_grinding():
		_grind_ticks += 1
		var kind := s.grind_kind
		if move == SLAPPY and _popped:
			_miss("Roll on without jumping")
		elif move == SLIDE and kind != SimState.Grind.BOARDSLIDE:
			_miss("Land sideways with a short turn")
		elif move == FIFTY and kind != SimState.Grind.FIFTY_FIFTY:
			_miss("Land straight with both trucks")
		elif move == CHANGE and _last_grind >= 0 and kind != _last_grind and kind != SimState.Grind.FIFTY_FIFTY:
			changed = true
		mounted = true
	elif not mounted and (landed or (x > target + 110.0 and s.is_grounded())):
		_miss("Jump later in the gold" if x < target else "Aim down the middle")
	elif mounted and landed:
		if _grind_ticks < 6:
			_miss("Ride the grind a little longer")
		elif move == CHANGE and not changed:
			_miss("Change trucks while grinding")
		elif move == EXIT and (not _flick_exit or run.landed not in TrickRun.SWIPES):
			_miss("Flick before the curb ends")
		elif move == CHAIN and not follow_up:
			if run.stance == TrickRun.Stance.MANUAL:
				follow_up = true
			else:
				_miss("Hold through the gap for a manual")
		elif move == CHAIN and not (run.award > 0 and SchoolMissions.rail_chain(run)):
			_miss("Jump to the second rail and roll off")
		else:
			_pass()
	elif move == CHAIN and follow_up and s.is_grounded() and x > second_window.y + 85.0:
		_miss("Jump from the second gold zone")


func _transition(sim: PlayerSim, landed: bool) -> void:
	var s := sim.state
	var run := sim.tricks
	if move == WALL:
		mounted = mounted or s.is_wallriding()
		if mounted and landed:
			_pass()
		elif not mounted and elapsed >= 210:
			_miss("Steer right as you reach the wall")
		return
	if move in [QUARTER, REVERT]:
		_on_lip = _on_lip or s.quarter_speed > 0.0
		if _on_lip and landed and sim.model.plaza.on_quarter(s.position):
			_drop = true
			if move == QUARTER:
				_pass()
			elif run.stance == TrickRun.Stance.RIDE:
				_miss("Keep holding as you come down")
		elif _drop and run.stance == TrickRun.Stance.MANUAL and "Revert" in run.parts:
			_pass()
		elif elapsed >= 245:
			_miss("Stay straight up the curved face")
		return
	_on_lip = _on_lip or s.is_hanging()
	turned = turned or s.has_maneuver()
	if move == FLY_OUT:
		_drop = _drop or (_on_lip and s.free_air_upright)
		if landed and _drop and sim.model.patches.has(s.surface_id) \
				and sim.model.patches[s.surface_id].kind == SimKinds.SurfaceKind.DECK:
			_pass()
	else:
		_cleared = _cleared or (turned and ("Spine" if move == SPINE else "Acid") in run.parts)
		if _cleared and s.is_grounded() and sim.model.pipes.has(s.surface_id):
			_pass()
	if result == Result.RIDING and (landed or elapsed >= 205):
		_miss("Lift at the edge and keep pushing" if move == ACID else "Keep holding forward over the lip")

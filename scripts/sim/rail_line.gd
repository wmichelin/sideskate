class_name RailLine
extends RefCounted
## Optional practice objective. PlayerSim observes it on fixed physics ticks.

enum Phase { APPROACH, POPPED, GRIND, RUNOUT, COMPLETE, MISSED }
## Keep the retired LOST_BALANCE value for existing recordings.
enum MissReason {
	NONE, LANDED_SHORT, GRIND_NOT_HELD, LOST_BALANCE, MISALIGNED, MISSED_RUNOUT, INTERRUPTED, NO_POP,
}
const ROLL_TICKS := 15

var rail: RailSurface
var lanes: Dictionary
var phase := Phase.APPROACH
var rolling_ticks := 0
var miss_reason: MissReason:
	get: return _reason if phase == Phase.MISSED else MissReason.NONE
# While airborne, retain the strongest observed miss evidence until the attempt ends.
var _reason := MissReason.NONE
# Solver signals arrive before fall recovery. Resolve them at the end of that same tick.
var _fall_reason_this_tick := MissReason.NONE
# Original recordings saw only the final pose, including an immediate recovery.
var replaying_legacy_recording := false


func _init(target: RailSurface, rails: Dictionary = {}) -> void:
	rail = target
	lanes = rails if not rails.is_empty() else {target.id: target}


func lane_distance(z: float) -> float:
	var nearest := INF
	for lane: RailSurface in lanes.values():
		nearest = minf(nearest, absf(z - lane.z))
	return nearest


## First lane farther from the camera, shared by the guide and floor paint.
static func depth_target(model: ParkModel) -> float:
	var target := INF
	for lane: RailSurface in model.rails.values():
		if lane.z > model.spawn_z:
			target = minf(target, lane.z)
	return target


static func takeoff_x(target: RailSurface, cell_width: float) -> float:
	return target.x_min - 3.6 * cell_width


func start_pop(x: float) -> void:
	if phase != Phase.COMPLETE and x < rail.x_max:
		phase = Phase.POPPED
		rolling_ticks = 0
		_reason = MissReason.NONE


func note_unheld_mount(candidate_id: String) -> void:
	if phase == Phase.POPPED and lanes.has(candidate_id):
		_reason = MissReason.GRIND_NOT_HELD


func note_rail_crash(rail_id: String) -> void:
	if phase == Phase.POPPED and lanes.has(rail_id) and _reason == MissReason.GRIND_NOT_HELD:
		_fall_reason_this_tick = MissReason.GRIND_NOT_HELD


func observe(state: SimState, safe_floor: bool) -> void:
	var solver_fall := _fall_reason_this_tick
	_fall_reason_this_tick = MissReason.NONE
	if phase == Phase.COMPLETE or phase == Phase.MISSED:
		return
	if solver_fall != MissReason.NONE and (state.falling or not replaying_legacy_recording):
		_miss(solver_fall)
		return
	if state.falling or not state.alive:
		if phase == Phase.POPPED and _reason == MissReason.GRIND_NOT_HELD and state.position.x > rail.x_max:
			_miss(_reason)
		else:
			_miss(MissReason.INTERRUPTED)
		return
	match phase:
		Phase.APPROACH:
			if not replaying_legacy_recording and state.is_grounded() \
					and state.position.x >= rail.x_min and state.tangent_velocity.x > 0.0:
				_miss(MissReason.NO_POP)
		Phase.POPPED:
			if state.is_grinding() and lanes.has(state.grind_rail_id) and state.grind_along > 0.0:
				phase = Phase.GRIND
				_reason = MissReason.NONE
			elif state.is_grounded():
				if _reason == MissReason.GRIND_NOT_HELD:
					_miss(_reason)
				elif state.position.x < rail.x_min:
					_miss(MissReason.LANDED_SHORT)
				elif _reason == MissReason.MISALIGNED:
					_miss(_reason)
				else:
					_miss(MissReason.INTERRUPTED)
			elif _reason == MissReason.NONE and state.is_airborne() and state.velocity.x > 0.0 \
					and rail.contains_x(state.position.x) \
					and absf(state.position.z - rail.top_height) <= SimTolerances.RAIL_SNAP_RADIUS \
					and lane_distance(state.position.y) > SimTolerances.RAIL_SNAP_RADIUS:
				_reason = MissReason.MISALIGNED
		Phase.GRIND:
			if not state.is_grinding():
				phase = Phase.RUNOUT
		Phase.RUNOUT:
			if state.is_grounded():
				if not safe_floor or state.position.x < rail.x_max or state.tangent_velocity.x <= 0.0:
					_miss(MissReason.MISSED_RUNOUT)
					return
				rolling_ticks += 1
				if rolling_ticks >= ROLL_TICKS:
					phase = Phase.COMPLETE
			else:
				rolling_ticks = 0


func _miss(reason: MissReason) -> void:
	phase = Phase.MISSED
	_reason = reason
	rolling_ticks = 0


func snapshot() -> Dictionary:
	return {"phase": int(phase), "rolling_ticks": rolling_ticks, "reason": int(_reason)}


## Original practice snapshots contain no evidence from which to infer a past miss.
static func upgrade_snapshot(data: Dictionary) -> Dictionary:
	if data.has("reason"):
		return data
	var upgraded := data.duplicate()
	upgraded["reason"] = int(MissReason.INTERRUPTED if data.get("phase") == Phase.MISSED else MissReason.NONE)
	return upgraded


func restore(data: Dictionary) -> bool:
	var saved := upgrade_snapshot(data)
	if not SimSnapshot.same_shape(saved, snapshot()):
		return false
	var stage: int = saved.phase
	var ticks: int = saved.rolling_ticks
	var reason: int = saved.reason
	if stage not in Phase.values() or ticks < 0 or ticks > ROLL_TICKS or reason not in MissReason.values():
		return false
	if ticks > 0 and stage not in [Phase.RUNOUT, Phase.COMPLETE]:
		return false
	if (ticks == ROLL_TICKS) != (stage == Phase.COMPLETE):
		return false
	if stage == Phase.MISSED and reason == MissReason.NONE:
		return false
	if stage == Phase.POPPED:
		if reason not in [MissReason.NONE, MissReason.GRIND_NOT_HELD, MissReason.MISALIGNED]:
			return false
	elif stage != Phase.MISSED and reason != MissReason.NONE:
		return false
	phase = stage as Phase
	rolling_ticks = ticks
	_reason = reason as MissReason
	_fall_reason_this_tick = MissReason.NONE
	return true

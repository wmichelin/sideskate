class_name RailLine
extends RefCounted
## Optional practice objective. PlayerSim observes it after each completed movement tick.

enum Phase { APPROACH, POPPED, GRIND, RUNOUT, COMPLETE, MISSED }
const ROLL_TICKS := 15

var rail: RailSurface
var phase := Phase.APPROACH
var rolling_ticks := 0


func _init(target: RailSurface) -> void:
	rail = target


static func takeoff_x(target: RailSurface, cell_width: float) -> float:
	return target.x_min - 3.6 * cell_width


func start_pop(x: float) -> void:
	if phase != Phase.COMPLETE and x < rail.x_max:
		phase = Phase.POPPED
		rolling_ticks = 0


func observe(state: SimState, safe_floor: bool) -> void:
	if phase == Phase.COMPLETE:
		return
	if state.falling or not state.alive:
		phase = Phase.MISSED
		rolling_ticks = 0
		return
	match phase:
		Phase.POPPED:
			if state.is_grinding() and state.grind_rail_id == rail.id and state.grind_along > 0.0:
				phase = Phase.GRIND
			elif state.is_grounded():
				phase = Phase.MISSED
		Phase.GRIND:
			if not state.is_grinding():
				phase = Phase.RUNOUT
		Phase.RUNOUT:
			if state.is_grounded():
				if not safe_floor or state.position.x < rail.x_max or state.tangent_velocity.x <= 0.0:
					phase = Phase.MISSED
					rolling_ticks = 0
					return
				rolling_ticks += 1
				if rolling_ticks >= ROLL_TICKS:
					phase = Phase.COMPLETE
			else:
				rolling_ticks = 0


func snapshot() -> Dictionary:
	return {"phase": int(phase), "rolling_ticks": rolling_ticks}


func restore(data: Dictionary) -> bool:
	var stage: int = data.phase
	var ticks: int = data.rolling_ticks
	if stage not in Phase.values() or ticks < 0 or ticks > ROLL_TICKS:
		return false
	if ticks > 0 and stage not in [Phase.RUNOUT, Phase.COMPLETE]:
		return false
	if (ticks == ROLL_TICKS) != (stage == Phase.COMPLETE):
		return false
	phase = stage as Phase
	rolling_ticks = ticks
	return true

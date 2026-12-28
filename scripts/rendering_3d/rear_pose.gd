class_name RearPose
extends RefCounted
## Rear skating uses a continuous rolling frame. A change in the sign of
## the park's X velocity is not a change of stance or a trick.

const BANK := deg_to_rad(9.0)
const MAX_PIVOT := deg_to_rad(735.0) # per second on a brake and reversal


static func apply(pose: LogicalPose, previous: LogicalPose, state: SimState, direction: Vector2,
		riding_switch: bool, pivot: float) -> void:
	pose.rear = true
	pose.board_yaw = (0.0 if riding_switch else PI) + state.spin_yaw + pivot
	var heading := direction.angle()
	if state.is_hanging():
		heading = _air_out(state, direction)
	if previous == null or not previous.rear:
		pose.depth_turn_yaw = heading
		return
	if state.falling:
		pose.depth_turn_yaw = previous.depth_turn_yaw
		return
	var step := SimTolerances.FIXED_DT
	var angle := angle_difference(previous.depth_turn_yaw, heading)
	# A manual spin on a pipe finishes around the takeoff axis. Change
	# reference together with the switch handoff, never halfway through.
	if (state.spin_settling or state.spin_pending_rebase) and absf(angle) > PI * 0.5:
		angle = angle_difference(previous.depth_turn_yaw, heading + PI)
	elif not pose.yaw_rebase:
		angle = clampf(angle, -MAX_PIVOT * step, MAX_PIVOT * step)
	pose.depth_turn_yaw = wrapf(previous.depth_turn_yaw + angle, -PI, PI)

	# Load the inside wheels in proportion to the turn rate. A steady
	# diagonal rolls flat, and a slow pivot at rest barely banks at all.
	var bank := 0.0
	if state.is_grounded() and not pose.yaw_rebase:
		var weight := smoothstep(0.0, 540.0, state.tangent_velocity.length())
		bank = clampf(angle / (CarveControl.TURN_RATE * step), -1.0, 1.0) * weight * BANK
	var response := 14.0 if state.is_grounded() else 25.0
	pose.depth_roll = lerpf(previous.depth_roll, bank, 1.0 - exp(-response * step))
	if absf(pose.depth_roll) < 0.0001:
		pose.depth_roll = 0.0


## Spread the visual half-turn over the low-speed part of the arc. Leave
## the actual facing, transfer gates and timing of player spins to PlayerSim.
static func _air_out(state: SimState, direction: Vector2) -> float:
	var out := direction.x if state.velocity.z >= 0.0 else -direction.x
	var start := 0.0 if out > 0.0 else PI
	if state.hang_apex_facing_done and is_zero_approx(state.hang_apex_to_yaw):
		return start
	var progress := 0.5 - 0.5 * state.velocity.z / maxf(absf(state.hang_launch_along), 1.0)
	return start + signf(out) * PI * smoothstep(0.28, 0.87, progress)

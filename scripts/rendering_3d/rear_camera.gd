class_name RearCamera
extends RefCounted
## Chase the travel line, never the board's trick rotation. The rider's
## interpolated pose supplies planar position, including wrap and respawn.

var _heading := 0.0
var _turn := 0.0
var _lift := 0.0
var _pace := 0.0
var _bank := 0.0
var _flank := 0.0
var _initialized := false
var sky_travel := 0.0


func follow(rig: Node3D, camera: Camera3D, focus: Vector3, motion: Vector3, direction: float,
		sim: PlayerSim, delta: float) -> void:
	var middle := WorldSpace.logic_to_meters(sim.model.depth) * 0.5
	var state := sim.state
	var steep := 1.0 if state.is_hanging() else 0.0
	if state.is_grounded() and sim.model.pipes.has(state.surface_id):
		steep = smoothstep(0.0, 0.85, state.u)
	# Stay above the coping until the trailing camera clears it on re-entry.
	var rate := 11.0 if steep > _bank else 2.6
	_bank = lerpf(_bank, steep, 1.0 - exp(-rate * delta))
	var pace := smoothstep(0.0, 7.0, absf(motion.x))
	var target := 0.0 if direction > 0.0 else PI
	# On an air-out, show the arc from beside the lip. Swing behind only
	# when the board clears the vertical face on the way back down.
	if state.is_hanging() and minf(state.position.x, sim.model.width - state.position.x) < 1.0:
		if _flank == 0.0:
			_flank = -1.0 if focus.z > middle else 1.0
	elif not state.is_grounded() or not sim.model.pipes.has(state.surface_id) or state.u < 0.5:
		_flank = 0.0
	if _flank != 0.0:
		target = atan2(_flank, -0.2 if state.position.x < sim.model.width * 0.5 else 0.2)
	if not _initialized:
		_heading = target
		_lift = focus.y
		_pace = pace
		_initialized = true
	# At a reversal, swing around the outside so the park stays in view.
	# Complete the same arc even if the rider crosses the center on the way.
	var arc := angle_difference(_heading, target)
	if absf(arc) > PI - 0.01:
		arc = PI * direction * (1.0 if focus.z > middle else -1.0)
	_heading += clampf(arc * (1.0 - exp(-10.0 * delta)), -6.3 * delta, 6.3 * delta)
	var steer := atan2(motion.z, maxf(absf(motion.x), 4.0)) * direction * (1.0 - _bank)
	_turn = lerpf(_turn, clampf(steer * 0.65, -0.21, 0.21), 1.0 - exp(-5.5 * delta))
	var yaw := _heading + _turn
	var forward := Vector3(-cos(yaw), 0.0, sin(yaw))
	# The panorama pans with turns and lane changes, never forward speed.
	sky_travel = -yaw * 23.0 - cos(yaw) * (focus.z - middle)
	_pace = lerpf(_pace, pace, 1.0 - exp(-4.0 * delta))
	# Let the rider rise in frame first. Bound the lag both ways so the
	# board and the landing remain visible on tall transitions.
	_lift = lerpf(_lift, focus.y, 1.0 - exp(-8.0 * delta))
	_lift = clampf(_lift, focus.y - 0.38, focus.y + 0.19)
	var foot := Vector3(focus.x, _lift, focus.z)
	var boom := 1.43 + 0.22 * _pace - 0.08 * _bank
	var height := 0.96 + 0.13 * _pace + 1.02 * _bank
	rig.global_position = foot - forward * boom + Vector3.UP * height
	camera.fov = 54.0 + 5.0 * _pace
	camera.look_at(foot + forward * (1.08 - 0.64 * _bank) + Vector3.UP * (0.23 - 0.20 * _bank))

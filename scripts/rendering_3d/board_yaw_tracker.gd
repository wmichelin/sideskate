class_name BoardYawTracker
extends RefCounted
## Presentation board yaw: snap on spawn/restore; co-rotate with hang apex facing_yaw.

var yaw: float = 0.0
var _prev_apex_yaw: float = 0.0
var _prev_spin_yaw: float = 0.0
var _inited: bool = false
# A new jump can start before the previous ground pivot finishes.
var _carry := 0.0
var _carry_time := 0.0
var pivot_offset := 0.0


func snap_to_facing(facing_h: float) -> void:
	yaw = PI if facing_h >= 0.0 else 0.0
	_carry = 0.0
	pivot_offset = 0.0
	_inited = true


func apex_handoff(apex_yaw: float) -> bool:
	return absf(absf(_prev_apex_yaw) - PI) < 0.01 and absf(apex_yaw) < 0.01


## The automatic apex turn and player spin can finish on different ticks.
## Ignore each reset independently so neither unwinds the other on landing.
func tick(
	facing_h: float, apex_yaw: float, force_snap: bool = false,
	spin_handoff: bool = false, spin_yaw: float = 0.0,
) -> float:
	if force_snap or not _inited:
		snap_to_facing(facing_h)
	else:
		if not apex_handoff(apex_yaw):
			yaw += angle_difference(_prev_apex_yaw, apex_yaw)
		if spin_handoff:
			# Rebase at the exact half-turn. Ease any unfinished angle out
			# on both meshes without crediting it toward the new jump.
			var residual := _prev_spin_yaw - roundf(_prev_spin_yaw / PI) * PI
			yaw += spin_yaw - residual
			_carry = pivot_offset + residual
			_carry_time = 0.0
		else:
			yaw += angle_difference(_prev_spin_yaw, spin_yaw)
		if not is_zero_approx(_carry):
			_carry_time += SimTolerances.FIXED_DT
			pivot_offset = _carry * (1.0 - smoothstep(0.0, 0.30, _carry_time))
			if is_zero_approx(pivot_offset):
				_carry = 0.0
				pivot_offset = 0.0
	_prev_apex_yaw = apex_yaw
	_prev_spin_yaw = spin_yaw
	return yaw

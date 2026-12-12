class_name BoardYawTracker
extends RefCounted
## Presentation board yaw: snap on spawn/restore; co-rotate with hang apex facing_yaw.

var yaw: float = 0.0
var _prev_apex_yaw: float = 0.0
var _prev_spin_yaw: float = 0.0
var _inited: bool = false


func snap_to_facing(facing_h: float) -> void:
	yaw = PI if facing_h >= 0.0 else 0.0
	_inited = true


## The automatic apex turn and player spin can finish on different ticks.
## Ignore each reset independently so neither unwinds the other on landing.
func tick(
	facing_h: float, apex_yaw: float, force_snap: bool = false,
	spin_handoff: bool = false, spin_yaw: float = 0.0,
) -> float:
	if force_snap or not _inited:
		snap_to_facing(facing_h)
	else:
		var apex_handoff := absf(absf(_prev_apex_yaw) - PI) < 0.01 and absf(apex_yaw) < 0.01
		if not apex_handoff:
			yaw += angle_difference(_prev_apex_yaw, apex_yaw)
		if not spin_handoff:
			yaw += angle_difference(_prev_spin_yaw, spin_yaw)
	_prev_apex_yaw = apex_yaw
	_prev_spin_yaw = spin_yaw
	return yaw

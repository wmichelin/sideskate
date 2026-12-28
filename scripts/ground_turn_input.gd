extends RefCounted
## Sampled once per physics tick alongside keyboard flips. The recorded input
## is one signed edge, so replay needs no device-specific gesture history.
const WINDOW := 24
const ARC := deg_to_rad(155.0)
var _last := Vector2.ZERO
var _age := 0
var _angle := 0.0
var _latched := false


func reset() -> void:
	_last = Vector2.ZERO
	_age = 0
	_angle = 0.0
	_latched = false


func sample(axis: Vector2, rear := false) -> int:
	var inner := 0.68 if rear else 0.45
	if axis.length_squared() < inner * inner:
		reset()
		return 0
	if _latched:
		return 0
	var step := _last.angle_to(axis) if _last != Vector2.ZERO else 0.0
	_last = axis
	_age += 1
	# In rear view, a quick left / up / right correction is steering.
	# A half-circle must include the intervening diagonals.
	var gap := deg_to_rad(62.0 if rear else 100.0)
	if _age > WINDOW or absf(step) > gap:
		_angle = 0.0
		_age = 0
		if absf(step) > gap:
			return 0
	if step * _angle < 0.0 and absf(step) > deg_to_rad(12.0):
		_angle = 0.0
		_age = 0
	if is_zero_approx(_angle):
		_age = 0
	_angle += step
	if absf(_angle) < ARC:
		return 0
	_latched = true
	return int(signf(_angle))


func consuming() -> bool:
	# The end of a sweep must not brake the rider or start a transfer.
	return _latched or absf(_angle) > PI * 0.55

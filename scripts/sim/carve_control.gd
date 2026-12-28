class_name CarveControl
extends RefCounted
## Rear skating uses one rolling velocity in surface coordinates. Its X
## component is signed along the park, including a climb up a vertical face.

const TURN_RATE := 3.20 # radians/s at full lock
const CRUISE_ACCEL := 0.56
const EDGE_MARGIN := 26.0
const EDGE_RADIUS := 160.0
const EDGE_EASE := 22.0


static func roll(velocity: Vector2, wish: Vector2, delta: float, max_speed: float,
		accel: float, brake: float, drag: float, ollie_accel: float) -> Vector2:
	var speed := velocity.length()
	if is_zero_approx(speed):
		if wish == Vector2.ZERO:
			return Vector2.ZERO
		velocity = wish
	var forward := velocity.normalized()
	var push := forward.dot(wish)
	if push < -0.15:
		return forward * move_toward(speed, 0.0, brake * delta)
	# Shallow carves keep full momentum. A sustained deep lean scrubs
	# just enough speed to turn around within a half court at full lock.
	var turn := clampf(forward.cross(wish), -1.0, 1.0)
	var limit := max_speed * (1.0 - 0.20 * smoothstep(0.69, 1.0, absf(turn)))
	forward = forward.rotated(turn * TURN_RATE * delta)
	var thrust := accel * lerpf(CRUISE_ACCEL, 1.0, clampf(push, 0.0, 1.0))
	# Pump along the new heading, including a manual. Never add braking
	# just because the rider crouched in an already tight turn.
	if speed < limit:
		thrust += maxf(0.0, ollie_accel)
	speed = move_toward(speed, limit, thrust * delta)
	return forward * move_toward(speed, 0.0, drag * delta)


## Blend into a tangent before the fence. A circular turn needs depth
## R * (1 - cos(a)). Adding a short runway * sin(a) lets the last few
## degrees ease out instead of snapping parallel in one tick.
static func along_fence(velocity: Vector2, z: float, depth: float, facing: String) -> Vector2:
	var remaining := depth - z if velocity.y > 0.0 else z
	var room := maxf(remaining - EDGE_MARGIN, 0.0)
	if room >= EDGE_RADIUS + EDGE_EASE or is_zero_approx(velocity.y):
		return velocity
	var speed := velocity.length()
	if EDGE_RADIUS * (speed - absf(velocity.x)) + EDGE_EASE * absf(velocity.y) <= room * speed:
		return velocity
	var arc := Vector2(EDGE_RADIUS, EDGE_EASE)
	var angle := maxf(0.0, acos((EDGE_RADIUS - room) / arc.length()) - arc.angle())
	var direction := signf(velocity.x)
	if direction == 0.0:
		direction = -1.0 if facing == "l" else 1.0
	return Vector2(direction * cos(angle), signf(velocity.y) * sin(angle)) * speed

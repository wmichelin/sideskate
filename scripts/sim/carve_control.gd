class_name CarveControl
extends RefCounted
## Rear skating uses one rolling velocity in surface coordinates. Its X
## component is signed along the park, including a climb up a vertical face.

const TURN_RATE := 4.3 # radians/s at full lock
const CRUISE_ACCEL := 0.56
const EDGE_MARGIN := 26.0
const EDGE_RADIUS := 132.0


static func roll(velocity: Vector2, wish: Vector2, delta: float, max_speed: float,
		accel: float, brake: float, drag: float, ollie: bool, facing: String) -> Vector2:
	var speed := velocity.length()
	if is_zero_approx(speed):
		if wish == Vector2.ZERO and not ollie:
			return Vector2.ZERO
		var start := Vector2.LEFT if facing == "l" else Vector2.RIGHT
		velocity = start if wish == Vector2.ZERO else wish.normalized()
	var forward := velocity.normalized()
	var push := forward.dot(wish)
	if push < -0.15:
		return forward * move_toward(speed, 0.0, brake * delta)
	# Turning rotates the rolling vector. A centered thumb keeps the line.
	# Forward plus steering makes a broad arc. Steering alone carves tightly.
	var turn := forward.cross(wish) * (1.0 - 0.68 * clampf(push, 0.0, 1.0))
	forward = forward.rotated(turn * TURN_RATE * delta)
	var thrust := accel * lerpf(CRUISE_ACCEL, 1.0, clampf(push, 0.0, 1.0))
	speed = move_toward(speed, max_speed, thrust * delta)
	return forward * move_toward(speed, 0.0, drag * delta)


## At the two long park boundaries, finish a shallow carve parallel to
## the fence. For a circular arc the depth needed is radius * (1 - cos).
## Do this on support before the sweep. Never move a contact or steer in air.
static func along_fence(velocity: Vector2, z: float, depth: float, facing: String) -> Vector2:
	var remaining := depth - z if velocity.y > 0.0 else z
	if remaining >= EDGE_RADIUS + EDGE_MARGIN or is_zero_approx(velocity.y):
		return velocity
	var speed := velocity.length()
	var cosine := 1.0 - clampf((remaining - EDGE_MARGIN) / EDGE_RADIUS, 0.0, 1.0)
	if absf(velocity.x) >= speed * cosine:
		return velocity
	var direction := signf(velocity.x)
	if direction == 0.0:
		direction = -1.0 if facing == "l" else 1.0
	return Vector2(direction * cosine, signf(velocity.y) * sqrt(1.0 - cosine * cosine)) * speed

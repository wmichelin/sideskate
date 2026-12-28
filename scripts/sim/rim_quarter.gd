extends RefCounted
## A radial cross section swept around the rim. In the rolling frame the
## outward component runs up the transition, the other follows the coping.
## Only this curved face uses that frame. Normal laps use PlazaBowl.guide.

const END_EASE := 0.19
const MIN_CLIMB := 85.0


## Aim through the turn at the actual intersection with the bank. Leave the
## ordinary perimeter guide in charge of shallow approaches and neutral laps.
static func approach(bowl: PlazaBowl, p: Vector3, roll: Vector2, wish: Vector2) -> bool:
	if bowl.rim_quarters.is_empty():
		return false
	var radial := Vector2(p.x, p.y) - bowl.center
	var room := bowl.radius - radial.length()
	if room > CarveControl.EDGE_MARGIN + PlazaBowl.RUNOUT + CarveControl.EDGE_EASE:
		return false
	var normal := radial.normalized()
	var out := roll.dot(normal)
	if out <= 0.0:
		return false
	if out < roll.length() * 0.48 and room >= CarveControl.EDGE_MARGIN - 1.0 and wish.dot(normal) < 0.14:
		return false
	var axis := roll.normalized()
	var along := axis.dot(radial)
	var run := sqrt(maxf(0.0, along * along + (bowl.radius * bowl.radius - radial.length_squared()))) - along
	var angle := (radial + axis * run).angle()
	var arc := bowl.quarter_at(angle)
	return arc != Vector2.ZERO and absf(angle_difference(arc.x, angle)) < arc.y - 0.012


## Bend travel toward the middle of the park before running out of face.
## The component taken out of the turn is returned on the descent.
static func _limit(arc: Vector2, radial: Vector2, along: float) -> float:
	var angle := angle_difference(arc.x, radial.angle())
	var room := maxf(0.0, arc.y - signf(along) * angle) * radial.length()
	return signf(along) * minf(absf(along), room / END_EASE)


static func _tangent(normal: Vector2) -> Vector2:
	return Vector2(-normal.y, normal.x)


## Take equal steps along the arc, not equal steps in its horizontal
## projection. A near-vertical finish must never multiply takeoff speed.
static func ride(bowl: PlazaBowl, state: SimState, delta: float, max_speed: float) -> bool:
	if bowl.rim_quarters.is_empty():
		return false
	var p := state.position
	var radial := Vector2(p.x, p.y) - bowl.center
	var r := radial.length()
	var roll := state.tangent_velocity
	if r < bowl.radius and (radial + roll * delta).length() < bowl.radius:
		return false
	var arc := bowl.quarter_at(radial.angle())
	if arc == Vector2.ZERO:
		return false
	var normal := radial / r
	var theta := bowl.quarter_angle(r)
	var across := roll.dot(normal)
	var along := _limit(arc, radial, normal.cross(roll))
	# Low approaches run back down. A fast pump carries through the lip.
	var drop := absf(SimTolerances.GRAVITY) * 0.34 * sin(theta) * delta
	if across < 0.0:
		across = -sqrt(maxf(0.0, roll.length_squared() - along * along))
	across -= drop
	var speed := Vector2(across, along).limit_length(max_speed)
	across = speed.x
	along = speed.y
	normal = normal.rotated(along * delta / r)
	var travel := (theta - PlazaBowl.TOE) * PlazaBowl.QUARTER_RADIUS + minf(0.0, r - bowl.radius) + across * delta
	theta = minf(PlazaBowl.LIP, PlazaBowl.TOE + travel / PlazaBowl.QUARTER_RADIUS)
	var point := bowl.quarter_point(theta)
	if travel < 0.0:
		point.x = bowl.radius + travel
	var at := bowl.center + normal * point.x
	state.position = Vector3(at.x, at.y, point.y if travel >= 0.0 else bowl.height_at(at.x, at.y))
	state.tangent_velocity = normal * across + _tangent(normal) * along
	if theta >= PlazaBowl.LIP and across > 0.0:
		launch(bowl, state, maxf(300.0, across * 1.08 + 65.0))
	return true


## A slightly early flick while aiming up the face still belongs to
## the quarter. Jumping parallel to it must keep the ordinary rim line.
static func can_pop(bowl: PlazaBowl, state: SimState) -> bool:
	if not bowl.on_quarter(state.position, PlazaBowl.POP_BAND):
		return false
	var radial := Vector2(state.position.x, state.position.y) - bowl.center
	return radial.length() >= bowl.radius or state.tangent_velocity.normalized().dot(radial.normalized()) >= 0.25


## A natural crest or a charged pop anywhere on the transition. Keep the
## rolling speed separate from the extra height earned by a well-timed pop.
static func launch(bowl: PlazaBowl, state: SimState, impulse: float) -> void:
	var normal := (Vector2(state.position.x, state.position.y) - bowl.center).normalized()
	var roll := state.tangent_velocity
	var around := _tangent(normal) * normal.cross(roll)
	state.quarter_speed = maxf(MIN_CLIMB, absf(normal.dot(roll)))
	state.air_launch_surface_id = state.surface_id
	state.surface_id = ""
	state.mode = SimState.Mode.AIRBORNE
	state.velocity = Vector3(around.x, around.y, impulse)
	state.tangent_velocity = Vector2.ZERO
	state.air_peak_height = state.position.z
	state.reset_air_spin()
	state.free_air_upright = true


## Continue the angled line around the coping while vertical motion is
## ballistic. The landing keeps all rolling speed and directs it downhill.
static func step_air(bowl: PlazaBowl, state: SimState, delta: float) -> void:
	var p := state.position
	var radial := Vector2(p.x, p.y) - bowl.center
	var r := radial.length()
	var arc := bowl.quarter_at(radial.angle())
	var roll := Vector2(state.velocity.x, state.velocity.y)
	var along := _limit(arc, radial, radial.normalized().cross(roll))
	var normal := (radial / r).rotated(along * delta / r)
	var at := bowl.center + normal * r
	var around := _tangent(normal) * along
	state.quarter_speed = sqrt(maxf(0.0, state.quarter_speed ** 2 + roll.length_squared() - along * along))
	state.velocity = Vector3(around.x, around.y, state.velocity.z + SimTolerances.GRAVITY * delta)
	state.position = Vector3(at.x, at.y, state.position.z + state.velocity.z * delta)
	state.note_air_height(state.position.z)
	var contact := bowl.height_at(at.x, at.y)
	if state.velocity.z >= 0.0 or state.position.z > contact:
		return
	state.position.z = contact
	state.tangent_velocity = around - normal * state.quarter_speed
	state.velocity = Vector3.ZERO
	state.mode = SimState.Mode.GROUNDED
	state.surface_id = bowl.surface_id
	state.clear_air_peak()

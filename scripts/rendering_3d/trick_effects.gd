extends Node2D
## Trace flips, reverts, manuals and grind sparks. Reproject past samples
## through the current camera so zoom and follow never smear the deck.

const DISPLAY := preload("res://assets/street/Anton-Regular.ttf")
const TRAIL_TIME := 0.095
const IMPACT_TIME := 0.22
const SPARK_GRAVITY := 14.0

class Spark:
	var origin: Vector3
	var velocity: Vector3
	var travel: Vector3
	var life: float
	var age: float
	var size: float


var _sparks: Array[Spark] = []
var _spark_rng := RandomNumberGenerator.new()
var _last_grind := -1
var _last_state: SimState
var _last_tick := -1
var _moving := false
var _manual := ""

@onready var player: Node = $"../Player"
@onready var rider: LogicalPosePresenter3D = $"../World3D/PlayerVisual"
@onready var board: Node3D = rider.get_node("Board")

var _poses: Array[Transform3D] = []
var _ages: Array[float] = []
var _wheel_trail := false
var _impact := Vector3.ZERO
var _remaining := 0.0
var _grind_time := 0.0
var _speed_direction := 0.0
var _speed_time := 0.0


func _ready() -> void:
	_spark_rng.seed = 3817
	process_priority = 20
	process_physics_priority = 12


func _physics_process(delta: float) -> void:
	var sim: PlayerSim = player.get_sim()
	if sim == null:
		return
	# A finished run holds its final pose. Age the effects without replaying a landing.
	if sim.state != _last_state:
		_last_state = sim.state
		_last_tick = -1
		_remaining = 0.0
		_sparks.clear()
		_ages.clear()
		_poses.clear()
		queue_redraw()
	_moving = _last_tick != sim.state.tick
	_last_tick = sim.state.tick
	# The pre-landing lift, a charging hold and a past combo entry are
	# not wheel contact. Clear the marker on the exact tick of the exit.
	var balancing := sim.tricks.stance == TrickRun.Stance.MANUAL and sim.state.is_grounded() \
			and sim.state.alive and not sim.state.falling
	var label := sim.tricks.manual_name() if balancing else ""
	if _manual != label:
		_manual = label
		queue_redraw()
	var direction := _top_speed_direction(sim) if _moving and not balancing else 0.0
	if direction != _speed_direction:
		_speed_direction = direction
		_speed_time = 0.0
		queue_redraw()
	if direction != 0.0:
		_speed_time += delta
	if _moving and sim.wrap_shift_x != 0.0:
		var shift := Vector3.LEFT * WorldSpace.logic_to_meters(sim.wrap_shift_x)
		_impact += shift
		for i in _poses.size():
			_poses[i].origin += shift
		for spark in _sparks:
			spark.origin += shift
	_tick_sparks(sim.state, delta, _moving)
	if _moving and sim.tricks.award > 0:
		var p := sim.state.position
		_impact = WorldSpace.logical_to_world(p.x, p.y, p.z)
		_remaining = IMPACT_TIME
	elif _remaining > 0.0:
		_remaining = maxf(0.0, _remaining - delta)
		queue_redraw()


func _process(delta: float) -> void:
	var sim: PlayerSim = player.get_sim()
	if sim == null:
		return
	var run := sim.tricks
	var flick := _moving and run.active not in [TrickRun.NONE, TrickRun.Kind.OLLIE] and run.progress < TrickRun.CATCH
	var revert := _moving and run.is_reverting()
	if _manual.is_empty() and not flick and not revert and _poses.is_empty() and _remaining <= 0.0 \
			and _sparks.is_empty() and _grind_time <= 0.0 and _speed_direction == 0.0:
		return
	for i in _ages.size():
		_ages[i] += delta
	while not _ages.is_empty() and _ages.front() >= TRAIL_TIME:
		_ages.pop_front()
		_poses.pop_front()
	if flick or revert:
		# Never connect a tip in the air to a wheel on the transition.
		if _wheel_trail != revert:
			_poses.clear()
			_ages.clear()
			_wheel_trail = revert
		_poses.append(board.global_transform)
		_ages.append(0.0)
	queue_redraw()


func _draw() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or not board.visible:
		return
	if not _manual.is_empty():
		_draw_manual(cam)
	elif _speed_direction != 0.0:
		if GameSession.rear_view:
			_draw_wheel_speed(cam, player.travel_direction)
		else:
			_draw_speed(cam)
	if not _sparks.is_empty():
		_draw_grind(cam)
	for side: float in [-1.0, 1.0]:
		var tint := UiChrome.highlight if side > 0.0 else UiChrome.accent
		var point := Vector3(0.49 * side, 0.68, 0.34)
		if _wheel_trail:
			point = Vector3(Skateboard.AXLE_OFFSET * side, -0.5, 0.36)
		point *= rider.board_size
		for i in range(1, _poses.size()):
			var a := cam.unproject_position(_poses[i - 1] * point)
			var b := cam.unproject_position(_poses[i] * point)
			var opacity := 1.0 - _ages[i] / TRAIL_TIME
			if _wheel_trail:
				draw_line(a, b, Color(Skateboard.CREAM, 0.40 * opacity), 2.0 * opacity, true)
			else:
				draw_line(a, b, Color(tint, 0.85 * opacity), 3.5 * opacity, true)
		# Skip subpixel wedges at the end of the fade.
		if _remaining > IMPACT_TIME * 0.15:
			_draw_impact(cam.unproject_position(_impact), side, tint)


## Follow the lower axle through pivots and switch. Measure it in the
## rider's surface frame so a bank doesn't swap the supporting wheels.
func _draw_manual(cam: Camera3D) -> void:
	var nose: bool = player.get_sim().tricks.nose_manual
	var color := UiChrome.highlight if nose else UiChrome.accent
	var axle := -signf(board.basis.x.y) * Skateboard.AXLE_OFFSET
	var travel: Vector3 = player.motion_world(MotionVectors.Kind.MOMENTUM)
	var back := -travel.limit_length(7.0) * (0.072 if nose else 0.054)
	for side: float in [-1.0, 1.0]:
		var wheel := board.to_global(rider.board_size * Vector3(axle, -0.5, Skateboard.WHEEL_OFFSET * side))
		for i in 5:
			var a := cam.unproject_position(wheel + back * (i * 0.2))
			var b := cam.unproject_position(wheel + back * ((i + 1) * 0.2))
			var strength := 1.0 - i * 0.2
			# The front wheel tracks emerge from under the tail.
			if nose and i < 2:
				strength *= 0.30
			draw_line(a, b, Color(UiChrome.ink, 0.56 * strength), 7.0 * strength, true)
			draw_line(a, b, Color(color, strength), 5.5 * strength, true)
		draw_circle(cam.unproject_position(wheel), 3.2, color, true, -1, true)

	# A small deck icon identifies the loaded end even without color.
	var title := _manual.to_upper()
	var width := 60.0 + DISPLAY.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
	var safe := UiChrome.safe_area(get_viewport())
	var feet := cam.unproject_position(rider.global_position)
	var x := feet.x - 86.0 - width
	if x < safe.position.x + 10:
		x = feet.x + 86.0
	var at := Vector2(x, clampf(feet.y - 54, safe.position.y + 94, safe.end.y - 100)).round()
	var panel := PackedVector2Array([at + Vector2(6, -20), at + Vector2(width + 6, -20),
			at + Vector2(width, 20), at + Vector2(0, 20)])
	draw_colored_polygon(panel, UiChrome.ink)
	draw_line(panel[3], panel[2], color, 3.0, true)
	draw_string(DISPLAY, at + Vector2(48, 10), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, color)
	var center := at + Vector2(26, -3)
	var tilt := Vector2(14, 6 if nose else -6)
	draw_line(center - tilt, center + tilt, color, 3.5, true)
	for side: float in [-1.0, 1.0]:
		var wheel := center + tilt * side * 0.64 + Vector2.DOWN * 6.0
		var loaded := side * tilt.y > 0
		draw_circle(wheel, 3.6, color, loaded, -1.0 if loaded else 1.6, true)


static func _top_speed_direction(sim: PlayerSim) -> float:
	var st := sim.state
	if not st.alive or st.falling or sim.max_speed <= 0.0:
		return 0.0
	if sim.carving:
		# Across the park is just as fast as along it. Leave the air
		# clear for flips, and let sparks carry the motion on rails.
		return 1.0 if st.is_grounded() and st.tangent_velocity.length() >= sim.max_speed - 0.01 else 0.0
	var speed := st.velocity.x
	if st.is_grounded():
		speed = sim.ground.roll_momentum_x(st)
	elif st.is_grinding():
		speed = st.grind_along
	return signf(speed) if absf(speed) >= sim.max_speed else 0.0


## Project the two wheel paths on the local riding plane. A world-X
## streak points across the screen when the board turns down the park.
func _draw_wheel_speed(cam: Camera3D, direction: Vector2) -> void:
	var back := Vector3(direction.x, 0.0, -direction.y)
	var side := Vector3(direction.y, 0.0, direction.x)
	var time := _speed_time + Engine.get_physics_interpolation_fraction() * SimTolerances.FIXED_DT
	for i in 4:
		var t := fmod(time * 3.3 + i * 0.618, 1.0)
		var track := (0.074 + 0.028 * t) * (-1.0 if i % 2 else 1.0)
		var point := side * track + back * (0.17 + 0.30 * t) + Vector3.UP * 0.012
		var a := cam.unproject_position(rider.to_global(point))
		var b := cam.unproject_position(rider.to_global(point + back * 0.085))
		draw_line(a, b, Color(Skateboard.CREAM, 0.58 * sin(t * PI)), 2.0, true)


func _draw_speed(cam: Camera3D) -> void:
	# Follow the rider and the surface, even when the camera zooms or the board spins.
	var origin := cam.unproject_position(rider.global_position)
	var forward := cam.unproject_position(rider.to_global(Vector3.LEFT)) - origin
	var axis := forward.normalized() * _speed_direction
	var up := forward.normalized().orthogonal()
	var scale_px := forward.length()
	var time := _speed_time + Engine.get_physics_interpolation_fraction() * SimTolerances.FIXED_DT
	for i in 8:
		var t := fmod(time * (2.2 + 0.25 * (i % 4)) + i * 0.618, 1.0)
		var head := origin + scale_px * (up * (0.09 + 0.078 * i) - axis * (0.24 + t * 0.75))
		var tail := head - axis * scale_px * (0.12 + 0.08 * (i % 3))
		var tint := UiChrome.accent if i % 3 == 0 else Color.WHITE
		draw_line(head, tail, Color(tint, 0.82 * sin(t * PI)), 2.2, true)


## Birth positions stay on the rail. Changing trucks and popping off never
## drag the previous spray along with the deck.
func _tick_sparks(state: SimState, delta: float, moving := true) -> void:
	for i in range(_sparks.size() - 1, -1, -1):
		var spark := _sparks[i]
		spark.age += delta
		if spark.age >= spark.life:
			_sparks.remove_at(i)
			queue_redraw()
	if not moving or not state.is_grinding() or state.falling or is_zero_approx(state.grind_along):
		_grind_time = 0.0
		_last_grind = -1
		return
	_grind_time += delta
	var p := state.position
	var center := WorldSpace.logical_to_world(p.x, p.y, p.z)
	var travel: Vector3 = player.motion_world(MotionVectors.Kind.MOMENTUM)
	var axle := travel.normalized() * rider.board_size.x * Skateboard.AXLE_OFFSET
	var burst := state.grind_kind != _last_grind
	_last_grind = state.grind_kind
	var count := 3 if travel.length() > 4.0 else 2
	if state.grind_kind == SimState.Grind.FIFTY_FIFTY:
		_emit_sparks(center + axle, travel, 3 if burst else 1, 0.55)
		_emit_sparks(center - axle, travel, count + (6 if burst else 0), 1.0)
	else:
		_emit_sparks(center + axle * Skateboard.locked_truck(state.grind_kind),
				travel, count + (7 if burst else 0), 1.0)


func _emit_sparks(at: Vector3, travel: Vector3, count: int, strength: float) -> void:
	for i in count:
		var spark := Spark.new()
		spark.origin = at
		spark.travel = travel
		spark.size = strength * _spark_rng.randf_range(0.55, 1.15)
		# Most filings skim the rail. A few kick up or drop below the edge.
		var lift := _spark_rng.randf_range(-1.0, 1.0)
		spark.velocity = -travel * _spark_rng.randf_range(-0.55, 0.32) \
				+ Vector3.UP * (0.75 + lift * absf(lift) * 3.5) \
				+ Vector3.UP.cross(travel.normalized()) * _spark_rng.randf_range(-0.55, 0.55)
		spark.life = strength * _spark_rng.randf_range(0.06, 0.14)
		spark.age = -SimTolerances.FIXED_DT
		_sparks.append(spark)


func _draw_grind(cam: Camera3D) -> void:
	var elapsed := Engine.get_physics_interpolation_fraction() * SimTolerances.FIXED_DT
	if _grind_time > SimTolerances.FIXED_DT:
		var back: Vector3 = -player.motion_world(MotionVectors.Kind.MOMENTUM).normalized()
		var axle := back * rider.board_size.x * Skateboard.AXLE_OFFSET
		if _last_grind == SimState.Grind.FIFTY_FIFTY:
			_glint(cam, rider.global_position - axle, back, 0.55)
			_glint(cam, rider.global_position + axle, back, 1.0)
		else:
			_glint(cam, rider.global_position - axle * Skateboard.locked_truck(_last_grind), back, 1.0)
	for spark in _sparks:
		var t := spark.age + elapsed
		if t <= 0.0 or t >= spark.life:
			continue
		var heat := 1.0 - t / spark.life
		var tip := spark.origin + spark.velocity * t + Vector3.DOWN * (0.5 * SPARK_GRAVITY * t * t)
		var relative := spark.velocity - spark.travel + Vector3.DOWN * SPARK_GRAVITY * t
		var a := cam.unproject_position(tip)
		var b := cam.unproject_position(tip - relative * minf(t, 0.021 * spark.size * heat))
		var width := spark.size * (0.9 + heat * 1.6)
		var tint := Color("#ff7126").lerp(Color("#fff6ad"), heat)
		# A soft amber sheath around a hotter, shorter filament.
		draw_line(b, a, Color(1.0, 0.30, 0.02, 0.38 * heat), width * 2.6, true)
		draw_line(b.lerp(a, 0.18), a, Color(tint, smoothstep(0.0, 0.48, heat)), width, true)
		if heat > 0.55:
			draw_line(b.lerp(a, 0.6), a, Color(1.0, 1.0, 0.9, heat), width * 0.65, true)


func _glint(cam: Camera3D, point: Vector3, back: Vector3, strength: float) -> void:
	var a := cam.unproject_position(point)
	var length := strength * (0.067 + 0.017 * sin(113.0 * _grind_time))
	var b := cam.unproject_position(point + back * length)
	draw_line(a, b, Color(1.0, 0.27, 0.02, 0.45), 7.0 * strength, true)
	draw_line(a, b, Color(1.0, 0.84, 0.33), 4.0 * strength, true)
	draw_line(a, b.lerp(a, 0.35), Color.WHITE, 2.4 * strength, true)


func _draw_impact(origin: Vector2, side: float, tint: Color) -> void:
	var fade := _remaining / IMPACT_TIME
	for i in 3:
		var ray := Vector2(side, -0.34 * i).normalized()
		var tip := origin + ray * (95.0 - 50.0 * fade * fade - 8.0 * i)
		var base := tip - ray * (24.0 * fade)
		var edge := ray.orthogonal() * (3.0 * fade)
		# Reuse the trail's canvas pipeline. A polygon here compiled a
		# separate pipeline on the first scored landing.
		draw_primitive([base + edge, tip, base - edge], [Color(tint, fade)], [])

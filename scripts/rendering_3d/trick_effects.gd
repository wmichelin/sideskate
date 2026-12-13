extends Node2D
## Trace flips, reverts and grind sparks. Reproject past samples
## through the current camera so zoom and follow never smear the deck.

const TRAIL_TIME := 0.095
const IMPACT_TIME := 0.22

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
	process_priority = 20
	process_physics_priority = 12


func _physics_process(delta: float) -> void:
	var sim: PlayerSim = player.get_sim()
	if sim == null:
		return
	var direction := _top_speed_direction(sim)
	if direction != _speed_direction:
		_speed_direction = direction
		_speed_time = 0.0
		queue_redraw()
	if direction != 0.0:
		_speed_time += delta
	if sim.state.is_grinding() and not sim.state.falling and not is_zero_approx(sim.state.grind_along):
		_grind_time += delta
	elif _grind_time > 0.0:
		_grind_time = 0.0
		queue_redraw()
	if sim.tricks.award > 0:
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
	var flick := run.active not in [TrickRun.NONE, TrickRun.Kind.OLLIE] and run.progress < TrickRun.CATCH
	var revert := run.stance == TrickRun.Stance.REVERT
	if not flick and not revert and _poses.is_empty() and _remaining <= 0.0 \
			and _grind_time <= 0.0 and _speed_direction == 0.0:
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
	if _speed_direction != 0.0:
		_draw_speed(cam)
	# On the mount tick the interpolated board is still approaching the rail.
	if _grind_time > SimTolerances.FIXED_DT:
		_draw_grind(cam, player.get_sim().state)
	for side: float in [-1.0, 1.0]:
		var tint := UiChrome.GOLD if side > 0.0 else UiChrome.MINT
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


static func _top_speed_direction(sim: PlayerSim) -> float:
	var st := sim.state
	if not st.alive or st.falling or sim.max_speed <= 0.0:
		return 0.0
	var speed := st.velocity.x
	if st.is_grounded():
		speed = sim.ground.roll_momentum_x(st)
	elif st.is_grinding():
		speed = st.grind_along
	return signf(speed) if absf(speed) >= sim.max_speed else 0.0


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
		var tint := UiChrome.MINT if i % 3 == 0 else Color.WHITE
		draw_line(head, tail, Color(tint, 0.82 * sin(t * PI)), 2.2, true)
	# Double chevron stays readable against both sky and concrete.
	for i in 2:
		var tip := origin + scale_px * (up * 0.36 - axis * (0.29 + 0.065 * i))
		var base := tip - axis * scale_px * 0.043
		var edge := up * scale_px * 0.064
		var mark := PackedVector2Array([base + edge, tip, base - edge])
		draw_polyline(mark, UiChrome.INK, 8.0, true)
		draw_polyline(mark, UiChrome.GOLD if i == 0 else UiChrome.MINT, 4.0, true)


func _draw_grind(cam: Camera3D, state: SimState) -> void:
	var along := state.grind_along
	# The board follows the rail. Spray away from travel, strongest at the rear truck.
	var back := Vector3.RIGHT * signf(along)
	var speed := WorldSpace.logic_to_meters(absf(along))
	var time := _grind_time + Engine.get_physics_interpolation_fraction() * SimTolerances.FIXED_DT
	var contacts := [-1.0, 1.0] if state.grind_kind == SimState.Grind.FIFTY_FIFTY else [-Skateboard.locked_truck(state.grind_kind)]
	for side: float in contacts:
		var truck := rider.global_position + back * side * rider.board_size.x * Skateboard.AXLE_OFFSET
		var rear := side > 0.0 or contacts.size() == 1
		var origin := cam.unproject_position(truck)
		draw_circle(origin, 8.0 if rear else 5.0, Color(1.0, 0.25, 0.02, 0.65))
		draw_circle(origin, 4.0 if rear else 3.0, Color.WHITE)
		for i in (11 if rear else 4):
			# Stagger short arcs with different periods so they don't pulse together.
			var life := (0.075 + 0.009 * (i % 5)) * (1.0 if rear else 0.62)
			var age := fmod(time + i * 0.031, life)
			var fade := 1.0 - smoothstep(0.3 * life, life, age)
			var velocity := back * (1.2 + speed * (0.32 + 0.05 * (i % 4)))
			velocity.y = 0.7 + 3.0 * sin(i * 2.4)
			var tip := truck + velocity * age + Vector3.DOWN * 7.0 * age * age
			var tail := tip - (velocity + Vector3.DOWN * 14.0 * age) * minf(age, 0.022)
			var a := cam.unproject_position(tail)
			var b := cam.unproject_position(tip)
			draw_line(a, b, Color(1.0, 0.25, 0.02, fade), 4.5, true)
			draw_line(a, b, Color(Color.WHITE.lerp(UiChrome.GOLD, 1.0 - fade), fade), 2.0, true)
			draw_circle(b, 2.2, Color(Skateboard.CREAM, fade))


func _draw_impact(origin: Vector2, side: float, tint: Color) -> void:
	var fade := _remaining / IMPACT_TIME
	for i in 3:
		var ray := Vector2(side, -0.34 * i).normalized()
		var tip := origin + ray * (95.0 - 50.0 * fade * fade - 8.0 * i)
		var base := tip - ray * (24.0 * fade)
		var edge := ray.orthogonal() * (3.0 * fade)
		draw_colored_polygon([base + edge, tip, base - edge], Color(tint, fade))

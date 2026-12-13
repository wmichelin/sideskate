extends Node2D
## Trace the tips during flips and the wheels during reverts. Reproject past samples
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


func _ready() -> void:
	process_priority = 20
	process_physics_priority = 12


func _physics_process(delta: float) -> void:
	var sim: PlayerSim = player.get_sim()
	if sim == null:
		return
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
	if not flick and not revert and _poses.is_empty() and _remaining <= 0.0:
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


func _draw_impact(origin: Vector2, side: float, tint: Color) -> void:
	var fade := _remaining / IMPACT_TIME
	for i in 3:
		var ray := Vector2(side, -0.34 * i).normalized()
		var tip := origin + ray * (95.0 - 50.0 * fade * fade - 8.0 * i)
		var base := tip - ray * (24.0 * fade)
		var edge := ray.orthogonal() * (3.0 * fade)
		draw_colored_polygon([base + edge, tip, base - edge], Color(tint, fade))

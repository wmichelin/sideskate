class_name WallReturnLine
extends RefCounted
## Observes completed movement. The marked wall and its source pipe come from IDL.

enum Phase { FIND_BOWL, APPROACH, CLIMB, AIR_OUT, REMOUNT, COMPLETE, MISSED }

var phase := Phase.FIND_BOWL
var wall: WallSurface
var pipe: PipeSurface
var _model: ParkModel


func _init(model: ParkModel) -> void:
	_model = model
	wall = model.walls[model.wall_return_wall_id]
	pipe = model.pipes[wall.source_pipe_id]


func finish_x(z: float) -> float:
	return pipe.x_at_theta(z, 0.0) - pipe.outward_sign() * 2.0 * _model.cell_w


func observe(state: SimState, previous_surface: String, released_ollie: bool) -> void:
	if phase in [Phase.COMPLETE, Phase.MISSED]:
		return
	var z := state.position.y
	var in_span := wall.contains_z(z)
	var hanging_here := false
	if state.is_hanging():
		var edge: TopologyEdge = _model.edges.get(state.hang_edge_id)
		hanging_here = edge != null and edge.from_surface_id == wall.id and in_span
	if state.falling or not state.alive:
		phase = Phase.MISSED
		return
	match phase:
		Phase.FIND_BOWL, Phase.APPROACH, Phase.CLIMB:
			if hanging_here and previous_surface == wall.id and state.velocity.z > 0.0:
				phase = Phase.MISSED if released_ollie else Phase.AIR_OUT
			elif in_span and state.surface_id == wall.id and state.tangent_velocity.x > 0.0:
				phase = Phase.CLIMB
			elif in_span and absf(z - (wall.z_min + wall.z_max) * 0.5) <= _model.cell_h * 1.3:
				phase = Phase.APPROACH
			elif not in_span or phase == Phase.CLIMB:
				phase = Phase.FIND_BOWL
		Phase.AIR_OUT:
			if state.is_grounded():
				phase = Phase.REMOUNT if state.surface_id == wall.id and state.tangent_velocity.x < 0.0 else Phase.MISSED
			elif not hanging_here or state.has_maneuver() or absf(state.spin_yaw) > 0.001:
				phase = Phase.MISSED
		Phase.REMOUNT:
			if not in_span or not state.is_grounded():
				phase = Phase.MISSED
				return
			if state.surface_id in [wall.id, pipe.id] and state.tangent_velocity.x < 0.0:
				return
			var floor: SupportPatch = _model.patches.get(state.surface_id)
			var foot := pipe.x_at_theta(z, 0.0) - pipe.outward_sign()
			if floor == null or floor.kind != SimKinds.SurfaceKind.FLOOR or floor.lethal \
					or not is_equal_approx(floor.height, pipe.height_at_theta(z, 0.0)) \
					or not floor.contains_xz(foot, z) or state.tangent_velocity.x * pipe.outward_sign() >= 0.0:
				phase = Phase.MISSED
			elif (finish_x(z) - state.position.x) * pipe.outward_sign() >= 0.0:
				phase = Phase.COMPLETE

class_name ParkModel
extends RefCounted
## Immutable compiled park: patches, pipes, copings, edges, bounds.


var name: String = ""
var model_hash: String = ""
var cell_w: float = 47.0
var cell_h: float = 47.0
var grid_w: int = 0
var grid_h: int = 0
var width: float = 0.0
var wrap_x := 0.0 ## Period in logical units, zero for bounded parks.
var depth: float = 0.0
var spawn_x: float = 0.0
var spawn_z: float = 0.0
var spawn_height: float = 0.0
var spawn_facing: String = "r"
var compile_errors: PackedStringArray = PackedStringArray()

var plaza: PlazaBowl
var patches: Dictionary = {} ## id -> SupportPatch
var pipes: Dictionary = {} ## id -> PipeSurface
var ramps: Dictionary = {} ## id -> RampSurface
var walls: Dictionary = {} ## id -> WallSurface
var practice_rail_id: String = ""
var rails: Dictionary = {} ## id -> RailSurface
var copings: Dictionary = {} ## id -> CopingEdge
var edges: Dictionary = {} ## id -> TopologyEdge
var playable_mask: PackedByteArray = PackedByteArray()
## Cached sorted id lists — all_*_ids() used to re-sort every query call.
var _pipe_ids: Array = []
var _ramp_ids: Array = []
var _wall_ids: Array = []
var _rail_ids: Array = []
var _patch_ids: Array = []
var _coping_ids: Array = []
var _edge_ids: Array = []
var _ids_ready: bool = false


func is_valid() -> bool:
	return compile_errors.is_empty()


## Call once after compile (or after mutating dictionaries) before queries.
func rebuild_id_caches() -> void:
	_pipe_ids = pipes.keys()
	_pipe_ids.sort()
	_ramp_ids = ramps.keys()
	_ramp_ids.sort()
	_wall_ids = walls.keys()
	_wall_ids.sort()
	_rail_ids = rails.keys()
	_rail_ids.sort()
	_patch_ids = patches.keys()
	_patch_ids.sort()
	_coping_ids = copings.keys()
	_coping_ids.sort()
	_edge_ids = edges.keys()
	_edge_ids.sort()
	_ids_ready = true


func _ensure_id_caches() -> void:
	if not _ids_ready:
		rebuild_id_caches()


func get_patch(id: String) -> SupportPatch:
	return patches.get(id) as SupportPatch


func get_pipe(id: String) -> PipeSurface:
	return pipes.get(id) as PipeSurface


func get_ramp(id: String) -> RampSurface:
	return ramps.get(id) as RampSurface


func get_wall(id: String) -> WallSurface:
	return walls.get(id) as WallSurface


func get_rail(id: String) -> RailSurface:
	return rails.get(id) as RailSurface


func get_coping(id: String) -> CopingEdge:
	return copings.get(id) as CopingEdge


func all_patch_ids() -> Array:
	_ensure_id_caches()
	return _patch_ids


func all_pipe_ids() -> Array:
	_ensure_id_caches()
	return _pipe_ids


func all_ramp_ids() -> Array:
	_ensure_id_caches()
	return _ramp_ids


func all_wall_ids() -> Array:
	_ensure_id_caches()
	return _wall_ids


func all_rail_ids() -> Array:
	_ensure_id_caches()
	return _rail_ids


func all_coping_ids() -> Array:
	_ensure_id_caches()
	return _coping_ids


func all_edge_ids() -> Array:
	_ensure_id_caches()
	return _edge_ids


func is_playable_cell(col: int, row: int) -> bool:
	if grid_w <= 0 or grid_h <= 0 or playable_mask.is_empty():
		return false
	if col < 0 or row < 0 or col >= grid_w or row >= grid_h:
		return false
	return playable_mask[row * grid_w + col] != 0


## True when (x,z) is inside the world rectangle (not clamped cell query).
func in_world_xz(x: float, z: float) -> bool:
	return x >= 0.0 and x <= width and z >= 0.0 and z <= depth


## Traversable for feet: inside world and on a playable footprint cell.
func is_traversable_xz(x: float, z: float) -> bool:
	if not in_world_xz(x, z):
		return false
	var cell := cell_at(x, z)
	return is_playable_cell(cell.x, cell.y)


## Keep feet inside the park AABB. Z is inset so we stay inside floor polys
## whose outlines exclude the exact z=0 / z=depth edges.
func clamp_xz(x: float, z: float) -> Vector2:
	var z_eps := 0.05
	var z_hi := maxf(depth - z_eps, z_eps)
	return Vector2(clampf(x, 0.0, width), clampf(z, z_eps, z_hi))


func cell_at(x: float, z: float) -> Vector2i:
	if grid_w <= 0 or grid_h <= 0 or cell_w <= 0.0 or cell_h <= 0.0:
		return Vector2i.ZERO
	var col := clampi(int(floor(x / cell_w)), 0, grid_w - 1)
	var row := clampi(grid_h - 1 - int(floor(z / cell_h)), 0, grid_h - 1)
	return Vector2i(col, row)

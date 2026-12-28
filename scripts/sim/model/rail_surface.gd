class_name RailSurface
extends RefCounted
## Straight grind bar or ride-on curb. Progress is signed along its centerline.

const CURB_HEIGHT := 10.0
const CURB_HALF_WIDTH := 6.5
const CURB_CATCH := 14.0 # Include the width of the trucks.

var curb := false
var banked := false


var id: String = ""
var x_min: float = 0.0
var x_max: float = 0.0
## Start depth (logical Z). The axis points toward increasing X, or Z on a vertical.
var z: float = 0.0
var axis := Vector2.RIGHT
var depth_span := 0.0
## Top of the grindable surface.
var top_height: float = 0.0
var base_height: float = 0.0
var layer: int = 0


static func from_spec(row: Dictionary) -> RailSurface:
	var rail := RailSurface.new()
	rail.x_min = float(row.get("x_min", 0.0))
	rail.x_max = float(row.get("x_max", 0.0))
	rail.z = float(row.get("z", 0.0))
	rail.set_end_depth(row.get("end_z", rail.z))
	rail.base_height = float(row.get("base_height", 0.0))
	rail.curb = row.get("curb", false)
	rail.top_height = rail.base_height + (RailSurface.CURB_HEIGHT if rail.curb else SimTolerances.RAIL_OFFSET)
	rail.banked = row.get("banked", false)
	if rail.banked:
		rail.base_height = rail.top_height - CURB_HEIGHT
	rail.layer = int(row.get("layer", 0))
	return rail


func set_end_depth(end_z: float) -> void:
	depth_span = end_z - z
	axis = Vector2(x_max - x_min, depth_span).normalized()


## Both sit one curb height above the surface under the wheels.
func ride_on() -> bool:
	return curb or banked


func span() -> float:
	return x_max - x_min if depth_span == 0.0 else Vector2(x_max - x_min, depth_span).length()


func along(point: Vector3) -> float:
	return axis.dot(Vector2(point.x - x_min, point.y - z))


func offset(point: Vector3) -> float:
	return axis.cross(Vector2(point.x - x_min, point.y - z))


func at(distance: float) -> Vector3:
	return Vector3(x_min + axis.x * distance, z + axis.y * distance, top_height)


func closest(point: Vector3) -> Vector3:
	if depth_span == 0.0:
		return Vector3(clampf(point.x, x_min, x_max), z, top_height)
	return at(clampf(along(point), 0.0, span()))


func in_span(point: Vector3, eps := 0.0) -> bool:
	if depth_span == 0.0:
		return contains_x(point.x, eps)
	var s := along(point)
	return s >= -eps and s <= span() + eps


func contains_x(x: float, eps: float = 0.0) -> bool:
	return x >= x_min - eps and x <= x_max + eps


## Approximate distance from pose to rail top/centerline for snap / contact.
func distance_to_pose(pos: Vector3) -> float:
	return pos.distance_to(closest(pos))


func bottom_height(thickness: float = -1.0) -> float:
	if curb:
		return base_height
	var th := thickness if thickness > 0.0 else SimTolerances.RAIL_THICKNESS
	return top_height - th

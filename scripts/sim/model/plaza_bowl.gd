class_name PlazaBowl
extends RefCounted
## A single continuous floor inside a circular bank. Distances and slopes
## are evaluated in logical XZ, independent of ride direction or camera.

const BANK_CELLS := 9.0
const RIM_RISE := 0.34
const HIP_RISE := 0.245
const TABLE := 0.32
const RUNOUT := 236.0

var surface_id: String
var center: Vector2
var radius: float
var bank_width: float
var hips: Array[Vector3] # center X, center Z, radius


func _init(size: float, pitch: float, features: Array[Vector3]) -> void:
	radius = size * 0.5
	center = Vector2.ONE * radius
	bank_width = BANK_CELLS * pitch
	hips = features.duplicate()


func validate(spec: LevelSpec) -> String:
	if not _flat(Vector2(spec.spawn_x, spec.spawn_z), 0.0):
		return "place the spawn on the flat of the bowl"
	for i in hips.size():
		var hip := hips[i]
		var p := Vector2(hip.x, hip.y)
		if p.distance_to(center) + hip.z > radius - bank_width:
			return "a hip overlaps the outer bank"
		for j in i:
			var other := hips[j]
			if p.distance_to(Vector2(other.x, other.y)) < hip.z + other.z:
				return "overlapping hips"
	for row in spec.rails:
		var rail := RailSurface.from_spec(row)
		var a := Vector2(rail.x_min, rail.z)
		var b := a + rail.axis * rail.span()
		if not _flat(a, RailSurface.CURB_HALF_WIDTH) or not _flat(b, RailSurface.CURB_HALF_WIDTH):
			return "rail end off the flat"
		for hip in hips:
			var p := Vector2(hip.x, hip.y)
			if Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) < hip.z + RailSurface.CURB_HALF_WIDTH:
				return "rail crosses a hip"
	return ""


func _flat(p: Vector2, margin: float) -> bool:
	if p.distance_to(center) + margin > radius - bank_width:
		return false
	for hip in hips:
		if p.distance_to(Vector2(hip.x, hip.y)) < hip.z + margin:
			return false
	return true


## Sample the height and its two partial derivatives together. A hip's
## smooth shoulders meet both the table and the pavement with zero slope.
func sample(p: Vector2) -> Vector3:
	var radial := p - center
	var distance := radial.length()
	var u := (distance - (radius - bank_width)) / bank_width
	if u > 0.0:
		var slope := radial / distance * (2.0 * RIM_RISE * u)
		return Vector3(slope.x, slope.y, bank_width * RIM_RISE * u * u)
	for hip in hips:
		var offset := p - Vector2(hip.x, hip.y)
		if offset.length_squared() >= hip.z * hip.z:
			continue
		var t := clampf((hip.z - offset.length()) / (hip.z * (1.0 - TABLE)), 0.0, 1.0)
		var slope := -offset.normalized() * (6.0 * HIP_RISE * t * (1.0 - t) / (1.0 - TABLE))
		return Vector3(slope.x, slope.y, hip.z * HIP_RISE * t * t * (3.0 - 2.0 * t))
	return Vector3.ZERO


func height_at(x: float, z: float) -> float:
	return sample(Vector2(x, z)).z


## A path tangent to the lip can keep its speed all the way around the
## circle. Limit only outward headings, allowing an immediate carve back in.
func guide(point: Vector3, velocity: Vector2, delta: float) -> Vector2:
	var radial := Vector2(point.x, point.y) - center
	var r := radial.length()
	var room := radius - CarveControl.EDGE_MARGIN - r
	if room > RUNOUT + CarveControl.EDGE_EASE or is_zero_approx(r):
		return velocity
	var speed := velocity.length()
	if speed < 0.001:
		return velocity
	var outward := radial / r
	var tangent := Vector2(-outward.y, outward.x)
	var across := velocity.dot(tangent)
	var arc := Vector2(RUNOUT, CarveControl.EDGE_EASE)
	var angle := acos(clampf((RUNOUT - maxf(0.0, room)) / arc.length(), -1.0, 1.0)) - arc.angle()
	# The chord between successive points on the rim faces slightly inward.
	angle = maxf(0.0, angle) - asin(minf(1.0, speed * delta / (2.0 * r)))
	if velocity.dot(outward) <= speed * sin(angle):
		return velocity
	var direction := -1.0 if across < -0.01 else 1.0
	return (tangent * (direction * cos(angle)) + outward * sin(angle)) * speed


## Intersect the swept board with the curved floor in relative height.
## A short ollie uphill can meet a rising bank before its world apex.
func crossing(from: Vector3, to: Vector3) -> float:
	var a := from.z - height_at(from.x, from.y)
	var b := to.z - height_at(to.x, to.y)
	if b > 0.0 or b >= a:
		return -1.0
	var lo := 0.0
	var hi := 1.0
	for i in 12:
		var mid := (lo + hi) * 0.5
		var p := from.lerp(to, mid)
		if p.z > height_at(p.x, p.y):
			lo = mid
		else:
			hi = mid
	return hi

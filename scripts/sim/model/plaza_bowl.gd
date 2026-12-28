class_name PlazaBowl
extends RefCounted
## A single continuous floor inside a circular bank. Distances and slopes
## are evaluated in logical XZ, independent of ride direction or camera.

const BANK_CELLS := 9.0
const RIM_RISE := 0.34
const HIP_RISE := 0.245
const TABLE := 0.32
const BOX_CELLS := 2.8
const BOX_TOP := 0.25
const RUNOUT := 236.0
const WALL_HEIGHT := 182.0
# Start tangent to the bank. Stop just shy of vertical to keep the height
# derivative finite at the lip while the wheels turn up through the face.
const QUARTER_RADIUS := 220.0
const POP_BAND := 100.0
const TOE := atan(2.0 * RIM_RISE)
const LIP := deg_to_rad(86.0)

var surface_id: String
var center: Vector2
var radius: float
var bank_width: float
var box_width: float
var boxes: Array[RailSurface] = []
var rim_walls: Array[Vector2] = []
var rim_quarters: Array[Vector2] = []
var hips: Array[Vector3] # center X, center Z, radius


func _init(size: float, pitch: float, features: Array[Vector3]) -> void:
	radius = size * 0.5
	center = Vector2.ONE * radius
	bank_width = BANK_CELLS * pitch
	box_width = BOX_CELLS * pitch
	hips = features.duplicate()


static func from_spec(spec: LevelSpec) -> PlazaBowl:
	var bowl := PlazaBowl.new(spec.width, spec.cell_w, spec.hips)
	bowl.rim_walls = spec.rim_walls.duplicate()
	bowl.rim_quarters = spec.rim_quarters.duplicate()
	return bowl


func validate(spec: LevelSpec) -> String:
	var arcs := rim_walls + rim_quarters
	for i in arcs.size():
		var arc := arcs[i]
		for j in i:
			var other := arcs[j]
			if absf(angle_difference(arc.x, other.x)) < arc.y + other.y:
				return "overlapping rim arcs"
	# The outside of a curved quarter must fit inside the square map.
	for arc in rim_quarters:
		var axis := snappedf(arc.x, PI * 0.5)
		var angle := maxf(0.0, absf(axis - arc.x) - arc.y)
		if quarter_point(LIP).x * cos(angle) > radius - CarveControl.EDGE_MARGIN:
			return "rim quarter extends outside the park"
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
	var spans: Array[RailSurface] = []
	for row in spec.rails:
		var rail := RailSurface.from_spec(row)
		var a := Vector2(rail.x_min, rail.z)
		var b := a + rail.axis * rail.span()
		var width := RailSurface.CURB_HALF_WIDTH if rail.curb else box_width
		if not _flat(a, width) or not _flat(b, width):
			return "rail end off the flat"
		var spawn := Vector2(spec.spawn_x, spec.spawn_z)
		if Geometry2D.get_closest_point_to_segment(spawn, a, b).distance_to(spawn) < width:
			return "spawn on a rail"
		for hip in hips:
			var p := Vector2(hip.x, hip.y)
			if Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) < hip.z + width:
				return "rail crosses a hip"
		for other in spans:
			var start := Vector2(other.x_min, other.z)
			var closest := Geometry2D.get_closest_points_between_segments(a, b, start, start + other.axis * other.span())
			var clearance := RailSurface.CURB_HALF_WIDTH if other.curb else box_width
			if closest[0].distance_to(closest[1]) < width + clearance:
				return "overlapping rails or banks"
		spans.append(rail)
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
	if distance > radius and not rim_quarters.is_empty() and quarter_at(radial.angle()) != Vector2.ZERO:
		var theta := quarter_angle(distance)
		var slope := radial / distance * tan(theta)
		return Vector3(slope.x, slope.y, quarter_point(theta).y)
	var u := (distance - (radius - bank_width)) / bank_width
	if u > 0.0:
		var slope := radial / distance * (2.0 * RIM_RISE * u)
		return Vector3(slope.x, slope.y, bank_width * RIM_RISE * u * u)
	for hip in hips:
		var offset := p - Vector2(hip.x, hip.y)
		if offset.length_squared() >= hip.z * hip.z:
			continue
		return _shoulder(offset, hip.z, TABLE, hip.z * HIP_RISE)
	# A narrow funbox carries each bar. Carving across it rides the
	# shoulders, and following its length puts the trucks on the cap.
	for rail in boxes:
		var a := Vector2(rail.x_min, rail.z)
		var d := clampf((p - a).dot(rail.axis), 0.0, rail.span())
		var offset := p - (a + rail.axis * d)
		if offset.length_squared() < box_width * box_width:
			return _shoulder(offset, box_width, BOX_TOP, rail.base_height)
	return Vector3.ZERO


static func _shoulder(offset: Vector2, width: float, top: float, lift: float) -> Vector3:
	var run := width * (1.0 - top)
	var t := clampf((width - offset.length()) / run, 0.0, 1.0)
	var slope := -offset.normalized() * (6.0 * lift * t * (1.0 - t) / run)
	return Vector3(slope.x, slope.y, lift * t * t * (3.0 - 2.0 * t))


func height_at(x: float, z: float) -> float:
	return sample(Vector2(x, z)).z


## Polar cross section, (distance from the center, height).
func quarter_point(theta: float) -> Vector2:
	return Vector2(radius + QUARTER_RADIUS * (sin(theta) - sin(TOE)),
			bank_width * RIM_RISE + QUARTER_RADIUS * (cos(TOE) - cos(theta)))


func quarter_angle(distance: float) -> float:
	return asin(clampf(sin(TOE) + (distance - radius) / QUARTER_RADIUS, sin(TOE), sin(LIP)))


func quarter_at(angle: float) -> Vector2:
	for arc in rim_quarters:
		if absf(angle_difference(arc.x, angle)) <= arc.y + 0.000001:
			return arc
	return Vector2.ZERO


func on_quarter(p: Vector3, lead := 0.0) -> bool:
	var radial := Vector2(p.x, p.y) - center
	return radial.length() >= radius - lead - 0.001 and quarter_at(radial.angle()) != Vector2.ZERO


func contains(p: Vector2) -> bool:
	var radial := p - center
	var r := radial.length()
	return r <= radius or (not rim_quarters.is_empty() and r <= quarter_point(LIP).x + 0.01 \
			and quarter_at(radial.angle()) != Vector2.ZERO)


## The guide already leaves a wheel track just inside the rim. Put the
## wall outside that track so turning into it never teleports the rider.
func wall_radius() -> float:
	return radius - CarveControl.EDGE_MARGIN + WallrideSolver.CLEARANCE


func wall_base() -> float:
	var u := 1.0 - CarveControl.EDGE_MARGIN / bank_width
	return bank_width * RIM_RISE * u * u


## Signed angular distance past the closest end, negative on the face.
func wall_gap(angle: float) -> float:
	var gap := PI
	for arc in rim_walls:
		gap = minf(gap, absf(angle_difference(arc.x, angle)) - arc.y)
	return gap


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

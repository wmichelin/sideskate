class_name TrickMatch
extends RefCounted
## Physics-owned challenge stream. Each "+" group needs one landing.
## "→" joins distinct actions before the same clean rollout.

const DURATION := 60 * 60
const LINK := " → "
const TOGETHER := " + "
const ANY_GRAB := "Any grab"
const OPENING_COUNT := 2
const FIELDS := ["run_seed", "ticks_left", "cleared", "pending", "step", "seen_parts", "air_out"]
var run_seed: int
var ticks_left := DURATION
var cleared := 0
var pending := 0
var step := 0
var seen_parts := 0
var air_out := false

var singles := ["Manual", "Nose Manual", "180°", "360°"]
var _openers := ["Ollie"]
var obstacles := []
var pairs := ["Kickflip + Indy", "Heelflip + 180°", "Method + 180°",
	"Pop shuv-it → Manual", "Manual → Kickflip", "360 flip + Nosegrab"]
var lines := ["Kickflip → Manual → Heelflip", "Hardflip → Nose Manual → Laser flip",
	"360 flip + Any grab + 180°", "Ollie → Manual → Kickflip + Indy"]
var _sequence := []


func _init(model: ParkModel, initial_seed: int) -> void:
	run_seed = initial_seed
	for kind in TrickRun.TOUCH_FLIPS:
		_openers.append(TrickRun.NAMES[kind])
	for kind in TrickRun.AIR_GRABS:
		_openers.append(TrickRun.GRAB_NAMES[kind])
	singles.append_array(_openers)
	_seed_opening()
	if not model.rails.is_empty():
		obstacles.append_array(["Grind", "50-50", "Nosegrind", "5-0", "Smith", "Feeble",
				"Crook", "Overcrook", "Boardslide"])
		pairs.append_array(["Kickflip → 50-50", "Crook → Heelflip", "50-50 → Nosegrind",
				"Boardslide → Kickflip + 180°"])
		lines.append_array(["Kickflip → Nosegrind → 360 flip",
				"Kickflip → 50-50 → Nosegrind → Heelflip + Indy"])
		for rail: RailSurface in model.rails.values():
			if rail.curb and "Slappy" not in obstacles:
				obstacles.append("Slappy")
			if not rail.curb and "Rail grind" not in obstacles:
				obstacles.append("Rail grind")
		if model.rails.size() >= 2:
			lines.append("Grind → Manual → Grind → Kickflip + 180°")
	for deck: SupportPatch in model.patches.values():
		if deck.kind == SimKinds.SurfaceKind.DECK and deck.height - deck.base_height >= 60.0 \
				and deck.x_max - deck.x_min >= 36.0 and (deck.z_min > 0 or deck.z_max < model.depth):
			obstacles.append("Wallride")
			pairs.append("Wallride → Kickflip")
			lines.append("Wallride → Manual → 360 flip")
			break
	for edge: CopingEdge in model.copings.values():
		if not edge.allows_hang:
			continue
		for span: CopingSpan in edge.spans:
			if span.is_open_corridor and "Air-out" not in obstacles:
				obstacles.append("Air-out")
				pairs.append("Air-out + Indy")
			if span.coping_class == SimKinds.CopingClass.SHARED_SPINE and "Spine" not in obstacles:
				obstacles.append("Spine")
				pairs.append("Spine + Indy")


## Draw without replacement from tricks that work in a single jump at spawn.
## Recreate the same draw when restoring a partially completed match.
func _seed_opening() -> void:
	var pool := _openers.duplicate()
	var rng := RandomNumberGenerator.new()
	rng.seed = run_seed
	_sequence.clear()
	for i in OPENING_COUNT:
		_sequence.append(pool.pop_at(rng.randi_range(0, pool.size() - 1)))


## Rebuildable from the level, seed and index alone. Previewing or losing a
## provisional line cannot reroll the queue. Keep easy trick slots throughout.
func prompt(ahead := 0) -> String:
	var index := cleared + pending + ahead
	while _sequence.size() <= index:
		var i := _sequence.size()
		var pool := singles
		match (i - OPENING_COUNT) % 6:
			0, 4:
				if not obstacles.is_empty():
					pool = obstacles
			1, 3:
				pool = pairs
			5:
				pool = lines
		var rng := RandomNumberGenerator.new()
		rng.seed = run_seed + i
		var choice := rng.randi_range(0, pool.size() - 1)
		if pool[choice] == _sequence.back():
			choice = (choice + 1) % pool.size()
		_sequence.append(pool[choice])
	return _sequence[index]


func target() -> String:
	return prompt().split(LINK)[step]


static func matches_move(required: String, actions: Array) -> bool:
	if required == ANY_GRAB:
		return actions.any(func(action): return action in TrickRun.GRAB_NAMES)
	return required in actions


func _accept(actions: Array) -> void:
	var steps := prompt().split(LINK)
	for required in steps[step].split(TOGETHER):
		if not matches_move(required, actions):
			return
	step += 1
	if step == steps.size():
		pending += 1
		step = 0


func cancel_line() -> void:
	pending = 0
	step = 0
	seen_parts = 0
	air_out = false


func observe(model: ParkModel, state: SimState, run: TrickRun, previous_grind: int) -> void:
	if ticks_left == 0:
		return
	ticks_left -= 1
	if state.falling or not state.alive or state.surface_id == "__void_floor__":
		cancel_line()
		return
	if state.is_hanging():
		air_out = true
	if not state.has_support():
		if ticks_left == 0:
			cancel_line()
		return
	# Only newly landed elements qualify. Truck changes overwrite the score
	# label, so observe those transitions directly without duplicating points.
	var landing := []
	var support := []
	for i in range(seen_parts, run.parts.size()):
		var action: String = run.parts[i]
		if action in ["Manual", "Nose Manual", "Wallride"]:
			support.append(action)
		elif action.begins_with("Pivot to "):
			support.append(action.trim_prefix("Pivot to "))
		elif action not in TrickRun.GRIND_NAMES and action != "Slappy":
			landing.append(action)
	seen_parts = run.parts.size()
	if air_out:
		landing.append("Air-out")
		air_out = false
	if not landing.is_empty():
		_accept(landing)
	if not support.is_empty():
		_accept(support)
	if state.is_grinding() and previous_grind != state.grind_kind:
		var rail: RailSurface = model.rails[state.grind_rail_id]
		var pose: String = "50-50" if state.grind_kind == SimState.Grind.FIFTY_FIFTY else TrickRun.GRIND_NAMES[state.grind_kind]
		var grinds := [pose]
		if previous_grind < 0:
			grinds.append("Grind")
			grinds.append("Slappy" if rail.curb else "Rail grind")
		_accept(grinds)
	if state.is_grounded() and run.stance == TrickRun.Stance.RIDE:
		cleared += pending
		cancel_line()
	elif ticks_left == 0:
		cancel_line()


func restore(data: Dictionary, parts: int) -> bool:
	if not SimSnapshot.same_shape(data, SimSnapshot.fields(self, FIELDS)) \
			or data.ticks_left < 0 or data.ticks_left > DURATION \
			or data.cleared < 0 or data.pending < 0 or data.cleared > DURATION * 2 or data.pending > DURATION * 2 \
			or data.seen_parts < 0 or data.seen_parts > parts or data.step < 0:
		return false
	SimSnapshot.restore_fields(self, data, FIELDS)
	_seed_opening()
	return step < prompt().split(LINK).size()

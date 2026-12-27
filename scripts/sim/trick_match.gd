class_name TrickMatch
extends RefCounted
## Three playable calls. Each "+" group needs one landing.
## "→" joins distinct actions before the same clean rollout.

const DURATION := 60 * 60
const LINK := " → "
const TOGETHER := " + "
const ANY_GRAB := "Any grab"
const SLOTS := 3
const FIELDS := ["run_seed", "ticks_left", "cleared", "pending", "step", "step_slot",
	"seen_parts", "air_out", "contact_slot", "calls", "saved_calls"]
var run_seed: int
var ticks_left := DURATION
var cleared := 0
var pending := 0
var step := 0
var step_slot := 0
var seen_parts := 0
var air_out := false
var contact_slot := -1
var calls := []
var saved_calls := []

var singles := ["Manual", "Nose Manual", "180°", "360°"]
var _simple := ["Ollie"]
var obstacles := []
var pairs := ["Kickflip + Indy", "Heelflip + 180°", "Method + 180°",
	"Pop shuv-it → Manual", "Manual → Kickflip", "360 flip + Nosegrab"]
var lines := ["Kickflip → Manual → Heelflip", "Hardflip → Nose Manual → Laser flip",
	"360 flip + Any grab + 180°", "Ollie → Manual → Kickflip + Indy"]


func _init(model: ParkModel, initial_seed: int) -> void:
	run_seed = initial_seed
	for kind in TrickRun.TOUCH_FLIPS:
		_simple.append(TrickRun.NAMES[kind])
	singles.append_array(_simple)
	var openers := _simple.duplicate()
	for kind in TrickRun.AIR_GRABS:
		var grab: String = TrickRun.GRAB_NAMES[kind]
		singles.append(grab)
		openers.append(grab)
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

	# At least one visible call always works with a plain jump or a single flick.
	var rng := RandomNumberGenerator.new()
	rng.seed = run_seed
	calls.append(openers.pop_at(rng.randi_range(0, openers.size() - 1)))
	if calls[0] not in _simple:
		openers = _simple
	calls.append(openers[rng.randi_range(0, openers.size() - 1)])
	calls.append(_draw(obstacles, 0))


static func _first_move(card: String) -> String:
	return card.get_slice(LINK, 0).get_slice(TOGETHER, 0)


func _draw(pool: Array, index: int) -> String:
	# A Kickflip and a Kickflip → Manual would show identical first inputs.
	# The replacement also starts differently from the call just completed.
	var starts := calls.map(_first_move)
	var different := func(card: String): return _first_move(card) not in starts
	var choices := pool.filter(different)
	if choices.is_empty():
		choices = singles.filter(different)
	var rng := RandomNumberGenerator.new()
	rng.seed = run_seed + index + 2
	return choices[rng.randi_range(0, choices.size() - 1)]


func _refill(slot: int) -> void:
	if pending == 0:
		saved_calls = calls.duplicate()
	pending += 1
	var index := cleared + pending
	var pool := singles
	match index % 6:
		0, 4: pool = obstacles
		1, 3: pool = pairs
		5: pool = lines
	var keep_simple := false
	for other in SLOTS:
		if other != slot and calls[other] in _simple:
			keep_simple = true
	calls[slot] = _draw(pool if keep_simple else _simple, index)


func prompt(slot := 0) -> String:
	return calls[slot]


func step_for(slot: int) -> int:
	return step if step_slot == slot else 0


func target(slot := 0) -> String:
	return prompt(slot).split(LINK)[step_for(slot)]


static func matches_move(required: String, actions: Array) -> bool:
	if required == ANY_GRAB:
		return actions.any(func(action): return action in TrickRun.GRAB_NAMES)
	return required in actions


## One contact can advance multiple ordered steps in one call (e.g. a flip
## onto a grind), but can never score a second card. Keep an ongoing line
## first, then prefer the most specific match, breaking ties left to right.
func _accept(groups: Array, banking: bool) -> void:
	var chosen := -1
	var moves := 0
	var progress := 0
	var complete := false
	for slot in SLOTS:
		var before := step_for(slot)
		# Changing trucks or pivoting in place can finish this contact's
		# linked call, never a new one or the just-refilled slot.
		if contact_slot >= 0 and (slot != contact_slot or not before):
			continue
		var steps := prompt(slot).split(LINK)
		var cursor := before
		var count := 0
		for actions in groups:
			var required := steps[cursor].split(TOGETHER)
			if not _matches(required, actions):
				continue
			count += required.size()
			cursor += 1
			if cursor == steps.size():
				break
		var done := cursor == steps.size()
		if count == 0 or (not done and (banking or (step > 0 and not before))):
			continue
		# A grab also contains an Ollie and a named rail pose is also a Grind.
		# Prefer the specific call when the other conditions are identical.
		var specific := count == moves and done == complete and prompt(chosen) in ["Ollie", "Grind"] \
				and prompt(slot) not in ["Ollie", "Grind"]
		if before or count > moves or (count == moves and done and not complete) or specific:
			chosen = slot
			moves = count
			progress = cursor
			complete = done
		if before:
			break
	if chosen < 0:
		return
	contact_slot = chosen
	if not complete:
		step_slot = chosen
		step = progress
	else:
		if chosen == step_slot:
			step_slot = 0
			step = 0
		_refill(chosen)


static func _matches(required: PackedStringArray, actions: Array) -> bool:
	for move in required:
		if not matches_move(move, actions):
			return false
	return true


func cancel_line() -> void:
	_end_line(false)


func _end_line(bank: bool) -> void:
	if pending:
		if bank:
			cleared += pending
		else:
			calls = saved_calls
		saved_calls = []
	pending = 0
	step = 0
	step_slot = 0
	seen_parts = 0
	air_out = false
	contact_slot = -1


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
		contact_slot = -1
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
	var groups := []
	if not landing.is_empty():
		groups.append(landing)
	if not support.is_empty():
		if "Wallride" in support:
			contact_slot = -1
		groups.append(support)
	if state.is_grinding() and previous_grind != state.grind_kind:
		var rail: RailSurface = model.rails[state.grind_rail_id]
		var pose: String = "50-50" if state.grind_kind == SimState.Grind.FIFTY_FIFTY else TrickRun.GRIND_NAMES[state.grind_kind]
		var grinds := [pose]
		if previous_grind < 0:
			contact_slot = -1
			grinds.append("Grind")
			grinds.append("Slappy" if rail.curb else "Rail grind")
		groups.append(grinds)
	var banking := state.is_grounded() and run.stance == TrickRun.Stance.RIDE
	if not groups.is_empty():
		_accept(groups, banking)
	if banking or ticks_left == 0:
		_end_line(banking)


func _valid_calls(cards: Array) -> bool:
	if cards.size() != SLOTS:
		return false
	var simple := false
	var starts := []
	for card in cards:
		if not card is String or _first_move(card) in starts:
			return false
		starts.append(_first_move(card))
		if card not in singles and card not in obstacles and card not in pairs and card not in lines:
			return false
		if card in _simple:
			simple = true
	return simple


func restore(data: Dictionary, parts: int) -> bool:
	if not SimSnapshot.same_shape(data, SimSnapshot.fields(self, FIELDS)) \
			or data.ticks_left < 0 or data.ticks_left > DURATION \
			or data.cleared < 0 or data.pending < 0 or data.cleared > DURATION or data.pending > DURATION \
			or data.cleared + data.pending > DURATION - data.ticks_left \
			or data.seen_parts < 0 or data.seen_parts > parts or data.step < 0 \
			or data.step_slot < 0 or data.step_slot >= SLOTS or (data.step == 0 and data.step_slot != 0) \
			or data.contact_slot < -1 or data.contact_slot >= SLOTS \
			or (data.contact_slot >= 0 and not (data.pending or data.step)) \
			or (data.ticks_left == 0 and (data.pending or data.step or data.air_out)) \
			or not _valid_calls(data.calls) or data.step >= data.calls[data.step_slot].split(LINK).size():
		return false
	if data.pending > 0:
		if not _valid_calls(data.saved_calls):
			return false
	elif not data.saved_calls.is_empty():
		return false
	SimSnapshot.restore_fields(self, data, FIELDS)
	return true

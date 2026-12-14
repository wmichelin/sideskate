extends CanvasLayer
## Coach an available mission without interrupting skating or restricting input.

const M = preload("res://scripts/sim/school_missions.gd")

@onready var _player: Node = $"../Player"
@onready var _touch: TouchControls = $"../TouchControls"
@onready var _title: Label = %Title
@onready var _hint: Label = %Hint
@onready var _charge: ProgressBar = %Charge
@onready var _card: PanelContainer = $Card

var _unlock_notice := "%d Parks Unlocked!" % (GameSession.PARKS.size() - 1)
var _done := 0
var _notice := ""
var _remaining := 0.0
var _active: Array[int] = []
var _suggestion := 0
var _rotate_in := 0.0
var _grabs := 0


func _ready() -> void:
	process_physics_priority = 5
	_done = GameSession.progress.completed
	_grabs = GameSession.progress.grabs
	visible = false
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title.add_theme_font_size_override("font_size", 24)
	_hint.add_theme_font_size_override("font_size", 24)
	_hint.add_theme_font_override("font", UiChrome.BOLD)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED:
		hide()


func _physics_process(delta: float) -> void:
	var sim: PlayerSim = _player.get_sim()
	if sim == null or sim.school == null:
		visible = false
		return
	var p := GameSession.progress
	_remaining -= delta
	if p.completed != _done:
		var earned := p.completed & ~_done
		var unlocked := p.parks_open() and (earned & M.BASICS) != 0
		_notice = _unlock_notice if unlocked else "✓  " + _names(earned)
		_remaining = 3.0 if unlocked else 1.35
		_done = p.completed
		_rotate_in = 0
	elif p.grabs != _grabs:
		for i in TrickRun.GRAB_NAMES.size():
			if (p.grabs & ~_grabs) & (1 << i):
				_notice = "✓  " + TrickRun.GRAB_NAMES[i] + " landed"
		_remaining = 1.35
	_grabs = p.grabs
	_active.clear()
	var open := M.available(_done)
	if open & p.pinned:
		_active.append(p.pinned)
	elif p.parks_open() and open:
		_active.append(_suggest(sim, open, delta))
	if p.parks_open():
		for id in [M.COMBO, M.SCORE]:
			if open & id and id not in _active:
				_active.append(id)
	for id in M.NAMES:
		if open & id and id not in _active and _active.size() < 3:
			_active.append(id)
	visible = _remaining > 0 or not _active.is_empty()
	if not visible:
		return
	var safe := UiChrome.safe_area(get_viewport())
	_card.size = Vector2(minf(910, safe.size.x - 310), 0)
	_card.position = Vector2(safe.get_center().x - _card.size.x / 2, safe.position.y + 16)
	_title.modulate = UiChrome.accent if _remaining > 0 else UiChrome.highlight
	if _remaining > 0:
		_title.text = _notice
		if _notice == _unlock_notice:
			_hint.text = "Keep skating for extras. Pause to pin a lesson or switch parks."
		elif _active.is_empty():
			_hint.text = "Rail School complete! Try your best line in another park."
		else:
			_hint.text = _instruction(_active.front(), sim)
	else:
		var list := PackedStringArray()
		for id in _active:
			var label: String = M.NAMES[id]
			if id == M.COMBO:
				label = "Combo %d/%d" % [sim.tricks.best_combo, M.COMBO_TARGET]
			elif id == M.SCORE:
				label = "Score %d/%d" % [sim.tricks.score, M.SCORE_TARGET]
			elif id == M.TRIO:
				label += " %d/3" % p.grab_count()
			list.append(("★ " if p.pinned == id else "") + label)
		var counter := "%d/4 basics    /    " % M.count(_done & M.BASICS) if not p.parks_open() else ""
		_title.text = counter + "   ·   ".join(list)
		_hint.text = _instruction(_active.front(), sim)
	_charge.visible = sim.ollie_charge > 0
	_charge.value = sim.ollie_charge


## Recommend the next move before contact. Keep a cue through the jump.
func _suggest(sim: PlayerSim, open: int, delta: float) -> int:
	var state := sim.state
	var rail := sim.rail_line.rail
	var x := state.position.x
	var on_approach := (x >= rail.x_min - 18 * sim.model.cell_w and x <= rail.x_max + 18 * sim.model.cell_w
			and sim.rail_line.lane_distance(state.position.y) <= SimTolerances.RAIL_SNAP_RADIUS
			and (x <= rail.x_max if state.facing == "r" else x >= rail.x_min))
	if open & M.REVERT and (sim.tricks.stance == TrickRun.Stance.REVERT or state.is_hanging()
			or sim.model.pipes.has(state.surface_id)
			or (x < 14 * sim.model.cell_w and state.facing == "l")
			or (x > sim.model.width - 14 * sim.model.cell_w and state.facing == "r")):
		return M.REVERT
	if open & M.MANUAL and (sim.tricks.stance == TrickRun.Stance.MANUAL or ("Manual" in sim.tricks.parts or "Nose Manual" in sim.tricks.parts)):
		return M.MANUAL
	if (state.is_grinding() or on_approach or sim.school.changed_grind) and open & (M.GRIND | M.CHANGE):
		return M.GRIND if open & M.GRIND else M.CHANGE
	if _suggestion == M.MANUAL and open & M.MANUAL and sim.state.is_airborne():
		return M.MANUAL
	if sim.tricks.active > TrickRun.Kind.OLLIE and open & M.LINK:
		return M.LINK
	if sim.tricks.last_grab != TrickRun.NONE and open & (M.GRAB | M.TRIO):
		return M.GRAB if open & M.GRAB else M.TRIO
	_rotate_in -= delta
	if not open & _suggestion or (_rotate_in <= 0 and state.is_grounded()):
		const LESSONS := [M.GRAB, M.TRIO, M.MANUAL, M.LINK, M.CHANGE, M.GRIND, M.REVERT, M.TRANSFER, M.COMBO, M.SCORE]
		var index := LESSONS.find(_suggestion)
		for i in LESSONS.size():
			var id: int = LESSONS[(index + i + 1) % LESSONS.size()]
			if open & id:
				_suggestion = id
				_rotate_in = 8.0
				break
	return _suggestion


func _names(flags: int) -> String:
	var names := PackedStringArray()
	for id in M.NAMES:
		if flags & id:
			names.append(M.NAMES[id])
	return " + ".join(names)


func _instruction(id: int, sim: PlayerSim) -> String:
	var pad := GameSession.using_gamepad
	var touch := _touch.is_overlay_active() and not pad
	var mirror: bool = _player.mirrored_tricks()
	var kick := "→" if mirror else "←"
	var steer := "Drag on the left" if touch else ("Use the left stick" if pad else "Use A / D")
	var jump := "the right side" if touch else ("Cross" if pad else "Space")
	match id:
		M.ROLL:
			if absf(sim.school.roll) < 2 * sim.model.cell_w:
				return steer + " to roll. Reverse direction to brake."
			return steer + (" to the left to brake." if sim.school.roll > 0 else " to the right to brake.")
		M.LANES:
			if touch:
				return "While rolling, drag up (far) or down (near) on the left."
			return "While rolling, move the left stick up (far) or down (near)." if pad else "While rolling, use W (far) or S (near) to cross one lane."
		M.OLLIE:
			return "Hold %s, then release to jump. Land on the flat." % jump
		M.FLIP:
			if touch:
				return "Hold on the right, then swipe %s to kickflip." % kick
			return "Release Cross with the right stick %s." % kick if pad else "Hold Space, tap 1, then release Space."
		M.GRIND, M.CHANGE:
			var target := "right thumb" if touch else "right stick"
			var change := "Hold %s ↑ or ↓ for Nosegrind or 5-0." % target if touch or pad else "Hold J, K or L for Crook, Nosegrind or Overcrook."
			if sim.school.changed_grind:
				return "Grind switched! Ride to the end and land."
			if sim.state.is_airborne() and not sim.tricks.rails.is_empty():
				return "Land clear of the rail to finish the grind."
			if sim.state.is_grinding():
				if sim.state.grind_kind == SimState.Grind.BOARDSLIDE:
					return "Boardslide locked. Land straight next time to switch grinds."
				if id == M.GRIND:
					return "Keep holding to ride off the end. " + change
				if sim.state.grind_kind == SimState.Grind.NOSEGRIND:
					return "Hold %s ↓ to switch to 5-0." % target if touch or pad else "Hold J to switch to Crook."
				return change
			if sim.state.is_airborne():
				return "Hold %s again to catch the rail. Keep holding." % jump
			if id == M.CHANGE:
				return "On a rail, keep holding %s. " % jump + change
			if sim.rail_line.lane_distance(sim.state.position.y) > SimTolerances.RAIL_SNAP_RADIUS:
				return "Line up with a dashed lane. Ollie at the gold stripes."
			return "Release %s at the gold stripes, then hold again to grind." % jump
		M.GRAB, M.TRIO:
			var kind := TrickRun.Grab.NOSEGRAB
			if id == M.TRIO:
				for candidate in TrickRun.AIR_GRABS:
					if not _grabs & (1 << candidate):
						kind = candidate
						break
			var grab := sim.tricks.grab
			if grab != TrickRun.NONE:
				return "%s! Release to land or keep holding for a manual." % TrickRun.GRAB_NAMES[grab]
			var sector := TrickRun.AIR_GRABS.find(kind)
			var direction: String = TrickRun.DIRECTIONS[TrickRun.orient_sector(sector, mirror)]
			var hold := "tap %d" % (KeyboardFlips.SECTORS.find(sector) + 1)
			if touch:
				hold = "swipe %s on the right" % direction
			elif pad:
				hold = "flick the right stick %s" % direction
			return "Ollie first. In the air, %s for %s." % [hold, TrickRun.GRAB_NAMES[kind]]
		M.LINK:
			if sim.tricks.last_grab != TrickRun.NONE and sim.tricks.active > TrickRun.Kind.OLLIE:
				return "Flip and grab! Land to finish the line."
			if sim.tricks.active > TrickRun.Kind.OLLIE:
				return "Grab now! " + ("Swipe up on the right." if touch else ("Flick the right stick up." if pad else "Tap 3."))
			if touch:
				return "Charge, swipe %s for a kickflip, then swipe ↑ in the air." % kick
			return "Release Cross with the stick %s, center it, then flick ↑." % kick if pad else "Hold Space, tap 1, release Space, then tap 3 in the air."
		M.MANUAL:
			if M.manual_combo(sim.tricks.combo().names):
				return "Combo linked! Land without holding to bank the points."
			if sim.tricks.stance == TrickRun.Stance.MANUAL:
				if touch:
					return "Manual! Swipe down with your right thumb to flip out."
				return "Manual! Aim the right stick, then release Cross." if pad else "Manual! Tap 2, then release Space to flip out."
			if ("Manual" in sim.tricks.parts or "Nose Manual" in sim.tricks.parts):
				return "Try another manual. Flip as you leave it, then land cleanly."
			if sim.state.is_airborne():
				return "Hold %s before landing on flat ground to manual." % jump
			if touch:
				return "Swipe right to flip. Hold on the right as you land, then swipe down."
			return "Flick the right stick. Hold Cross to manual, then flip out." if pad else "Hold Space, tap 1 and release. Hold Space again on landing."
		M.REVERT:
			if sim.tricks.stance == TrickRun.Stance.REVERT:
				return "Keep holding %s through the turn into a manual." % jump
			if sim.state.is_hanging():
				return "Hold %s through the landing and the half-turn." % jump
			return "Ride up an end pipe at speed. Let go of steering, then hold %s as you land." % jump
		M.COMBO:
			if sim.tricks.combo().total >= M.COMBO_TARGET:
				return "Enough for High Combo! Land without holding to score."
			return "In one combo, grind a rail, flip out and hold %s to manual. Pop again to finish." % jump
		M.SCORE:
			return "Build your score this session. Land without holding to bank each combo."
		M.TRANSFER:
			return ("Go to the far edge. " + ("Drag right on the left" if touch else ("Hold right" if pad else "Hold D"))
					+ " through the gold pipe.")
	return ""

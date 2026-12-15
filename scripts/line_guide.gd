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
var _active := 0
@onready var missions: Button = $Missions
var _grabs := 0


func _ready() -> void:
	process_physics_priority = 5
	UiChrome.apply_menu_button(missions, 20, Vector2(146, UiChrome.touch_size(get_viewport())))
	missions.focus_mode = Control.FOCUS_NONE
	missions.pressed.connect($"../PauseMenu".open_missions)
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
	elif p.grabs != _grabs:
		for i in TrickRun.GRAB_NAMES.size():
			if (p.grabs & ~_grabs) & (1 << i):
				_notice = "✓  " + TrickRun.GRAB_NAMES[i] + " landed"
		_remaining = 1.35
	_grabs = p.grabs
	var choices := M.available(_done)
	_active = p.pinned if choices & p.pinned else _suggest(sim, choices)
	visible = _remaining > 0 or _active != 0
	if not visible:
		return
	var safe := UiChrome.safe_area(get_viewport())
	missions.position = Vector2(safe.end.x - missions.size.x - 8, safe.position.y + 16)
	_card.size = Vector2(minf(880, safe.size.x - 340), 0)
	_card.position = Vector2(safe.get_center().x - _card.size.x / 2, safe.position.y + 16)
	_title.modulate = UiChrome.accent if _remaining > 0 else UiChrome.highlight
	if _remaining > 0:
		_title.text = _notice
		if _notice == _unlock_notice:
			_hint.text = "Keep skating or choose another park. Extras are optional."
		elif not _active:
			_hint.text = "Rail School complete! Try your best line in another park."
		else:
			_hint.text = "Next up   /   " + M.NAMES[_active] + "     ·     Pick any hint in Missions."
	else:
		var counter := "%d/4 BASICS" % M.count(_done & M.BASICS)
		if p.parks_open() or not _active & M.BASICS:
			counter = "%d/%d MISSIONS" % [M.count(_done), M.NAMES.size()]
		var label: String = M.NAMES[_active]
		match _active:
			M.COMBO: label += "   %d / %d" % [sim.tricks.best_combo, M.COMBO_TARGET]
			M.SCORE: label += "   %d / %d" % [sim.tricks.score, M.SCORE_TARGET]
			M.TRIO: label += "   %d / 3" % p.grab_count()
		_title.text = ("★  " if p.pinned else "") + label + "      /      " + counter
		_hint.text = _instruction(_active, sim)
	_charge.visible = sim.ollie_charge > 0
	_charge.value = sim.ollie_charge


## One cue at a time. A pin overrides suggestions, never scoring.
func _suggest(sim: PlayerSim, choices: int) -> int:
	var state := sim.state
	if state.is_grinding() or sim.school.changed_grind:
		if choices & M.CHANGE and (sim.school.changed_grind or not choices & M.GRIND):
			return M.CHANGE
		if choices & M.GRIND:
			return M.GRIND
	if state.is_wallriding() and choices & M.WALL:
		return M.WALL
	if sim.tricks.stance == TrickRun.Stance.MANUAL and choices & M.MANUAL:
		return M.MANUAL
	if state.is_airborne():
		if sim.tricks.active > TrickRun.Kind.OLLIE and choices & M.LINK:
			return M.LINK
		if sim.tricks.last_grab != TrickRun.NONE and choices & M.GRAB:
			return M.GRAB
	for id in M.NAMES:
		if choices & id:
			return id
	return 0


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
		M.WALL:
			if sim.state.is_wallriding():
				return "Ride the arc down or release %s to jump away." % jump
			var up := "drag up on the left" if touch else ("push the left stick up" if pad else "hold W")
			return "Build speed, then %s into the wall." % up
		M.GRIND, M.CHANGE:
			if sim.state.is_grinding():
				if sim.school.changed_grind or id == M.GRIND or sim.state.grind_kind == SimState.Grind.BOARDSLIDE:
					var lead := "Grind switched!" if sim.school.changed_grind else "Locked in!"
					return lead + " Hold and release %s to jump off." % jump
				if sim.state.grind_kind == SimState.Grind.NOSEGRIND:
					return "Hold ↓ on the right for 5-0." if touch or pad else "Hold J to switch to Crook."
				return "Hold ↑ on the right for Nosegrind." if touch or pad else "Hold K to switch to Nosegrind."
			if sim.state.is_airborne() and not sim.tricks.rails.is_empty():
				return "Steer off the curb and land on the flat."
			var curb: RailSurface = sim.model.rails.values()[0]
			var far := sim.state.position.y < curb.z
			var direction := "up" if far else "down"
			if not touch and not pad:
				return "Roll and press %s toward the yellow curb. No jump needed." % ("W" if far else "S")
			return "Roll and steer %s on the left into the yellow curb." % direction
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
			var arc := "with your left thumb" if touch else ("with the left stick" if pad else "with A, W, D")
			return "While rolling on four wheels, sweep a quick half-circle %s." % arc
		M.COMBO:
			if sim.tricks.combo().total >= M.COMBO_TARGET:
				return "Enough for High Combo! Land without holding to score."
			return "In one combo, grind the curb, flip out and hold %s to manual. Pop again to finish." % jump
		M.SCORE:
			return "Build your score this session. Land without holding to bank each combo."
	return ""

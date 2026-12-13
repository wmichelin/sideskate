extends CanvasLayer
## Coach an available mission without interrupting skating or restricting input.

const M = preload("res://scripts/sim/school_missions.gd")

@onready var _player: Node = $"../Player"
@onready var _touch: TouchControls = $"../TouchControls"
@onready var _title: Label = %Title
@onready var _hint: Label = %Hint
@onready var _charge: ProgressBar = %Charge
@onready var _card: PanelContainer = $Card

var _done := 0
var _notice := ""
var _remaining := 0.0
var _active: Array[int] = []


func _ready() -> void:
	process_physics_priority = 5
	_done = GameSession.progress.completed
	visible = false
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title.add_theme_font_size_override("font_size", 24)
	_hint.add_theme_font_size_override("font_size", 24)
	_hint.add_theme_font_override("font", UiChrome.BOLD)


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
		_notice = "4 Parks Unlocked!" if unlocked else "✓  " + _names(earned)
		_remaining = 3.0 if unlocked else 1.35
		_done = p.completed
	_active.clear()
	var open := M.available(_done)
	if open & p.pinned:
		_active.append(p.pinned)
	for id in M.NAMES:
		if open & id and id != p.pinned and _active.size() < 3:
			_active.append(id)
	visible = _remaining > 0 or not _active.is_empty()
	if not visible:
		return
	var safe := UiChrome.safe_area(get_viewport())
	_card.size = Vector2(minf(910, safe.size.x - 310), 0)
	_card.position = Vector2(safe.get_center().x - _card.size.x / 2, safe.position.y + 16)
	_title.modulate = UiChrome.MINT if _remaining > 0 else UiChrome.GOLD
	if _remaining > 0:
		_title.text = _notice
		_hint.text = "Keep skating or pause to choose a park." if _notice == "4 Parks Unlocked!" else "Mission complete"
	else:
		var list := PackedStringArray()
		for id in _active:
			list.append(("★ " if p.pinned == id else "") + M.NAMES[id])
		var counter := "%d/4 basics" % M.count(_done & M.BASICS) if not p.parks_open() else "Extra"
		_title.text = counter + "    /    " + "    ·    ".join(list)
		_hint.text = _instruction(_active.front(), sim)
	_charge.visible = sim.ollie_charge > 0
	_charge.value = sim.ollie_charge


func _names(flags: int) -> String:
	var names := PackedStringArray()
	for id in M.NAMES:
		if flags & id:
			names.append(M.NAMES[id])
	return " + ".join(names)


func _instruction(id: int, sim: PlayerSim) -> String:
	var pad := GameSession.using_gamepad
	var touch := _touch.is_overlay_active() and not pad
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
				return "Hold on the right, then swipe right to kickflip."
			return "Release Cross and tap Square in the air." if pad else "Hold Space, tap 1, then release Space."
		M.GRIND:
			if sim.state.is_grinding():
				return "Ride to the end or release %s and land." % jump
			return "Roll right. Release %s at the gold stripes, then hold again." % jump
		M.GRAB:
			var grab := "drag up on the right" if touch else ("hold the right stick up" if pad else "hold K")
			return "Ollie, then %s in the air to nosegrab." % grab
		M.LINK:
			if touch:
				return "Fully charge, swipe right, then swipe down in the air."
			return "Fully charge, release Cross, then tap Square twice." if pad else "Hold Space, tap 1, release Space, then tap 2 in the air."
		M.TRANSFER:
			return ("Go to the far edge. " + ("Drag right on the left" if touch else ("Hold right" if pad else "Hold D"))
					+ " through the gold pipe.")
	return ""

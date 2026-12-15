extends CanvasLayer
## The suggestion is presentation only. All missions in this lesson count.

const M = preload("res://scripts/sim/school_missions.gd")
const TOAST_TIME := 1.65

@onready var _player: Node = $"../Player"
@onready var _touch: TouchControls = $"../TouchControls"
@onready var _title: Label = %Title
@onready var _hint: Label = %Hint
@onready var _charge: ProgressBar = %Charge
@onready var _card: PanelContainer = $Card
@onready var missions: Button = $Missions
@onready var _preview: Control = $Card/Row/Preview
@onready var _toast: PanelContainer = $Toast
@onready var _message: Label = $Toast/Message

var _done := 0
var _active := 0
var _queue: Array[String] = []
var _remaining := 0.0
var _direction := Vector2.ZERO
var _phase := 0.0
var _next_lesson := ""


func _ready() -> void:
	process_physics_priority = 5
	_done = GameSession.progress.completed
	missions.pressed.connect(_choose)
	_preview.draw.connect(_draw_preview)
	_toast.draw.connect(_draw_check)
	_toast.hide()
	hide()


func _choose() -> void:
	if not _next_lesson.is_empty():
		GameSession.play_level(_next_lesson)
	else:
		$"../PauseMenu".open_missions()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED:
		hide()


func _physics_process(delta: float) -> void:
	var sim: PlayerSim = _player.get_sim()
	if sim == null or sim.school == null:
		hide()
		return
	var p := GameSession.progress
	var lesson := sim.school.lesson
	if p.completed != _done:
		var earned := p.completed & ~_done
		for id in M.NAMES:
			if earned & id:
				_queue.append(M.NAMES[id])
		if p.parks_open() and earned & M.BASICS:
			_queue.append("%d Parks Unlocked!" % (GameSession.PARKS.size() - 1))
		_done = p.completed
	var choices := M.available(_done) & lesson
	var next := p.pinned if choices & p.pinned else _suggest(sim, choices)
	if _active != next:
		_phase = 0
	_active = next
	_next_lesson = ""
	if not choices:
		if lesson == M.STREET:
			_next_lesson = GameSession.SPINE_LEVEL
		elif lesson == M.AIR:
			_next_lesson = GameSession.RAILS_LEVEL
	_card.visible = _active != 0 or not _next_lesson.is_empty()
	missions.visible = _card.visible
	visible = _card.visible or _remaining > 0 or not _queue.is_empty()
	if not visible:
		return
	var safe := UiChrome.safe_area(get_viewport())
	var width := minf(424, safe.size.x * 0.37)
	var corner := Vector2(safe.end.x - width - 18, safe.position.y + 16)
	if _card.visible:
		_direction = Vector2.ZERO
		var count := M.count(_done & lesson)
		_preview.visible = _active != 0
		if _active:
			_title.text = "%s   %d/%d    >" % [
					("PIN   /   " if p.pinned else "") + str(M.NAMES[_active]), count, M.count(lesson)]
			_hint.text = _instruction(sim)
		else:
			_title.text = "NEXT   /   LESSON 2" if lesson == M.STREET else "NEXT   /   LESSON 3"
			_hint.text = "Tap for endless spines" if lesson == M.STREET else "Tap for endless rails"
		_charge.visible = sim.ollie_charge > 0
		_charge.value = sim.ollie_charge
		_card.size = Vector2(width, 0)
		_card.position = corner
		missions.position = corner
		missions.size = _card.size
		_phase = fmod(_phase + delta * 0.65, 1.0)
		_preview.queue_redraw()
	_update_toast(delta, corner + Vector2.DOWN * (_card.size.y + 10 if _card.visible else 0), width)


func _update_toast(delta: float, origin: Vector2, width: float) -> void:
	_remaining = maxf(0, _remaining - delta)
	if not _remaining and not _queue.is_empty():
		_message.text = _queue.pop_front()
		_remaining = TOAST_TIME
	_toast.visible = _remaining > 0
	if not _toast.visible:
		return
	var reveal := smoothstep(0.0, 0.20, TOAST_TIME - _remaining) * smoothstep(0.0, 0.23, _remaining)
	_toast.modulate.a = reveal
	_toast.size = Vector2(width, 0)
	_toast.position = origin + Vector2.UP * (1.0 - reveal) * 12
	_toast.queue_redraw()


func _draw_check() -> void:
	var t := clampf((TOAST_TIME - _remaining - 0.09) / 0.29, 0.0, 1.0)
	var c := Vector2(31, _toast.size.y / 2)
	var joint := c + Vector2(-3, 8)
	var start := c + Vector2(-12, -1)
	_toast.draw_line(start, start.lerp(joint, minf(1.0, 3.0*t)), UiChrome.accent, 5, true)
	if t > 0.333:
		_toast.draw_line(joint, joint.lerp(c + Vector2(13, -10), 1.5*t - 0.5), UiChrome.accent, 5, true)


func _draw_preview() -> void:
	var c := _preview.size / 2
	var t := smoothstep(0.08, 0.65, _phase)
	var tip := c + _direction * 30.0 * t
	_preview.draw_circle(c, 36, Color("#39312b"), true, -1, true)
	_preview.draw_circle(c, 36, Color("#9d8a74"), false, 2, true)
	if _direction != Vector2.ZERO:
		var end := c + _direction * 30
		_preview.draw_line(c, end, UiChrome.highlight, 4, true)
		for side in [-1, 1]:
			_preview.draw_line(end, end - _direction.rotated(side * 0.68) * 13, UiChrome.highlight, 4, true)
	else:
		_preview.draw_arc(c, 24, -PI/2, TAU*t - PI/2, 40, UiChrome.highlight, 3, true)
	var fade := 1.0 - smoothstep(0.72, 0.97, _phase)
	_preview.draw_circle(tip, 11 * fade, UiChrome.accent, true, -1, true)


func _suggest(sim: PlayerSim, choices: int) -> int:
	if sim.state.is_grinding():
		if choices & M.CHANGE and (sim.school.changed_grind or not choices & M.GRIND):
			return M.CHANGE
		if choices & M.GRIND:
			return M.GRIND
	if sim.state.is_wallriding() and choices & M.WALL:
		return M.WALL
	if sim.tricks.stance == TrickRun.Stance.MANUAL and choices & M.CHAIN and not sim.tricks.rails.is_empty():
		return M.CHAIN
	if sim.state.is_airborne() and sim.tricks.active > TrickRun.Kind.OLLIE and choices & M.LINK:
		return M.LINK
	for id in M.NAMES:
		if choices & id:
			return id
	return 0


func _instruction(sim: PlayerSim) -> String:
	var pad := GameSession.using_gamepad
	var touch := _touch.is_overlay_active() and not pad
	var mirror: bool = _player.mirrored_tricks()
	var left := "Left thumb" if touch else ("Left stick" if pad else "A / D")
	var right := "Right thumb" if touch else "Right stick"
	var jump := "right side" if touch else ("Cross" if pad else "Space")
	var run := sim.tricks
	var state := sim.state
	match _active:
		M.ROLL:
			if absf(sim.school.roll) >= 2 * sim.model.cell_w:
				_direction = Vector2.LEFT * signf(sim.school.roll)
				return left + "   /   Reverse to brake"
			_direction = Vector2.RIGHT
			return left + "   /   Move right to roll"
		M.OLLIE:
			return "Hold %s, then let go" % jump
		M.FLIP, M.LINK:
			if _active == M.LINK and run.active > TrickRun.Kind.OLLIE:
				_direction = Vector2.UP
				return right + "   /   Swipe up in air" if touch or pad else "Tap 3 in the air"
			_direction = Vector2.RIGHT if mirror else Vector2.LEFT
			if not touch and not pad:
				return "Hold Space, tap 1, release Space"
			return right + ("   /   Flip, then grab" if _active == M.LINK else "   /   Flick to kickflip")
		M.WALL:
			if state.is_wallriding():
				return "Ride down or Ollie away"
			_direction = Vector2.UP
			return left + "   /   Steer up at speed" if touch or pad else "Build speed, hold W into wall"
		M.GRIND, M.CHANGE:
			if state.is_grinding():
				if sim.school.changed_grind:
					return "Grind switched! Ollie off"
				if _active == M.GRIND or state.grind_kind == SimState.Grind.BOARDSLIDE:
					return "Hold and release %s to exit" % jump
				_direction = Vector2.DOWN if state.grind_kind == SimState.Grind.NOSEGRIND else Vector2.UP
				return right + "   /   Hold to switch" if touch or pad else "Hold Space and J or K"
			if state.is_airborne() and not run.rails.is_empty():
				return "Steer clear and land"
			var curb: RailSurface = sim.model.rails.values()[0]
			_direction = Vector2.UP if state.position.y < curb.z else Vector2.DOWN
			return (left if touch or pad else "W / S") + "   /   Roll onto yellow"
		M.GRAB, M.TRIO:
			var sector := 0
			if _active == M.TRIO:
				for i in TrickRun.AIR_GRABS.size():
					if not GameSession.progress.grabs & (1 << TrickRun.AIR_GRABS[i]):
						sector = i
						break
			_direction = Vector2.UP.rotated(TrickRun.orient_sector(sector, mirror) * PI / 4)
			var name_key: String = TrickRun.GRAB_NAMES[TrickRun.AIR_GRABS[sector]]
			var action := right if touch or pad else "Tap %d" % (KeyboardFlips.SECTORS.find(sector) + 1)
			return "%s in air for %s" % [action, name_key]
		M.FIFTY, M.SLIDE, M.EXIT, M.CHAIN:
			if state.is_grinding():
				if _active == M.EXIT:
					_direction = Vector2.DOWN
					return "Flip near the end" if touch or pad else "Near end, tap 2 and release"
				if _active == M.CHAIN and run.rails.size() < 2:
					return "Keep holding %s to manual" % jump
				if sim.ollie_pressed:
					return "Release %s near the end" % jump
				return "Hold and release %s to exit" % jump
			if run.stance == TrickRun.Stance.MANUAL:
				return "Release at gold, then hold again"
			if state.is_airborne():
				if state.grind_remount_cooldown > 0 or M.rail_chain(run):
					return "Land clean to bank it"
				if _active == M.SLIDE:
					_direction = Vector2.LEFT
					return "Turn 90° onto the rail"
				if _active == M.CHAIN:
					return "Hold %s to link rails" % jump
				return "Land on top or tap %s" % jump
			var rail: RailSurface = sim.model.rails.values()[0]
			var gap := rail.z - state.position.y
			if absf(gap) > SimTolerances.RAIL_SNAP_RADIUS:
				_direction = Vector2.UP if gap > 0 else Vector2.DOWN
				return "Steer between the dashes"
			return "Hold %s, release at gold" % jump
		M.TRANSFER:
			_direction = Vector2.LEFT if state.facing == "l" else Vector2.RIGHT
			return left + "   /   Hold past the lip"
		M.SPIN:
			_direction = Vector2.RIGHT
			return left + "   /   Turn in air, then center"
		M.COMBO:
			return "Bank one combo   %d / %d" % [run.best_combo, M.COMBO_TARGET]
		M.SCORE:
			return "Bank points   %d / %d" % [run.score, M.SCORE_TARGET]
	return ""

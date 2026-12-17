class_name TrickMatchHud
extends CanvasLayer
## A compact callout above the rider. The existing score and combo stay below.

const DISPLAY := preload("res://assets/street/Anton-Regular.ttf")
const PINK := Color("#ff388a")
const PAPER := Color("#fff9f6")
const WIDTH := 868.0
@onready var player: Node = $"../Player"
@onready var touch: TouchControls = $"../TouchControls"
var banner := Control.new()
var hint := ""
var _last_count := 0
var _flash := 0
var _results: Control


func _ready() -> void:
	layer = 25
	process_physics_priority = 14
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.size = Vector2(WIDTH, 148)
	banner.draw.connect(_draw_banner)
	add_child(banner)


func _physics_process(_delta: float) -> void:
	var sim: PlayerSim = player.get_sim()
	if sim == null or sim.trick_match == null:
		return
	var game := sim.trick_match
	if game.ticks_left == 0:
		_finish(sim)
		return
	if game.cleared > _last_count:
		_flash = 40
		_last_count = game.cleared
	_flash = maxi(0, _flash - 1)
	hint = TrickHints.current(sim, player.mirrored_tricks(), player.tricks_left(),
			GameSession.using_gamepad, touch.is_overlay_active() and not GameSession.using_gamepad)
	var safe := UiChrome.safe_area(get_viewport())
	var width := minf(WIDTH, safe.size.x - 2.0 * (touch._root.pause.size.x + 36 if touch.is_overlay_active() else 32))
	banner.scale = Vector2.ONE * width / WIDTH
	banner.position = Vector2(safe.get_center().x - width * 0.5, safe.position.y + 14)
	banner.queue_redraw()


func _text(value: String, x: float, y: float, width: float, size: int, color: Color, font := UiChrome.BOLD) -> void:
	while size > 12 and font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width:
		size -= 1
	banner.draw_string(font, Vector2(x, y), value, HORIZONTAL_ALIGNMENT_CENTER, width, size, color)


func _draw_banner() -> void:
	var sim: PlayerSim = player.get_sim()
	if sim == null or sim.trick_match == null:
		return
	var game := sim.trick_match
	var secs := ceili(game.ticks_left / 60.0)
	var clock_color := UiChrome.highlight if secs > 10 else Color("#ff749b")
	banner.draw_rect(Rect2(0, 0, WIDTH, 110), Color(UiChrome.ink, 0.95))
	banner.draw_rect(Rect2(0, 0, 136, 110), UiChrome.panel)
	banner.draw_rect(Rect2(WIDTH - 136, 0, 136, 110), UiChrome.accent if _flash else UiChrome.panel)
	_text("TRICK MATCH", 4, 27, 128, 16, PAPER)
	_text("1:00" if secs == 60 else "0:%02d" % secs, 0, 87, 136, 47, clock_color, DISPLAY)
	_text("MATCHED", WIDTH - 136, 27, 136, 16, UiChrome.ink if _flash else PAPER)
	_text(str(game.cleared), WIDTH - 136, 76 if game.pending else 87, 136, 40 if game.pending else 47,
			UiChrome.ink if _flash else UiChrome.accent, DISPLAY)
	if game.pending:
		_text("Land for +%d" % game.pending, WIDTH - 132, 99, 128, 16, UiChrome.ink if _flash else UiChrome.highlight)
	var steps := game.prompt().split(TrickMatch.LINK)
	var label := steps[game.step]
	if steps.size() > 1:
		label = "%d/%d   %s" % [game.step + 1, steps.size(), label]
		_text(game.prompt(), 148, 24, 572, 17, UiChrome.accent)
	_text(label.to_upper(), 148, 65 if steps.size() > 1 else 56, 572, 34 if steps.size() > 1 else 40, PAPER, DISPLAY)
	_text(hint, 148, 96 if steps.size() > 1 else 90, 572, 22, UiChrome.highlight)
	banner.draw_rect(Rect2(0, 110, WIDTH, 5), UiChrome.panel)
	banner.draw_rect(Rect2(0, 110, WIDTH * game.ticks_left / TrickMatch.DURATION, 5), clock_color)
	banner.draw_rect(Rect2(0, 115, WIDTH, 33), Color(UiChrome.ink, 0.89))
	_text("NEXT", 0, 138, 86, 16, UiChrome.accent)
	_text(game.prompt(1), 86, 138, 374, 18, PAPER)
	banner.draw_line(Vector2(472, 123), Vector2(472, 140), PINK, 3)
	_text(game.prompt(2), 484, 138, 372, 18, Color("#c9c6e2"))


func _finish(sim: PlayerSim) -> void:
	set_physics_process(false)
	banner.hide()
	touch.hide()
	touch.process_mode = Node.PROCESS_MODE_DISABLED
	layer = 115
	process_mode = Node.PROCESS_MODE_ALWAYS
	var count := sim.trick_match.cleared
	var record := GameSession.progress.finish_match(sim.model.name, count)
	var dim := ColorRect.new()
	dim.color = Color(UiChrome.ink, 0.88)
	add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_results = VBoxContainer.new()
	_results.add_theme_constant_override("separation", 14)
	add_child(_results)
	_result_label("TRICK MATCH    /    " + sim.model.name.to_upper(), 26, PAPER)
	_result_label("%d MATCHED" % count, 74, UiChrome.accent, DISPLAY)
	var best := GameSession.progress.match_best(sim.model.name)
	_result_label("NEW PARK BEST" if record else "PARK BEST   %d" % best, 26, UiChrome.highlight)
	_result_label("Score   %d     /     Best combo   %d" % [sim.tricks.score, sim.tricks.best_combo], 23, PAPER)
	var retry := Button.new()
	var home := Button.new()
	for button in [retry, home]:
		UiChrome.apply_menu_button(button, 28, Vector2(540, 94))
		_results.add_child(button)
	retry.text = "Play again"
	home.text = "Main menu"
	retry.pressed.connect(GameSession.play_level.bind(GameSession.pending_level_path, true))
	home.pressed.connect(GameSession.return_to_menu)
	get_viewport().size_changed.connect(_place_results)
	_place_results()
	retry.grab_focus()
	get_tree().paused = true


func _result_label(value: String, size: int, color: Color, font := UiChrome.BOLD) -> void:
	var label := Label.new()
	label.text = value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	_results.add_child(label)


func _place_results() -> void:
	var safe := UiChrome.safe_area(get_viewport()).grow(-20)
	_results.reset_size()
	var fit := minf(1.0, minf(safe.size.x / _results.size.x, safe.size.y / _results.size.y))
	_results.scale = Vector2.ONE * fit
	_results.position = safe.get_center() - _results.size * fit / 2


func _unhandled_input(event: InputEvent) -> void:
	if _results != null and (event.is_action_pressed("menu_back") or event.is_action_pressed("ui_cancel")):
		get_viewport().set_input_as_handled()
		GameSession.return_to_menu()

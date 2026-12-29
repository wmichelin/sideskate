class_name GameNotices
extends Control
## Local notices. Read the bundled licenses only when a player opens their tab.

signal closed

const POLICY_URL := "https://slashfm-daily-ranks.slashfm-skating.workers.dev/privacy"
const TABS := ["Privacy", "Credits", "Fonts", "Libraries"]
const PRIVACY := {
	"On this device": "The game saves your skater, boards, settings, records and replays here. You can play offline. Daily Spot rankings and play stats are separate choices.",
	"Play stats · Off by default": "On iOS and Web, choose Sure! at launch or Share stats in Settings → Play stats to help tune the game. GameAnalytics receives a random ID, session times, platform and build, modes, results, retries, trick timing, tutorial progress and saved board choices through Cloudflare. Stats exclude names, scores and replays. The network connection can give a rough region, which may be the relay’s location.",
	"Stop sharing": "Choose Turn off to stop sending stats and clear your stats ID and queue. Previous data can remain for up to a year. For access or deletion, save your stats ID first and use private TestFlight feedback or contact privacy@gameanalytics.com with the game and studio name slashFM skateboarding.",
	"View rankings": "Choose View rankings to connect. Cloudflare uses your IP address to limit requests. After your first post, the game sends a different player code per date. Close rankings to stop these requests.",
	"Sharing a score": "Post best asks before sending your score and replay inputs. Scores use generated names. The leaderboard keeps daily IDs, scores and post times for 90 days and only the leading replay.",
	"Remove a score": "On this device, choose the date, View rankings and Remove. Your local best stays. Remove posts before clearing app data. Backup copies may last up to 30 more days.",
}

var _tabs: Array[Button] = []
var _body := RichTextLabel.new()


func _ready() -> void:
	size = Vector2(1280, 720)
	var row := HBoxContainer.new()
	row.position = Vector2(60, 24)
	row.add_theme_constant_override("separation", 14)
	add_child(row)
	var group := ButtonGroup.new()
	for tab in TABS:
		var button := _button(row, tab)
		button.add_theme_stylebox_override("pressed", UiChrome.button_style(UiChrome.accent, UiChrome.accent))
		button.toggle_mode = true
		button.button_group = group
		button.pressed.connect(_select.bind(tab))
		_tabs.append(button)
	var policy := _button(row, "Web policy ↗")
	policy.accessibility_description = "Open the privacy policy in your browser"
	policy.pressed.connect(_open_policy)
	_button(row, "Back").pressed.connect(closed.emit)

	# Let the text view render just the visible lines of the long engine notices.
	_body.position = Vector2(60, 145)
	_body.size = Vector2(1160, 555)
	_body.gui_input.connect(_scroll_touch)
	_body.add_theme_font_override("normal_font", preload("res://assets/fonts/DejaVuSans.ttf"))
	_body.add_theme_color_override("default_color", Color("#fff9f6"))
	add_child(_body)
	_tabs[0].button_pressed = true
	_select(TABS[0])
	_tabs[0].grab_focus()


func _button(row: HBoxContainer, caption: String) -> Button:
	var button := Button.new()
	button.text = caption
	UiChrome.apply_menu_button(button, 26, Vector2(178, 88))
	row.add_child(button)
	return button


func _open_policy() -> void:
	if OS.shell_open(POLICY_URL) != OK:
		_tabs[0].button_pressed = true
		_select(TABS[0])
		_body.get_v_scroll_bar().set_deferred("value", _body.get_v_scroll_bar().max_value)


func _draw() -> void:
	draw_line(Vector2(60, 126), Vector2(1220, 126), Color("#49406f"), 2)


func _section(heading: String, body: String) -> void:
	if _body.get_paragraph_count() > 1:
		_body.add_text("\n\n")
	_body.push_font(UiChrome.BOLD)
	_body.push_color(UiChrome.accent)
	_body.add_text(heading + "\n")
	_body.pop()
	_body.pop()
	_body.add_text(body)


func _select(tab: String) -> void:
	_body.clear()
	_body.add_theme_font_size_override("normal_font_size", 24)
	match tab:
		"Privacy":
			for topic in PRIVACY:
				_section(topic, PRIVACY[topic])
			_section("Privacy policy", POLICY_URL)
		"Credits":
			_section("slashFM skateboarding", "Music   /   “Concrete Sunset”\nType   /   Anton and DejaVu Sans")
			_section("Godot Engine   /   MIT License", Engine.get_license_text())
		"Fonts":
			_section("Anton", FileAccess.get_file_as_string("res://assets/street/OFL.txt"))
			_section("DejaVu Sans", FileAccess.get_file_as_string("res://assets/fonts/LICENSE-DejaVu.txt"))
		"Libraries":
			for component in Engine.get_copyright_info():
				var details := PackedStringArray()
				for part in component.parts:
					if "*" not in part.files:
						details.append(", ".join(part.files))
					for owner in part.copyright:
						details.append("© " + owner)
					details.append("License   /   " + part.license)
				_section(component.name, "\n".join(details))
			var licenses := Engine.get_license_info()
			for code in licenses:
				_section(code, licenses[code])
	_body.get_v_scroll_bar().value = 0


func _scroll_touch(event: InputEvent) -> void:
	if event is InputEventScreenDrag:
		_body.get_v_scroll_bar().value -= event.relative.y
		_body.accept_event()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var bar := _body.get_v_scroll_bar()
	var step := int(event.is_action_pressed("ui_down", true)) - int(event.is_action_pressed("ui_up", true))
	if step:
		bar.value += step * 118
	elif event.is_action_pressed("ui_page_down", true):
		bar.value += _body.size.y - 66
	elif event.is_action_pressed("ui_page_up", true):
		bar.value -= _body.size.y - 66
	elif event.is_action_pressed("ui_home"):
		bar.value = 0
	elif event.is_action_pressed("ui_end"):
		bar.value = bar.max_value
	else:
		return
	get_viewport().set_input_as_handled()

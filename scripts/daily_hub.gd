class_name DailyHub
extends Control
## One calendar, one best bank per day. Only confirming Post best shares a run.

signal closed

const DISPLAY := preload("res://assets/street/Anton-Regular.ttf")
const PINK := Color("#ff388a")
const MUTED := Color("#c2bcea")
const MEDALS := [Color("#ffae76"), Color("#c5dbff"), UiChrome.highlight]
const MONTHS := ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
const PREVIEW := Rect2(52, 139, 686, 250)

# Only a direct return from a run can continue this visit to the rankings.
static var _ranked_return_day := -1

var _day := -1
var _today := -1
var _second := int(Time.get_unix_time_from_system())
var _spot: Dictionary
var _record: Dictionary
var _board: Dictionary = {}
var _loading := false
var _online := false
var _review_removal := false
var _removing := false
var _removed := false
var _browse := Control.new()
var _review := Control.new()
var _cancel := Button.new()
var _publish := Button.new()
var _preview := DailyPreview.new()
var _previous := Button.new()
var _next := Button.new()
var _today_button := Button.new()
var _skate := Button.new()
var _mine := Button.new()
var _leader := Button.new()
var _post := Button.new()
var _rankings := Button.new()
var _refresh := Button.new()
var _disconnect := Button.new()
var _remove := Button.new()


func _ready() -> void:
	size = Vector2(1280, 720)
	_today = DailySpots.day_now()
	for page in [_browse, _review]:
		page.size = size
		add_child(page)
	_review.hide()
	_preview.position = PREVIEW.position
	_preview.size = PREVIEW.size
	_browse.add_child(_preview)
	_preview.draw.connect(_draw_title)
	_button(_previous, "‹", Rect2(434, 30, 90, 82), _turn.bind(-1), 44)
	_button(_next, "›", Rect2(804, 30, 90, 82), _turn.bind(1), 44)
	_button(_today_button, "Today", Rect2(910, 30, 142, 82), _go_today)
	_button(Button.new(), "Back", Rect2(1068, 30, 160, 82), closed.emit)
	_button(_skate, "SKATE", Rect2(52, 532, 402, 86), _play, 37)
	_skate.add_theme_font_override("font", DISPLAY)
	_button(_mine, "Watch mine", Rect2(470, 532, 268, 86), _watch_mine)
	_button(_rankings, "View rankings", Rect2(772, 532, 456, 86), _set_online.bind(true), 27)
	_button(_refresh, "Refresh", Rect2(958, 149, 130, 79), _fetch, 20)
	_button(_disconnect, "Close", Rect2(1099, 149, 116, 79), _set_online.bind(false), 20)
	_button(_remove, "Remove", Rect2(1070, 426, 145, 80), _open_review.bind(true), 20)
	_button(_leader, "Watch #1", Rect2(772, 532, 220, 86), _watch_leader)
	_button(_post, "Post best", Rect2(1008, 532, 220, 86), _open_review.bind(false))
	# A second tap in the original location must never confirm a public post.
	_button(_cancel, "Cancel", Rect2(228, 422, 388, 94), _close_review, 28, _review)
	_button(_publish, "Post score", Rect2(664, 422, 388, 94), _submit, 28, _review)
	GameSession.daily_ranks.updated.connect(_updated)
	closed.connect(_leave_rankings)
	var entry: int = GameSession.daily_return_day
	_online = entry >= 0 and entry == _ranked_return_day and GameSession.can_play_daily(entry)
	_ranked_return_day = -1
	GameSession.daily_return_day = -1
	_select(entry if entry > _today - 90 and entry <= _today else _today)
	_skate.grab_focus()


func _button(button: Button, title: String, rect: Rect2, action: Callable,
		font_size := 25, page := _browse) -> void:
	UiChrome.apply_menu_button(button, font_size, rect.size)
	button.add_theme_stylebox_override("disabled", UiChrome.button_style(Color("#211c40"), Color("#38305a")))
	# Disabled actions can retain controller focus on the yellow tile.
	button.add_theme_color_override("font_disabled_color", Color("#978eb6"))
	button.focus_entered.connect(button.add_theme_color_override.bind("font_disabled_color", UiChrome.ink))
	button.focus_exited.connect(button.add_theme_color_override.bind("font_disabled_color", Color("#978eb6")))
	button.position = rect.position
	button.size = rect.size
	button.text = title
	button.pressed.connect(action)
	page.add_child(button)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or GameSession._loading.visible:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu_back"):
		get_viewport().set_input_as_handled()
		if _review.visible:
			_close_review()
		else:
			closed.emit()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED] \
			and is_node_ready() and _review.is_visible_in_tree():
		_close_review()


func _process(_delta: float) -> void:
	var now := int(Time.get_unix_time_from_system())
	if now == _second:
		return
	_second = now
	var today := DailySpots.day_now()
	if today != _today:
		var follow := _day == _today or _day <= today - 90 or _day > today
		_today = today
		_select(today if follow else _day)
	queue_redraw()


func _turn(step: int) -> void:
	_select(clampi(_day + step, _today - 89, _today))


func _go_today() -> void:
	_select(_today)


func _select(day: int) -> void:
	if _review.visible:
		_close_review()
	_day = day
	_spot = DailySpots.for_day(day)
	_record = GameSession.daily_progress.record(day)
	_previous.disabled = day == _today - 89
	_next.disabled = day == _today
	_today_button.disabled = day == _today
	_skate.text = "SKATE    /    20s" if day == _today else "PRACTICE    /    20s"
	_mine.disabled = not DailyRun.valid_replay(_record.replay, day, _record.score)
	_preview.show_spot(_spot)
	_preview.queue_redraw()
	_fetch()


func _leave_rankings() -> void:
	_online = false
	GameSession.daily_ranks.cancel_reads()


func _set_online(enabled: bool) -> void:
	if _online == enabled or not _browse.is_visible_in_tree() or GameSession._loading.visible:
		return
	_online = enabled
	_fetch()
	if enabled:
		_refresh.grab_focus()
	else:
		_rankings.grab_focus()


func _fetch() -> void:
	if _review.visible:
		_close_review()
	GameSession.daily_ranks.cancel_reads()
	_board = {}
	_removed = false
	_removing = false
	_loading = _online
	_actions()
	if _loading:
		GameSession.daily_ranks.fetch(_day)


func _updated(day: int, data: Dictionary) -> void:
	if not _online or day != _day or not is_visible_in_tree():
		return
	if _review.visible:
		_close_review()
	_board = data
	_removed = _removing and data.get("can_remove", false) and data.rank == 0 and data.error == ""
	if _removing and not _removed:
		_board = DailyRanks._error("Removal not confirmed")
	_removing = false
	_loading = false
	_actions()


func _actions() -> void:
	var top: Array = _board.get("top", [])
	_rankings.visible = not _online
	for button in [_refresh, _disconnect, _leader, _post]:
		button.visible = _online
	_refresh.disabled = _loading
	_leader.disabled = _loading or top.is_empty() or not DailyRun.valid_replay(_board.replay, _day, top[0].score)
	var refocus := _remove.has_focus()
	_remove.visible = _online and _board.get("can_remove", false) and _board.get("rank", 0) > 0
	_remove.disabled = not _remove.visible or _loading
	_remove.text = "Waiting…" if _removing else "Remove"
	if refocus and not _remove.visible and _online:
		_refresh.grab_focus()
	var posted: bool = _board.get("rank", 0) > 0 and _board.score >= _record.score
	# The previous winner may have withdrawn. Offering a fresh confirmation
	# lets today's promoted leader share their missing replay if they want.
	var restore: bool = posted and _board.rank == 1 and _board.replay.is_empty() \
			and _board.score == _record.score and not _mine.disabled and _day == _today
	_post.text = "Posted" if posted else "Post best"
	if restore:
		_post.text = "Post replay"
	_post.disabled = not _online or _loading or _mine.disabled or (posted and not restore) \
			or _day != _today or _day < DailySpots.START_DAY or _board.get("error", "") != ""
	queue_redraw()


## Freeze the scores fetched for this date. The player's rank is one-based.
func _rivals() -> Array:
	var rows: Array = _board.get("top", []).duplicate(true)
	var mine := int(_board.get("rank", 0)) - 1
	if mine >= 0 and mine < rows.size():
		rows.remove_at(mine)
	return rows


func _play(replay := "", score := 0) -> void:
	if not _browse.is_visible_in_tree() or GameSession._loading.visible or not GameSession.can_play_daily(_day):
		return
	_ranked_return_day = _day if _online else -1
	GameSession.daily_ranks.cancel_reads()
	GameSession.play_daily(_day, replay, score, _rivals())


func _watch_mine() -> void:
	_play(_record.replay, _record.score)


func _watch_leader() -> void:
	if not _leader.disabled:
		_play(_board.replay, _board.top[0].score)


func _can_change(removal: bool) -> bool:
	# Input can arrive before the UTC countdown updates. Never apply a
	# confirmation to a different day or a newly banked line.
	if not _online or _loading or GameSession._loading.visible or _today != DailySpots.day_now():
		return false
	if removal:
		return not _remove.disabled and GameSession.can_play_daily(_day)
	return not _post.disabled and _record == GameSession.daily_progress.record(_day)


func _open_review(removal: bool) -> void:
	if not _browse.is_visible_in_tree() or not _can_change(removal):
		return
	_review_removal = removal
	_publish.text = "Remove score" if removal else "Post score"
	_browse.hide()
	_review.show()
	_cancel.grab_focus()
	queue_redraw()


func _close_review() -> void:
	_review.hide()
	_browse.show()
	# Preserve focus during a write so a second Accept cannot start a run.
	if _review_removal:
		_remove.grab_focus()
	else:
		_post.grab_focus()
	queue_redraw()


func _submit() -> void:
	if not _review.is_visible_in_tree():
		return
	_close_review()
	if not _can_change(_review_removal):
		return
	_loading = true
	_removed = false
	_removing = _review_removal
	_actions()
	if _removing:
		GameSession.daily_ranks.remove(_day)
	else:
		_post.text = "Posting…"
		GameSession.daily_ranks.submit(_day, _record.score, _record.replay)


func _text(value: String, x: int, y: int, width: int, font_size: int, color := Color.WHITE,
		align := HORIZONTAL_ALIGNMENT_LEFT, font := UiChrome.BOLD) -> void:
	var measured := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	if measured > width:
		font_size = floori(font_size * width / measured)
	draw_string(font, Vector2(x, y), value, align, width, font_size, color)


func _draw() -> void:
	var view := (get_global_transform().affine_inverse() * get_viewport_rect()).grow(2)
	draw_rect(view, UiChrome.ink)
	for x in range(int(view.position.x), int(view.end.x + view.size.y), 44):
		draw_line(Vector2(x, view.position.y), Vector2(x - view.size.y * 0.48, view.end.y), Color("#1a163b"), 2)
	if _review.visible:
		_draw_review()
		return
	for i in 3:
		var at := Vector2(69 + 22 * i, 41)
		draw_line(at, at + Vector2(-20, 59), [PINK, UiChrome.highlight, UiChrome.accent][i], 14, true)
	_text("DAILY SPOT", 138, 98, 275, 62, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, DISPLAY)
	var left := 86400 - _second % 86400
	var today := _day == _today
	_text(("TODAY   /   " if today else "") + _stamp(), 530, 64, 268, 25, UiChrome.accent, HORIZONTAL_ALIGNMENT_CENTER)
	var countdown := "Next in %02dh %02dm %02ds" % [left / 3600, left / 60 % 60, left % 60]
	_text(countdown if today else "Practice only", 530, 94, 268, 19, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	draw_rect(Rect2(52, 134, 686, 5), _spot.color)
	draw_rect(Rect2(52, 389, 686, 55), UiChrome.panel)
	_text(_spot.hint, 68, 424, 654, 23)
	_text("YOUR BEST", 54, 472, 154, 17, MUTED)
	_text(str(_record.score) if _record.score else "—", 54, 510, 154, 32, UiChrome.accent)
	for i in 3:
		var x := 225 + 176 * i
		var earned: bool = _record.score >= _spot.medals[i]
		draw_circle(Vector2(x, 481), 13, MEDALS[i], earned, -1 if earned else 3, true)
		if earned:
			_text("✓", x - 10, 488, 20, 19, UiChrome.ink, HORIZONTAL_ALIGNMENT_CENTER)
		_text(ParkGoals.MEDALS[i].to_upper(), x + 24, 472, 114, 17, MEDALS[i])
		_text(str(_spot.medals[i]), x + 24, 509, 114, 29)
	_draw_board()
	_draw_streak()


func _stamp() -> String:
	var date := Time.get_datetime_dict_from_unix_time(_day * 86400)
	return "%s %d" % [MONTHS[date.month - 1], date.day]


func _draw_review() -> void:
	draw_rect(Rect2(128, 64, 1024, 592), UiChrome.panel)
	draw_rect(Rect2(128, 64, 1024, 7), PINK if _review_removal else _spot.color)
	for i in 3:
		var at := Vector2(194 + 19 * i, 104)
		draw_line(at, at + Vector2(-20, 58), [PINK, UiChrome.highlight, UiChrome.accent][i], 12, true)
	var title := "REMOVE SCORE?" if _review_removal else "POST THIS LINE?"
	var score: int = _board.score if _review_removal else _record.score
	_text(title, 258, 164, 480, 64, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, DISPLAY)
	_text(_spot.name.to_upper(), 748, 119, 334, 24, MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	_text("%d PTS" % score, 748, 168, 334, 43, UiChrome.highlight, HORIZONTAL_ALIGNMENT_RIGHT, DISPLAY)
	draw_line(Vector2(176, 196), Vector2(1104, 196), Color("#504575"), 2)
	if _review_removal:
		_text("Take %s off the %s rankings." % [_board.name, _stamp()], 185, 241, 910, 28)
		_text("If your replay is public, it comes down too.", 185, 280, 910, 28)
		_text("Your best, replay and streak stay on this device.", 185, 341, 910, 28, UiChrome.accent)
		var repost := "You can post again until midnight UTC." if _day == _today \
				else "This spot is closed. You can’t post here again."
		_text(repost, 185, 380, 910, 28, UiChrome.accent)
		_text("Only this date is affected.", 176, 597, 928, 24, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
		return
	_text("Posting sends your score, replay inputs and a daily ID.", 185, 241, 910, 28)
	_text("We keep your score, post time and ID for up to 90 days.", 185, 280, 910, 28)
	_text("Top 10 scores are public under generated names.", 185, 341, 910, 28, UiChrome.accent)
	_text("Only the #1 replay stays online. Anyone can watch it.", 185, 380, 910, 28, UiChrome.accent)
	_text("Canceling keeps your local best and streak.", 176, 597, 928, 24, MUTED, HORIZONTAL_ALIGNMENT_CENTER)


func _draw_title() -> void:
	var title: String = _spot.name.to_upper()
	var w := DISPLAY.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 43).x + 38
	_preview.draw_set_transform(Vector2(-1, 24), -0.036)
	_preview.draw_colored_polygon(PackedVector2Array([Vector2.ZERO, Vector2(w + 18, 0),
			Vector2(w, 65), Vector2(0, 65)]), Color(UiChrome.ink, 0.94))
	_preview.draw_string(DISPLAY, Vector2(17, 50), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 43)
	_preview.draw_set_transform_matrix(Transform2D.IDENTITY)


func _draw_board() -> void:
	draw_rect(Rect2(772, 139, 456, 375), UiChrome.panel)
	draw_rect(Rect2(772, 134, 456, 5), PINK)
	if not _online:
		_text("CHASE A SCORE", 798, 210, 338, 49, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, DISPLAY)
		for i in 3:
			var at := Vector2(1146 + 18 * i, 161)
			draw_line(at, at + Vector2(-17, 50), [PINK, UiChrome.highlight, UiChrome.accent][i], 10, true)
		_text("Find a rival and watch the top line.", 798, 266, 404, 23, UiChrome.accent)
		_text("You choose when to post.", 798, 302, 404, 23)
		draw_line(Vector2(798, 332), Vector2(1202, 332), Color("#504575"), 2)
		_text("We use your IP to limit requests.", 798, 371, 404, 22, MUTED)
		_text("After your first post, a daily ID", 798, 403, 404, 22, MUTED)
		_text("finds your score for each spot.", 798, 435, 404, 22, MUTED)
		_text("Close rankings to go offline.", 798, 484, 404, 21)
		return
	_text("RANKINGS", 791, 204, 155, 36, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, DISPLAY)
	var top: Array = _board.get("top", [])
	if top.is_empty():
		var line := "Be the first to post a line!" if _day == _today else "No scores for this date"
		if _loading:
			line = "Loading scores…"
		elif _day < DailySpots.START_DAY:
			line = "Practice this spot"
		elif _board.get("error", "") != "":
			line = "Rankings unavailable"
		_text(line, 792, 313, 416, 24, UiChrome.accent, HORIZONTAL_ALIGNMENT_CENTER)
		_text("Best combo wins. Unlimited tries.", 792, 351, 416, 20, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	else:
		for i in mini(5, top.size()):
			var y := 257 + 36 * i
			var color := UiChrome.highlight if i == 0 else Color.WHITE
			_text("#%d" % (i + 1), 793, y, 48, 20, color)
			_text(top[i].name, 847, y, 221, 20, color)
			_text(str(top[i].score), 1070, y, 136, 23, color, HORIZONTAL_ALIGNMENT_RIGHT)
	draw_line(Vector2(793, 418), Vector2(1207, 418), Color("#504575"), 2)
	var message := "Posting is optional."
	var detail := "Review your score before sharing."
	if _board.get("error", "") != "":
		message = _board.error
		detail = "Refresh to check your score."
	elif _removed:
		message = "Score removed from rankings."
		detail = "Your local records are unchanged."
	elif _board.get("rank", 0) > 0:
		message = "#%d    %s" % [_board.rank, _board.name]
		detail = "%d pts posted" % _board.score
	elif _day != _today:
		message = "Rankings are closed."
		detail = "Practice scores stay on this device."
	var width := 266 if _remove.visible else 422
	_text(message, 789, 459, width, 19, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_text(detail, 789, 489, width, 19, MUTED, HORIZONTAL_ALIGNMENT_CENTER)


func _draw_streak() -> void:
	var progress := GameSession.daily_progress
	draw_line(Vector2(52, 644), Vector2(1228, 644), Color("#504575"), 2)
	if progress.save_failed:
		_text("Couldn’t save to this device. Your best is available for this session.", 52, 689, 1176, 23, UiChrome.highlight)
		return
	_text("%d DAY STREAK" % progress.streak(_today), 52, 690, 207, 29, UiChrome.accent, HORIZONTAL_ALIGNMENT_LEFT, DISPLAY)
	var instruction := "Equip in My Skater" if progress.last_day == _today else "Land a combo today"
	_text(instruction, 246, 685, 237, 19, MUTED)
	var rewards := ["Mint deck", "Pink shirt", "Gold hat"]
	var days := [DailyProgress.DECK_DAY, DailyProgress.TEE_DAY, DailyProgress.HAT_DAY]
	for i in 3:
		var earned: bool = progress.longest >= days[i]
		var color: Color = [UiChrome.accent, PINK, UiChrome.highlight][i] if earned else MUTED
		_text(("✓  " if earned else "Day ") + str(days[i]) + "   " + rewards[i], 518 + i * 244, 686, 220, 21, color)

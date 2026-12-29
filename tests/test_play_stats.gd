extends RefCounted


class LocalStats extends PlayStats:
	var requests: Array = []
	var _count := 0
	var version_reads := 0
	var ios_version := 18

	func _platform_version() -> int:
		version_reads += 1
		return 2 if _platform == "webgl" else ios_version

	func _send(method: HTTPClient.Method, body: String, count := 0) -> void:
		requests.append({"method": method, "body": body})
		_http = HTTPRequest.new()
		add_child(_http)
		_count = count

	func respond(code: int, body := "") -> void:
		_finished(HTTPRequest.RESULT_SUCCESS, code, PackedStringArray(), body.to_utf8_buffer(), _http, _count)

	func opt_in() -> void:
		request_sharing()
		respond(200, '{"ready":true}')

	func sent() -> Dictionary:
		return JSON.parse_string(requests.back().body)

	func flush_now() -> void:
		_next_send = 0
		_flush()


func cases() -> Array:
	return ["explicit_consent", "forget_and_renew", "broken_storage", "bounded_queue", "offline_resume", "foreground", "web_close", "interruption", "settings_flow", "changed_notice",
			"revoked_in_another_tab", "cancel_on_background", "late_start", "failed_resume",
			"launch_keep_off", "launch_share", "session_metadata", "launch_cancel", "launch_storage_failure", "keyboard_choice", "controller_on_phone", "existing_installs"]


func run() -> bool:
	for method in cases():
		if not call(method):
			return false
	return true


func _client(path := "", platform := "webgl") -> LocalStats:
	var client := LocalStats.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(client)
	client._configure("user://test_stats_%d.json" % Time.get_ticks_usec() if path == "" else path,
			platform)
	return client


func _open_home(client: LocalStats):
	GameSession.stats = client
	var home := (load(GameSession.MENU_SCENE) as PackedScene).instantiate()
	(Engine.get_main_loop() as SceneTree).root.add_child(home)
	return home


func session_metadata() -> bool:
	var client := _client("", "ios")
	var ok := client.take_launch_prompt() and client.version_reads == 0
	client.record("Run:Start:Tutorial")
	ok = ok and client.requests.is_empty() and client.version_reads == 0
	client.ios_version = 0
	client.request_sharing(true)
	ok = ok and client.version_reads == 1 and client.requests.is_empty() and not client.enabled
	ok = ok and client._consent().is_empty() and client.player_id().is_empty()
	client.ios_version = 18
	client.request_sharing(true)
	ok = ok and client.enabled and client.version_reads == 2 and client.sent().os == 18
	client.turn_off()
	client.record("Run:Start:Tutorial")
	ok = ok and client.version_reads == 2 and client.requests.size() == 1
	client._store.remove(PlayStatsStore.PROMPT)
	client.free()
	return ok


func launch_keep_off() -> bool:
	var original := GameSession.stats
	var client := _client("", "ios")
	var home = _open_home(client)
	var audio: AudioControls = home._audio
	var panel := audio._stats_panel
	var ok: bool = panel != null and panel.on_launch and audio.is_open() and not home._stage.visible
	ok = ok and panel._back.text == "No thanks" and panel._switch.text == "Sure!"
	ok = ok and panel._back.size == panel._switch.size and not client.enabled and client.requests.is_empty()
	if panel != null:
		panel._back.pressed.emit()
	client.record("Run:Start:Tutorial")
	ok = ok and not audio.is_open() and home._stage.visible and not client.take_launch_prompt()
	ok = ok and not client.enabled and client.requests.is_empty() and client.player_id().is_empty()
	var path := client._path
	ok = ok and not FileAccess.file_exists(path) and not FileAccess.file_exists(path + ".clock")
	ok = ok and client._store.read(PlayStatsStore.PROMPT) == {"seen": true}
	home.free()
	client.free()
	client = _client(path, "ios")
	home = _open_home(client)
	ok = ok and home._stage.visible and not home._audio.is_open() and client.requests.is_empty() and client.version_reads == 0
	home.free()
	GameSession.stats = original
	client._store.remove(PlayStatsStore.PROMPT)
	client.free()
	return ok


func launch_share() -> bool:
	var original := GameSession.stats
	var client := _client()
	var home = _open_home(client)
	var audio: AudioControls = home._audio
	var panel := audio._stats_panel
	client.record("Board:KoiTide")
	var ok := panel != null and client.requests.is_empty()
	if panel != null:
		panel._switch.pressed.emit()
		panel._switch.pressed.emit() # A stale tap cannot revoke or duplicate the answer.
		ok = ok and not audio.is_open() and home._stage.visible and client.enabled
		ok = ok and client.requests.size() == 1 and client.requests[0].method == HTTPClient.METHOD_POST
		ok = ok and client.sent().events.size() == 1 and client.sent().events[0][0] == "user"
		var saved := client._consent()
		ok = ok and saved.player == client.player_id() and saved.shared_at > 0
		client.respond(503)
		ok = ok and client.enabled and client._pending == 1
	home.free()
	GameSession.stats = original
	var path := client._path
	var id := client.player_id()
	client.free()
	client = _client(path)
	ok = ok and client.enabled and client.player_id() == id and not client.take_launch_prompt()
	client.turn_off()
	client.free()
	client = _client(path)
	ok = ok and not client.take_launch_prompt() and not client.enabled and client.requests.is_empty()
	client._store.remove(PlayStatsStore.PROMPT)
	client.free()
	return ok


func launch_cancel() -> bool:
	var original := GameSession.stats
	var client := _client()
	var home = _open_home(client)
	var audio: AudioControls = home._audio
	var ok := audio._stats_panel != null
	if ok:
		# Using Back from anywhere on the prompt declines, even with Share focused.
		audio._stats_panel._switch.grab_focus()
		var escape := InputEventAction.new()
		escape.action = "menu_back"
		escape.pressed = true
		audio._unhandled_input(escape)
		ok = not client.enabled and not client.checking and client.requests.is_empty()
		ok = ok and not audio.is_open() and home._stage.visible and not client.take_launch_prompt()
	home.free()
	GameSession.stats = original
	client._store.remove(PlayStatsStore.PROMPT)
	client.free()
	return ok


func launch_storage_failure() -> bool:
	var original := GameSession.stats
	var client := _client()
	var home = _open_home(client)
	var panel: PlayStatsPanel = home._audio._stats_panel
	var ok := panel != null and DirAccess.make_dir_absolute(client._path + ".tmp") == OK
	if ok:
		panel._switch.pressed.emit()
		ok = not client.enabled and client.requests.is_empty() and client.player_id().is_empty()
		ok = ok and panel._notice.text.contains("off") and panel._back.text == "No thanks"
		panel._back.pressed.emit()
		ok = ok and home._stage.visible and not client.take_launch_prompt()
		DirAccess.remove_absolute(client._path + ".tmp")
	home.free()
	GameSession.stats = original
	client._store.remove(PlayStatsStore.PROMPT)
	client.free()
	return ok


func keyboard_choice() -> bool:
	var original := GameSession.stats
	var pad := GameSession._active_pad
	var client := _client()
	var home = _open_home(client)
	var panel: PlayStatsPanel = home._audio._stats_panel
	var ok := panel != null and panel._back.has_focus(true)
	for key in [KEY_LEFT, KEY_RIGHT, KEY_ENTER]:
		for down in [true, false]:
			var event := InputEventKey.new()
			event.keycode = key
			event.pressed = down
			home.get_viewport().push_input(event, true)
		if key == KEY_LEFT:
			ok = ok and panel._switch.has_focus(true)
		elif key == KEY_RIGHT:
			ok = ok and panel._back.has_focus(true)
	ok = ok and home._stage.visible and not client.enabled and client.requests.is_empty()
	home.free()
	GameSession.stats = original
	GameSession._active_pad = pad
	client._store.remove(PlayStatsStore.PROMPT)
	client.free()
	return ok


func controller_on_phone() -> bool:
	var original := GameSession.stats
	var mobile: Variant = PlatformCaps.mobile_os_override
	var pad := GameSession._active_pad
	PlatformCaps.mobile_os_override = true
	GameSession._active_pad = -1
	var client := _client("", "ios")
	var home = _open_home(client)
	var panel: PlayStatsPanel = home._audio._stats_panel
	var ok := panel != null and panel._back.has_focus() and not panel._back.has_focus(true)
	for button in [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_A]:
		for down in [true, false]:
			var event := InputEventJoypadButton.new()
			event.button_index = button
			event.pressed = down
			home.get_viewport().push_input(event, true)
		if button == JOY_BUTTON_DPAD_UP:
			ok = ok and panel._privacy.has_focus(true)
		elif button == JOY_BUTTON_DPAD_DOWN:
			ok = ok and panel._back.has_focus(true)
		elif button == JOY_BUTTON_DPAD_LEFT:
			ok = ok and panel._switch.has_focus(true) and client.requests.is_empty()
	ok = ok and client.enabled and client.requests.size() == 1 and home._stage.visible
	client.turn_off()
	home.free()
	GameSession.stats = original
	GameSession._active_pad = pad
	PlatformCaps.mobile_os_override = mobile
	client._store.remove(PlayStatsStore.PROMPT)
	client.free()
	return ok


func existing_installs() -> bool:
	var ok := not GameSession.stats.take_launch_prompt()
	# Previous releases retained only valid opt-ins. Both a new player and
	# someone who turned stats off have no record at upgrade.
	var client := _client()
	client.opt_in()
	var path := client._path
	var id := client.player_id()
	client.free()
	client = _client(path)
	ok = ok and client.enabled and client.player_id() == id and not client.take_launch_prompt()
	client.turn_off()
	client.free()
	client = _client(path)
	ok = ok and not client.take_launch_prompt() and client.requests.is_empty()
	client._store.remove(PlayStatsStore.PROMPT)
	client.free()
	client = _client(path)
	ok = ok and client.take_launch_prompt() and client.requests.is_empty()
	client.free() # Relaunch without answering.
	client = _client(path)
	ok = ok and not client.take_launch_prompt() and not client.enabled and client.requests.is_empty()
	client._store.remove(PlayStatsStore.PROMPT)
	client.free()
	ok = ok and ProfileFile.replace_text(path, '{"share":false}') == OK
	client = _client(path)
	ok = ok and not client.take_launch_prompt() and not client.enabled and client.requests.is_empty()
	client.turn_off()
	client._store.remove(PlayStatsStore.PROMPT)
	client.free()
	var missing := _client(path + "/missing.json")
	ok = ok and not missing.take_launch_prompt() and not missing.enabled and missing.requests.is_empty()
	missing.free()
	return ok


func explicit_consent() -> bool:
	var client := _client()
	client.record("Run:Start:Tutorial")
	client.flush_now()
	var ok := not GameSession.stats.supported and client.requests.is_empty() and not client.enabled
	client.request_sharing()
	client.request_sharing()
	ok = ok and client.checking and not client.enabled and client.requests == [{"method": HTTPClient.METHOD_GET, "body": ""}]
	var late := client._http
	client.cancel_check()
	client.request_sharing()
	client._finished(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), '{"ready":true}'.to_utf8_buffer(), late, 0)
	ok = ok and client.checking and not client.enabled
	client.respond(503)
	ok = ok and not client.message.is_empty()
	for reply in ['{"ready":false}', '{"ready":"yes"}', '[]', 'offline']:
		client.request_sharing()
		client.respond(200, reply)
		ok = ok and client.player_id().is_empty() and not client.checking and not client.enabled
	ok = ok and not FileAccess.file_exists(client._path)
	client.free()
	return ok


func forget_and_renew() -> bool:
	var client := _client()
	client.opt_in()
	var start := client.sent()
	var ok: bool = client.enabled and not client.checking and start.player == client.player_id()
	ok = ok and PlayStats._valid_id(start.player) and PlayStats._valid_id(start.session) and start.player != start.session
	ok = ok and start.events.size() == 1 and start.events[0][0] == "user" and start.number == 1 and start.os == 2
	client.record("Board:KoiTide")
	client.respond(200, '{"accepted":true}')
	client.flush_now()
	ok = ok and client.sent().events[0][0] == "Board:KoiTide"
	ok = ok and not FileAccess.get_file_as_string(client._path).contains("KoiTide")
	var late := client._http
	client.turn_off()
	client.record("Tutorial:Ollie")
	client.flush_now()
	ok = ok and not client.enabled and client._queue.is_empty() and client._http == null
	ok = ok and not FileAccess.file_exists(client._path) and client.requests.size() == 3
	client.opt_in()
	client._finished(HTTPRequest.RESULT_SUCCESS, 204, PackedStringArray(), PackedByteArray(), late, 1)
	ok = ok and client._pending == 1 and client.sent().player != start.player and client.sent().number == 1
	client.turn_off()
	client.free()
	return ok


func broken_storage() -> bool:
	var path := "user://test_stats_%d.json" % Time.get_ticks_usec()
	var ok := true
	for broken in ["bad", "[]", '{"share":true,"player":"mail","number":1}',
			JSON.stringify({"share": 1, "player": PlayStats._new_id(), "number": 1}),
			JSON.stringify({"share": true, "player": PlayStats._new_id(), "number": -1})]:
		ok = ok and ProfileFile.replace_text(path, broken) == OK
		var client := _client(path)
		ok = ok and not client.enabled and client.requests.is_empty()
		client.free()
	DirAccess.remove_absolute(path)
	var missing := _client(path + "/missing.json")
	missing.opt_in()
	ok = ok and missing.requests.size() == 1 and not missing.enabled and not missing.message.is_empty()
	missing.free()
	return ok


func bounded_queue() -> bool:
	var client := _client()
	client.opt_in()
	client.respond(503)
	client._flush()
	var ok := client.requests.size() == 2 and client._retry_ms == 5000
	for i in 140:
		client.record("Run:Start:Tutorial")
	ok = ok and client._pending == PlayStats.MAX_EVENTS - 1
	client.flush_now()
	ok = ok and client.sent().events.size() == 24 and client.sent().events[0][0] == "user"
	client.respond(429)
	ok = ok and client._pending == PlayStats.MAX_EVENTS - 1 and client._retry_ms == 10000
	for i in 4:
		client.flush_now()
		ok = ok and client.sent().events.size() == (23 if i == 3 else 24)
		client.respond(200, '{"accepted":true}')
	ok = ok and client._pending == 0 and client._queue.is_empty() and client._retry_ms == 0
	client.record("FirstTrick:Tutorial", 7)
	client.flush_now()
	ok = ok and client.sent().events[0][2] == 7
	client.respond(422)
	ok = ok and client._pending == 0 and client._queue.is_empty()
	client.turn_off()
	client.free()
	return ok


func foreground() -> bool:
	var client := _client("", "ios")
	client.opt_in()
	var first := client.sent()
	client.respond(200, '{"accepted":true}')
	client._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	client._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	var end := client.sent()
	var ok: bool = first.os == 18 and end.session == first.session and end.events[0][0] == "session_end"
	client._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	client._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	client.respond(200, '{"accepted":true}')
	client.flush_now()
	var next := client.sent()
	ok = ok and first.player == next.player and first.session != next.session and next.number == 2
	ok = ok and next.events.size() == 1 and next.events[0][0] == "user"
	client.turn_off()
	client.free()
	return ok


func web_close() -> bool:
	var client := _client()
	client.request_sharing(true)
	var start := client.sent()
	client.respond(200, '{"accepted":true}')
	var path := client._path
	client._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	var ok: bool = client.sent().events[0][0] == "session_end" and client._http != null
	client.free() # The document closed before the response arrived.
	client = _client(path)
	var end := client.sent()
	ok = ok and end.session == start.session and end.events[0][0] == "session_end"
	client.respond(200, '{"accepted":true}')
	client._process(0.0)
	ok = ok and client.sent().number == 2 and client.sent().events[0][0] == "user"
	client.respond(200, '{"accepted":true}')
	client._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	var pending := client._http
	client.turn_off()
	client._finished(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), '{"accepted":true}'.to_utf8_buffer(), pending, 1)
	ok = ok and client._http == null and client._queue.is_empty()
	ok = ok and client._store.read(PlayStatsStore.CLOCK).is_empty()
	client.free()
	client = _client(path)
	ok = ok and client.requests.is_empty() and not client.enabled
	client.free()
	return ok


func interruption() -> bool:
	var client := _client()
	client.opt_in()
	var start := client.sent()
	client._active.start -= 12000
	client.respond(200, '{"accepted":true}')
	var path := client._path
	client.free()
	client = _client(path)
	var end := client.sent()
	var ok: bool = end.session == start.session and end.events[0][0] == "session_end" and end.events[0][2] >= 12
	client.respond(200, '{"accepted":true}')
	client.flush_now()
	ok = ok and client.sent().number == 2 and client.sent().player == start.player and client.sent().session != start.session
	client.respond(200, '{"accepted":true}')
	client._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	client.respond(200, '{"accepted":true}')
	client.free()
	client = _client(path)
	ok = ok and client.sent().number == 3 and client.sent().events[0][0] == "user"
	client.turn_off()
	client.free()
	return ok


func settings_flow() -> bool:
	var original := GameSession.stats
	var client := _client()
	GameSession.stats = client
	var controls := AudioControls.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(controls)
	controls.open_settings()
	controls._stats.pressed.emit()
	var panel := controls._stats_panel
	var ok := panel._back.has_focus() and not controls._panel.visible and client.requests.is_empty()
	panel._switch.pressed.emit()
	ok = ok and client.checking and panel._switch.disabled and panel._back.has_focus()
	panel._back.pressed.emit()
	ok = ok and not client.checking and controls._panel.visible and controls._stats.has_focus()
	controls._stats.pressed.emit()
	panel = controls._stats_panel
	panel._switch.pressed.emit()
	client.respond(200, '{"ready":true}')
	ok = ok and client.enabled and panel._id.text.contains(client.player_id()) and panel._copy.visible
	ok = ok and controls._stats.text.ends_with("On") and panel._switch.text == "Turn off"
	panel._switch.pressed.emit()
	ok = ok and not client.enabled and not panel._copy.visible and panel._id.text.is_empty()
	ok = ok and controls._stats.text.ends_with("Off") and controls._stats.has_focus()
	ok = ok and controls._stats_panel == null and panel._switch.disabled
	controls.close_settings()
	ok = ok and not controls.is_open() and not FileAccess.file_exists(client._path)
	controls.free()
	GameSession.stats = original
	client.free()
	return ok


func changed_notice() -> bool:
	var client := _client()
	client.opt_in()
	var path := client._path
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var ok: bool = saved.share and saved.shared_at > 0 and saved.notice == PlayStats.NOTICE_VERSION
	client.free()
	saved.notice -= 1
	ok = ok and ProfileFile.replace_text(path, JSON.stringify(saved)) == OK
	client = _client(path)
	ok = ok and not client.enabled and client.requests.is_empty()
	client.turn_off()
	client.free()
	return ok


func offline_resume() -> bool:
	var client := _client()
	client.opt_in()
	client.respond(503)
	for i in 130:
		client.record("Run:Start:BridgeRun")
	client._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	client.respond(503)
	client._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	var ok := client._pending == PlayStats.MAX_EVENTS and client._deferred_start
	ok = ok and client._queue[0].events.back()[0] == "session_end"
	for i in 4:
		client.flush_now()
		client.respond(200, '{"accepted":true}')
	ok = ok and not client._deferred_start and client._number == 2
	client.flush_now()
	ok = ok and client.sent().events[0][0] == "user" and client.sent().number == 2
	client.turn_off()
	client.free()
	return ok


func revoked_in_another_tab() -> bool:
	var first := _client()
	first.opt_in()
	first.respond(200, '{"accepted":true}')
	var path := first._path
	var other := _client(path)
	first.turn_off()
	other.respond(200, '{"accepted":true}')
	other.record("Tutorial:Ollie")
	other.flush_now()
	var ok := not other.enabled and other._queue.is_empty() and other.requests.size() == 1
	ok = ok and not FileAccess.file_exists(path) and not FileAccess.file_exists(path + ".clock")
	other.free()
	first.free()
	return ok


func cancel_on_background() -> bool:
	var client := _client()
	client.request_sharing()
	var request := client._http
	client._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	client._finished(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), '{"ready":true}'.to_utf8_buffer(), request, 0)
	client._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	var ok := not client.enabled and not client.checking and client.requests.size() == 1
	client.free()
	return ok


func late_start() -> bool:
	var client := _client()
	client.opt_in()
	var path := client._path
	client._active.start -= 17000
	client._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	client.respond(200, '{"accepted":true}')
	client.free()
	client = _client(path)
	var end := client.sent()
	var ok: bool = end.events[0][0] == "session_end" and end.events[0][2] >= 17
	client.respond(200, '{"accepted":true}')
	ok = ok and not FileAccess.file_exists(path + ".clock")
	client.turn_off()
	client.free()
	return ok


func failed_resume() -> bool:
	var client := _client()
	client.opt_in()
	var id := client.player_id()
	var path := client._path
	client.respond(200, '{"accepted":true}')
	client._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	client.respond(200, '{"accepted":true}')
	var ok := DirAccess.make_dir_absolute(path + ".tmp") == OK
	client._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	ok = ok and not client.message.is_empty() and client.player_id() == id and client._active.is_empty()
	DirAccess.remove_absolute(path + ".tmp")
	client.turn_off()
	ok = ok and not FileAccess.file_exists(path) and not client.enabled
	client.free()
	return ok

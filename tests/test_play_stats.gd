extends RefCounted


class LocalStats extends PlayStats:
	var requests: Array = []
	var _count := 0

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
	return ["explicit_consent", "forget_and_renew", "broken_storage", "bounded_queue", "offline_resume", "foreground", "interruption", "settings_flow", "changed_notice",
			"revoked_in_another_tab", "cancel_on_background", "late_start", "failed_resume"]


func run() -> bool:
	for method in cases():
		if not call(method):
			return false
	return true


func _client(path := "", platform := "webgl") -> LocalStats:
	var client := LocalStats.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(client)
	client._configure("user://test_stats_%d.json" % Time.get_ticks_usec() if path == "" else path,
			platform, 2 if platform == "webgl" else 18)
	return client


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

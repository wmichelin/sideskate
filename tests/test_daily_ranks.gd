extends RefCounted

const DAY := 20814


class LocalClient extends DailyRanks:
	var requests := []

	func _send(day: int, method: HTTPClient.Method, headers: PackedStringArray, body: String) -> void:
		requests.append([day, method, headers, body])
		var http := HTTPRequest.new()
		add_child(http)
		_pending[day] = {"http": http, "method": method}


func cases() -> Array:
	return ["_anonymous_key", "_failed_key", "_board", "_invalid_submission",
			"_promoted_leader", "_withdrawal"]


func run() -> bool:
	for method in cases():
		if not call(method):
			return false
	return true


func _anonymous_key() -> bool:
	var path := "user://daily_test_%d.key" % Time.get_ticks_usec()
	if DailyRanks._token(DAY, false, path) != "" or FileAccess.file_exists(path):
		return false
	var token := DailyRanks._token(DAY, true, path)
	var ok := token.length() == 64 and token == DailyRanks._token(DAY, false, path) \
			and token != DailyRanks._token(DAY + 1, false, path) \
			and token != FileAccess.get_file_as_string(path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return ok


func _failed_key() -> bool:
	var path := "user://test-daily-key-%d-%d.key" % [OS.get_process_id(), Time.get_ticks_usec()]
	if DirAccess.make_dir_absolute(path + ".tmp") != OK:
		return false
	var ok := DailyRanks._token(DAY, true, path).is_empty() and not FileAccess.file_exists(path)
	DirAccess.remove_absolute(path + ".tmp")
	# An interrupted first attempt never becomes the identity for a read.
	ok = ok and ProfileFile.replace_text(path + ".tmp", "partial") == OK \
			and DailyRanks._token(DAY, false, path).is_empty() and not FileAccess.file_exists(path)
	var token := DailyRanks._token(DAY, true, path)
	ok = ok and token.length() == 64 and token == DailyRanks._token(DAY, false, path) \
			and not FileAccess.file_exists(path + ".tmp")
	# Never replace a damaged existing key with a different identity.
	ok = ok and ProfileFile.replace_text(path, "short") == OK and DailyRanks._token(DAY, true, path).is_empty() \
			and FileAccess.get_file_as_string(path) == "short"
	DirAccess.remove_absolute(path)
	return ok


func _board() -> bool:
	var board := {"day": DAY, "rank": 0, "score": 0, "name": "", "top": [], "replay": ""}
	var empty := DailyRanks._parse(DAY, JSON.stringify(board))
	if empty.error != "" or empty.rank != 0 or not empty.top.is_empty():
		return false
	var tape := PackedByteArray()
	tape.resize(DailyRun.HEADER + DailyRun.FRAME)
	tape.encode_u32(0, DailyRun.CARVING)
	tape.encode_u32(4, DAY)
	tape.encode_u32(8, 100)
	tape[32] = 4
	board.replay = Marshalls.raw_to_base64(tape)
	board.rank = 1
	board.score = 100
	board.name = "Slate Hawk 0A42"
	board.top = [{"name": board.name, "score": 100}]
	var parsed := DailyRanks._parse(DAY, JSON.stringify(board))
	if parsed.error != "" or parsed.can_remove or parsed.top != board.top or parsed.rank != 1 or parsed.replay != board.replay:
		return false
	board.canRemove = true
	board.replayAvailable = true
	if not DailyRanks._parse(DAY, JSON.stringify(board)).get("can_remove", false):
		return false
	for flag in [false, 1, null, "true"]:
		if DailyRanks._parse(DAY, JSON.stringify(board.merged({"replayAvailable": flag}, true))).error == "":
			return false
	board.erase("canRemove")
	board.erase("replayAvailable")
	for field in board.keys():
		var missing := board.duplicate()
		missing.erase(field)
		if DailyRanks._parse(DAY, JSON.stringify(missing)).error == "":
			return false
	for patch in [{"top": [null]}, {"replay": "bad"}, {"day": DAY - 1}, {"rank": -1},
			{"name": "[img]"}, {"score": 1.5}, {"top": [{"name": board.name, "score": 5}]}]:
		if DailyRanks._parse(DAY, JSON.stringify(board.merged(patch, true))).error == "":
			return false
	return true


func _invalid_submission() -> bool:
	var ranks := DailyRanks.new()
	var received := []
	ranks.updated.connect(func(day: int, data: Dictionary): received.append([day, data.error]))
	ranks.submit(DAY, 123, "")
	ranks.free()
	return received == [[DAY, "Invalid replay"]]


func _promoted_leader() -> bool:
	var board := {"day": DAY, "rank": 1, "score": 100, "name": "Slate Hawk 0A42", "replay": "",
			"top": [{"name": "Slate Hawk 0A42", "score": 100}], "canRemove": true}
	if DailyRanks._parse(DAY, JSON.stringify(board)).error.is_empty():
		return false
	board.replayAvailable = false
	var parsed := DailyRanks._parse(DAY, JSON.stringify(board))
	if not parsed.error.is_empty() or not parsed.can_remove or not parsed.replay.is_empty() or parsed.top != board.top:
		return false
	for patch in [{"replayAvailable": true}, {"replayAvailable": 0}, {"replayAvailable": null},
			{"replayAvailable": "false"}, {"canRemove": 1}, {"canRemove": "true"}, {"score": 99},
			{"rank": 2}, {"name": "Mint Bee 0123"}, {"replay": "bad"}, {"top": []},
			{"top": [board.top[0], {"name": "Mint Bee 0123", "score": 120}]}]:
		if DailyRanks._parse(DAY, JSON.stringify(board.merged(patch, true))).error.is_empty():
			return false
	# A DELETE reply must affirm removal support and no remaining personal rank.
	if DailyRanks._parse(DAY, JSON.stringify(board), true).error.is_empty():
		return false
	board.merge({"rank": 0, "score": 0, "name": ""}, true)
	if DailyRanks._parse(DAY, JSON.stringify(board), true).error != "":
		return false
	board.erase("canRemove")
	return not DailyRanks._parse(DAY, JSON.stringify(board), true).error.is_empty()


func _withdrawal() -> bool:
	var path := "user://daily_remove_%d.key" % Time.get_ticks_usec()
	var client := LocalClient.new(path)
	var replies := []
	client.updated.connect(func(day: int, data: Dictionary): replies.append([day, data.error]))
	client.remove(DAY)
	var ok := not FileAccess.file_exists(path) and client.requests.is_empty() \
			and replies == [[DAY, "Player key unavailable"]]
	client.fetch(DAY)
	ok = ok and client.requests == [[DAY, HTTPClient.METHOD_GET, PackedStringArray(), ""]]
	var stale: HTTPRequest = client._pending[DAY].http
	client.cancel_reads()
	ok = ok and client._pending.is_empty() and stale.is_queued_for_deletion()
	var token := DailyRanks._token(DAY, true, path)
	client.remove(DAY)
	client.fetch(DAY)
	client.remove(DAY)
	client.cancel_reads()
	var auth := PackedStringArray(["Authorization: Bearer " + token])
	ok = ok and client.requests.size() == 2 and client.requests[1] == [DAY, HTTPClient.METHOD_DELETE, auth, ""]
	var request: HTTPRequest = client._pending[DAY].http
	var board := {"day": DAY, "rank": 0, "score": 0, "name": "", "top": [], "replay": "",
			"replayAvailable": false, "canRemove": true}
	var body := JSON.stringify(board).to_utf8_buffer()
	client._finished(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), body, DAY, stale)
	ok = ok and replies.size() == 1 and not request.is_queued_for_deletion()
	client._finished(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), body, DAY, request)
	ok = ok and replies.size() == 2 and replies[1] == [DAY, ""] and client._pending.is_empty()
	ok = ok and DailyRanks._token(DAY, false, path) == token
	client.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return ok

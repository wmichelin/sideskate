extends RefCounted

const DAY := 20814


func cases() -> Array:
	return ["_anonymous_key", "_failed_key", "_board", "_invalid_submission"]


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
	tape.encode_u32(0, DailyRun.MAGIC)
	tape.encode_u32(4, DAY)
	tape.encode_u32(8, 100)
	tape[32] = 4
	board.replay = Marshalls.raw_to_base64(tape)
	board.rank = 1
	board.score = 100
	board.name = "Slate Hawk 0A42"
	board.top = [{"name": board.name, "score": 100}]
	var parsed := DailyRanks._parse(DAY, JSON.stringify(board))
	if parsed.error != "" or parsed.top != board.top or parsed.rank != 1 or parsed.replay != board.replay:
		return false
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

class_name DailyRanks
extends Node
## Daily Spot's optional network client. Only the caller initiates a read or post.

signal updated(day: int, data: Dictionary)

const ENDPOINT := "https://slashfm-daily-ranks.slashfm-skating.workers.dev/v1/spots/"
const KEY_PATH := "user://daily_ranks.key"
const UNAVAILABLE := "Rankings unavailable"
const MAX_SCORE := 50000000

var _pending := {}


func fetch(day: int) -> void:
	if not _pending.has(day):
		_request(day, "")


func submit(day: int, score: int, replay: String) -> void:
	if score <= 0 or score > MAX_SCORE or not DailyRun.valid_replay(replay, day, score):
		updated.emit(day, _error("Invalid replay"))
		return
	_request(day, JSON.stringify({"score": score, "replay": replay}))


func _request(day: int, body: String) -> void:
	var post := not body.is_empty()
	var headers := PackedStringArray()
	var token := _token(day, post)
	if post and token.is_empty():
		updated.emit(day, _error("Could not save player key"))
		return
	if not token.is_empty():
		headers.append("Authorization: Bearer " + token)
	if post:
		headers.append("Content-Type: application/json")
	var http := HTTPRequest.new()
	http.process_mode = PROCESS_MODE_ALWAYS
	http.max_redirects = 0
	http.timeout = 8.0
	http.body_size_limit = 49152
	add_child(http)
	_pending[day] = http
	http.request_completed.connect(_finished.bind(day, http), CONNECT_ONE_SHOT)
	var method := HTTPClient.METHOD_POST if post else HTTPClient.METHOD_GET
	if http.request(ENDPOINT + str(day), headers, method, body) != OK:
		_finished(HTTPRequest.RESULT_REQUEST_FAILED, 0, PackedStringArray(), PackedByteArray(), day, http)


func _finished(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray,
		day: int, http: HTTPRequest) -> void:
	http.queue_free()
	# A late read must not overwrite the result of a newer submission.
	if _pending.get(day) != http:
		return
	_pending.erase(day)
	if result == HTTPRequest.RESULT_SUCCESS and code == 200:
		updated.emit(day, _parse(day, body.get_string_from_utf8()))
	elif code == 409:
		updated.emit(day, _error("This spot has closed"))
	elif code == 429:
		updated.emit(day, _error("Try again in a minute"))
	else:
		updated.emit(day, _error(UNAVAILABLE))


# Generate only on a player's first explicit submission. The key stays local.
static func _token(day: int, create: bool, path := KEY_PATH) -> String:
	var key := ""
	if FileAccess.file_exists(path):
		var reader := FileAccess.open(path, FileAccess.READ)
		if reader and reader.get_length() == 64:
			key = reader.get_as_text()
		if key.length() != 64 or not key.is_valid_hex_number(false):
			return ""
	elif create:
		key = Crypto.new().generate_random_bytes(32).hex_encode()
		if key.length() != 64:
			return ""
		# Submit only once the complete key is available to future sessions.
		if ProfileFile.replace_text(path, key) != OK:
			return ""
	else:
		return ""
	return ("%d:%s" % [day, key]).sha256_text()


static func _error(message: String) -> Dictionary:
	return {"error": message, "rank": 0, "name": "", "score": 0, "top": [], "replay": ""}


static func _integer(value: Variant, minimum: int, maximum: int) -> bool:
	return (value is float or value is int) and value >= minimum and value <= maximum and value == int(value)


# Copy only the response fields used by the menu. Never render server error text.
static func _parse(day: int, body: String) -> Dictionary:
	var data: Variant = JSON.parse_string(body)
	var invalid := _error(UNAVAILABLE)
	if not data is Dictionary or not _integer(data.get("day"), day, day) \
			or not data.get("top") is Array or data.top.size() > 10 \
			or not data.get("replay") is String or not data.get("name") is String \
			or not _integer(data.get("rank"), 0, 2147483647) \
			or not _integer(data.get("score"), 0, MAX_SCORE):
		return invalid
	var pattern := RegEx.create_from_string("^[A-Z][a-z]{1,4} [A-Z][a-z]{1,3} [0-9A-F]{4}\\z")
	var top := []
	var previous := MAX_SCORE
	for row in data.top:
		if not row is Dictionary or not row.get("name") is String or not pattern.search(row.name) \
				or not _integer(row.get("score"), 1, previous):
			return invalid
		previous = int(row.score)
		top.append({"name": row.name, "score": previous})
	if top.is_empty():
		if not data.replay.is_empty() or data.rank != 0:
			return invalid
	elif not DailyRun.valid_replay(data.replay, day, top[0].score):
		return invalid
	if data.rank == 0:
		if data.name != "" or data.score != 0:
			return invalid
	elif not pattern.search(data.name) or data.score == 0:
		return invalid
	return {"error": "", "rank": int(data.rank), "name": data.name, "score": int(data.score),
			"top": top, "replay": data.replay}

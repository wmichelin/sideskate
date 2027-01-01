class_name DailyRanks
extends Node
## Daily Spot's optional network client. Only the caller initiates a request.

signal updated(day: int, data: Dictionary)

const ENDPOINT := "https://slashfm-daily-ranks.slashfm-skating.workers.dev/v1/spots/"
const KEY_PATH := "user://daily_ranks.key"
const UNAVAILABLE := "Rankings unavailable"
const MAX_SCORE := 50000000

var _pending := {}
var _key_path: String


func _init(key_path := KEY_PATH) -> void:
	_key_path = key_path


func fetch(day: int) -> void:
	_request(day, HTTPClient.METHOD_GET)


# Leaving rankings cancels reads. A confirmed write may already have reached
# the server, so let it finish and suppress duplicate requests for that day.
func cancel_reads() -> void:
	for day in _pending.keys():
		var pending: Dictionary = _pending[day]
		if pending.method == HTTPClient.METHOD_GET:
			_pending.erase(day)
			pending.http.cancel_request()
			pending.http.queue_free()


func submit(day: int, score: int, replay: String) -> void:
	if score <= 0 or score > MAX_SCORE or not DailyRun.valid_replay(replay, day, score):
		updated.emit(day, _error("Invalid replay"))
		return
	_request(day, HTTPClient.METHOD_POST, JSON.stringify({"score": score, "replay": replay}))


func remove(day: int) -> void:
	_request(day, HTTPClient.METHOD_DELETE)


func _request(day: int, method: HTTPClient.Method, body := "") -> void:
	if _pending.has(day):
		return
	var post := method == HTTPClient.METHOD_POST
	var headers := PackedStringArray()
	var token := _token(day, post, _key_path)
	if method != HTTPClient.METHOD_GET and token.is_empty():
		updated.emit(day, _error("Could not save player key" if post else "Player key unavailable"))
		return
	if not token.is_empty():
		headers.append("Authorization: Bearer " + token)
	if post:
		headers.append("Content-Type: application/json")
	_send(day, method, headers, body)


func _send(day: int, method: HTTPClient.Method, headers: PackedStringArray, body: String) -> void:
	if "--report" in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		updated.emit(day, _error(UNAVAILABLE))
		return
	var http := HTTPRequest.new()
	http.process_mode = PROCESS_MODE_ALWAYS
	http.max_redirects = 0
	http.timeout = 8.0
	http.body_size_limit = 49152
	add_child(http)
	_pending[day] = {"http": http, "method": method}
	http.request_completed.connect(_finished.bind(day, http), CONNECT_ONE_SHOT)
	if http.request(ENDPOINT + str(day) + "?replay=DS02", headers, method, body) != OK:
		_finished(HTTPRequest.RESULT_REQUEST_FAILED, 0, PackedStringArray(), PackedByteArray(), day, http)


func _finished(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray,
		day: int, http: HTTPRequest) -> void:
	http.queue_free()
	# A late read must not overwrite the result of a newer submission.
	if _pending.get(day, {}).get("http") != http:
		return
	var removing: bool = _pending[day].method == HTTPClient.METHOD_DELETE
	_pending.erase(day)
	if result == HTTPRequest.RESULT_SUCCESS and code == 200:
		updated.emit(day, _parse(day, body.get_string_from_utf8(), removing))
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
static func _parse(day: int, body: String, removing := false) -> Dictionary:
	var data: Variant = JSON.parse_string(body)
	var invalid := _error(UNAVAILABLE)
	if not data is Dictionary or not _integer(data.get("day"), day, day) \
			or not data.get("top") is Array or data.top.size() > 10 \
			or not data.get("replay") is String or not data.get("name") is String \
			or not _integer(data.get("rank"), 0, 2147483647) \
			or not _integer(data.get("score"), 0, MAX_SCORE) \
			or not data.get("canRemove", false) is bool:
		return invalid
	var can_remove: bool = data.get("canRemove", false)
	if removing and (not can_remove or data.rank != 0):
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
	# Older services always include the leader's tape. A promoted score can
	# lack a tape only when the service explicitly marks it unavailable.
	var available: Variant = data.get("replayAvailable", not top.is_empty())
	if not available is bool or (top.is_empty() and (available or data.rank != 0)):
		return invalid
	if available:
		if not DailyRun.valid_replay(data.replay, day, top[0].score):
			return invalid
	elif not data.replay.is_empty():
		return invalid
	if data.rank == 0:
		if data.name != "" or data.score != 0:
			return invalid
	elif not pattern.search(data.name) or data.score == 0:
		return invalid
	elif data.rank <= top.size():
		var personal: Dictionary = top[int(data.rank) - 1]
		if personal.name != data.name or personal.score != data.score:
			return invalid
	elif top.size() != 10 or data.score > previous:
		return invalid
	return {"error": "", "rank": int(data.rank), "name": data.name, "score": int(data.score),
			"top": top, "replay": data.replay, "can_remove": can_remove}

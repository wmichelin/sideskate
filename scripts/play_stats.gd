class_name PlayStats
extends Node
## Opt-in only. Events stay in memory. The local prompt flag is independent
## of consent, the installation ID, session counter and interrupted session clock.

signal changed

const ENDPOINT := "https://slashfm-play-stats.slashfm-skating.workers.dev/v1/"
# git archive stamps the same build in both release packages.
const REVISION := "$Format:%H$"
const NOTICE_VERSION := 1
const MAX_AGE := 86400
const MAX_EVENTS := 96
const BATCH_SIZE := 24
const SEND_INTERVAL_MS := 2000

var play := PlayEvents.new()
var supported: bool:
	get: return not _path.is_empty()
var enabled: bool:
	get: return not _player.is_empty()
var checking := false
var message := ""
var erase_failed := false

var _path := ""
var _store: PlayStatsStore
var _launch_checked := false
var _platform := ""
var _build := ""
var _player := ""
var _number := 0
var _shared_at := 0
var _active: Dictionary = {}
var _queue: Array[Dictionary] = []
var _pending := 0
var _deferred_start := false
var _http: HTTPRequest
var _next_send := 0
var _retry_ms := 0
var _checkpoint_at := 0


func _ready() -> void:
	play.event.connect(record)
	process_mode = PROCESS_MODE_ALWAYS
	set_process(false)


func setup(path: String) -> void:
	if path.is_empty() or OS.is_debug_build() or OS.has_feature("skate_preview"):
		return
	if OS.has_feature("ios"):
		_configure(path, "ios")
	elif OS.has_feature("web"):
		_configure(path, "webgl")


func _configure(path: String, platform: String) -> void:
	_path = path
	_platform = platform
	_build = REVISION.left(10) if REVISION.is_valid_hex_number(false) else "0000000"
	_store = PlayStatsStore.new(_path)
	var data := _consent()
	if data.is_empty():
		return
	_shared_at = int(data.shared_at)
	_player = data.player
	_number = int(data.number)
	_recover_end(_store.read(PlayStatsStore.CLOCK))
	_begin()


func take_launch_prompt() -> bool:
	if not supported or _launch_checked:
		return false
	_launch_checked = true
	var seen: Variant = _store.read(PlayStatsStore.PROMPT).get("seen")
	if seen is bool and seen:
		return false
	# Older installs only saved an opt-in. Count existing sharers as covered
	# so turning off later never brings the question back. If storage is
	# unavailable, skip the prompt to avoid asking on every launch.
	if not _store.write(PlayStatsStore.PROMPT, {"seen": true}):
		return false
	# An explicit preference, including an older stored "share": false,
	# always wins. A malformed opt-in is never enough to start a session.
	return not enabled and not _store.read(PlayStatsStore.CONSENT).get("share") is bool


func _consent() -> Dictionary:
	var data := _store.read(PlayStatsStore.CONSENT)
	if not data.get("share") is bool or not data.share \
			or not _integer(data.get("notice"), NOTICE_VERSION, NOTICE_VERSION) \
			or not _integer(data.get("shared_at"), 1, 9999999999) \
			or not _valid_id(data.get("player")) or not _integer(data.get("number"), 1, 2147483646):
		return {}
	return data


# Verify immediately before delivery and on resume. A stale tab must neither
# transmit an old queue nor write the prior consent back after an opt-out.
func _still_sharing() -> bool:
	var data := _consent()
	if enabled and data.get("player") == _player:
		_number = maxi(_number, int(data.number))
		return true
	_stop()
	changed.emit()
	return false


static func _integer(value: Variant, low: int, high: int) -> bool:
	return (value is float or value is int) and value >= low and value <= high and value == int(value)


static func _valid_id(value: Variant) -> bool:
	if not value is String or value.length() != 36 or value != value.to_lower():
		return false
	var plain: String = value.replace("-", "")
	return plain.length() == 32 and not plain.begins_with("+") and plain.is_valid_hex_number(false) and plain[12] == "4" \
			and plain[16] in "89ab" and _format_id(plain) == value


static func _format_id(hex: String) -> String:
	return "%s-%s-%s-%s-%s" % [hex.left(8), hex.substr(8, 4), hex.substr(12, 4), hex.substr(16, 4), hex.right(12)]


static func _new_id() -> String:
	# Never consume the game's RNG or reuse a daily rankings credential.
	var bytes := Crypto.new().generate_random_bytes(16)
	if bytes.size() != 16:
		return ""
	bytes[6] = (bytes[6] & 0x0f) | 0x40
	bytes[8] = (bytes[8] & 0x3f) | 0x80
	return _format_id(bytes.hex_encode())


func player_id() -> String:
	return _player


func request_sharing(on_launch := false) -> void:
	if not supported or enabled or checking or erase_failed:
		return
	message = ""
	if on_launch:
		# An offline player can still answer and skate immediately. The same
		# saved consent and bounded queue handle first and returning sessions.
		_enroll()
		changed.emit()
		return
	checking = true
	changed.emit()
	_send(HTTPClient.METHOD_GET, "")


func _enroll() -> void:
	_shared_at = int(Time.get_unix_time_from_system())
	_player = _new_id()
	if _player.is_empty():
		message = "Couldn’t save the setting. Play stats are off."
		return
	_begin(true)


func cancel_check() -> void:
	if checking:
		checking = false
		_cancel_request()
		changed.emit()


func _cancel_request() -> void:
	if _http != null:
		var old := _http
		_http = null
		old.cancel_request()
		old.queue_free()


func turn_off() -> void:
	if not supported:
		return
	_stop()
	var cleared := _store.remove(PlayStatsStore.CONSENT)
	if not _store.remove(PlayStatsStore.CLOCK) or not cleared:
		erase_failed = true
		message = "Off for now. Couldn’t clear the saved setting. Try again."
	changed.emit()


func _stop() -> void:
	_cancel_request()
	set_process(false)
	checking = false
	_active = {}
	_queue.clear()
	_pending = 0
	_deferred_start = false
	_player = ""
	_number = 0
	_shared_at = 0
	erase_failed = false
	_next_send = 0
	_retry_ms = 0
	message = ""
	play.set_session(false)


func _save() -> bool:
	var data := {"share": true, "notice": NOTICE_VERSION, "shared_at": _shared_at,
			"player": _player, "number": _number}
	return _store.write(PlayStatsStore.CONSENT, data)


func _platform_version() -> int:
	return OS.get_version().get_slice(".", 0).to_int() if _platform == "ios" else 2


func _begin(enrolling := false) -> void:
	if not enabled or not _active.is_empty():
		return
	if not enrolling and not _still_sharing():
		return
	# Reserve room for both lifecycle events. A long outage can fill the
	# queue, in which case the first successful delivery resumes collection.
	_deferred_start = _pending > MAX_EVENTS - 2
	if _deferred_start:
		return
	# Session metadata belongs behind the same permission check as events.
	var major := _platform_version()
	if major < 1 or major > 99:
		if enrolling:
			_stop()
		message = "Play stats are off. Unsupported platform version." if enrolling else "Stats paused. Unsupported platform version."
		changed.emit()
		return
	var id := _new_id()
	_number += 1
	if id.is_empty() or _number > 2147483647 or not _save():
		_number -= 1
		if enrolling:
			_stop()
			message = "Couldn’t save the setting. Play stats are off."
		else:
			# Keep the existing ID and opt-out controls available.
			message = "Stats paused. Couldn’t save this session. Try again next launch."
		changed.emit()
		return
	message = ""
	_active = {"session": id, "number": _number, "build": _build, "os": major,
			"start": Time.get_ticks_msec(), "events": [], "started": false}
	set_process(true)
	play.set_session(true)
	record("user")
	_flush()


func _seconds() -> int:
	return clampi(int((Time.get_ticks_msec() - _active.start) / 1000.0), 0, MAX_AGE)


func _remember(group: Dictionary) -> void:
	_checkpoint_at = Time.get_ticks_msec() + 60000
	if not group.started or group.number < _number:
		return
	var clock := {"id": group.session, "owner": _player, "number": group.number,
			"build": group.build, "os": group.os, "when": int(Time.get_unix_time_from_system())}
	if group.has("ended"):
		clock.duration = group.ended
		clock.when = group.when
	else:
		clock.duration = _seconds()
	_store.write(PlayStatsStore.CLOCK, clock)


# Mobile suspension and closing a Web tab can cut a request short. Recover
# only the last acknowledged session, using its last known foreground time.
func _recover_end(clock: Variant) -> void:
	if not clock is Dictionary or clock.get("owner") != _player or not _valid_id(clock.get("id")) or clock.id == _player \
			or not _integer(clock.get("number"), 1, _number) or not _integer(clock.get("duration"), 0, MAX_AGE) \
			or not _integer(clock.get("when"), 0, 9999999999) or not _integer(clock.get("os"), 1, 99) \
			or not clock.get("build") is String or clock.build.length() not in [7, 10] \
			or not clock.build.is_valid_hex_number(false):
		return
	var age := int(Time.get_unix_time_from_system()) - int(clock.when)
	if age < 0 or age > MAX_AGE or (_platform == "webgl" and clock.os != 2):
		return
	_queue.append({"session": clock.id, "number": int(clock.number), "build": clock.build, "os": int(clock.os),
			"events": [["session_end", Time.get_ticks_msec() - age * 1000, int(clock.duration)]]})
	_pending = 1


func _end() -> void:
	_deferred_start = false
	if _active.is_empty():
		return
	if not _still_sharing():
		return
	_active.ended = _seconds()
	_active.when = int(Time.get_unix_time_from_system())
	_remember(_active)
	record("session_end", _active.ended)
	_active = {}
	play.suspend()
	# A Web blur can be part of page teardown, even if one last frame runs.
	# Use the normal batch interval for a surviving tab. A closed tab's
	# acknowledged session can be recovered from the clock on next launch.
	if _platform == "webgl":
		_next_send = Time.get_ticks_msec() + SEND_INTERVAL_MS
		return
	# iOS may suspend rendering immediately.
	_next_send = 0
	_flush()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or (_platform == "webgl" and what == NOTIFICATION_APPLICATION_FOCUS_OUT):
		cancel_check()
		_end()
	elif enabled and (what == NOTIFICATION_APPLICATION_RESUMED or (_platform == "webgl" and what == NOTIFICATION_APPLICATION_FOCUS_IN)):
		_begin()


func record(event: String, value := -1) -> void:
	if _active.is_empty() or _pending >= MAX_EVENTS - int(event != "session_end"):
		return
	var item := [event, Time.get_ticks_msec()]
	if value >= 0:
		item.append(mini(value, MAX_AGE))
	if _active.events.is_empty():
		_queue.append(_active)
	_active.events.append(item)
	_pending += 1


# Only transport and persistence run on idle frames. Gameplay signals come
# from the existing physics ticks and explicit menu actions.
func _process(_delta: float) -> void:
	if not _active.is_empty() and _active.started and Time.get_ticks_msec() >= _checkpoint_at:
		if not _still_sharing():
			return
		_remember(_active)
	_flush()


func _flush() -> void:
	if _http != null or _queue.is_empty() or Time.get_ticks_msec() < _next_send:
		return
	if not _still_sharing():
		return
	var group := _queue.front() as Dictionary
	var items: Array = group.events.slice(0, BATCH_SIZE)
	var batch := []
	var now := Time.get_ticks_msec()
	for event in items:
		var age := clampi(int((now - event[1]) / 1000.0), 0, MAX_AGE)
		batch.append([event[0], age] if event.size() == 2 else [event[0], age, event[2]])
	var data := {"player": _player, "session": group.session, "number": group.number,
			"build": group.build, "os": group.os, "events": batch}
	_send(HTTPClient.METHOD_POST, JSON.stringify(data), batch.size())


func _send(method: HTTPClient.Method, body: String, count := 0) -> void:
	var http := HTTPRequest.new()
	http.max_redirects = 0
	http.timeout = 12.0
	http.body_size_limit = 1024
	add_child(http)
	_http = http
	var headers := PackedStringArray()
	if method == HTTPClient.METHOD_POST:
		headers.append("Content-Type: application/json")
	http.request_completed.connect(_finished.bind(http, count), CONNECT_ONE_SHOT)
	if http.request(ENDPOINT + _platform, headers, method, body) != OK:
		_finished(HTTPRequest.RESULT_REQUEST_FAILED, 0, PackedStringArray(), PackedByteArray(), http, count)


static func _affirmative(body: PackedByteArray, field: String) -> bool:
	var json := JSON.new()
	return json.parse(body.get_string_from_utf8()) == OK and json.data is Dictionary \
			and json.data.get(field) is bool and json.data[field]


func _finished(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray,
		http: HTTPRequest, count: int) -> void:
	if http != _http:
		return
	_http = null
	http.queue_free()
	var success := result == HTTPRequest.RESULT_SUCCESS
	if checking:
		checking = false
		if success and code == 200 and _affirmative(body, "ready"):
			_enroll()
		if not enabled and message.is_empty():
			message = "Couldn’t connect. Play stats are still off."
		changed.emit()
		return
	if _queue.is_empty() or not _still_sharing():
		return
	if not success or code == 429 or code >= 500:
		_retry_ms = clampi(_retry_ms * 2, 5000, 60000)
		_next_send = Time.get_ticks_msec() + _retry_ms
		return
	_retry_ms = 0
	var group := _queue.front() as Dictionary
	if code == 200 and _affirmative(body, "accepted"):
		if group.events[0][0] == "user":
			group.started = true
			_remember(group)
		if group.events[count - 1][0] == "session_end":
			var clock := _store.read(PlayStatsStore.CLOCK)
			if clock.get("id") == group.session:
				_store.remove(PlayStatsStore.CLOCK)
	elif group.events[0][0] == "user":
		# A rejected start can't own later events. Wait until the next session.
		if group.session == _active.get("session"):
			_active = {}
			play.set_session(false)
		count = group.events.size()
	group.events = group.events.slice(count)
	_pending -= count
	if group.events.is_empty():
		_queue.pop_front()
	_next_send = Time.get_ticks_msec() + (SEND_INTERVAL_MS if _queue.is_empty() else 0)
	if _deferred_start:
		_begin()

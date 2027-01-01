class_name DailyRun
extends RefCounted
## One Daily Spot attempt. Replays contain only the inputs the player sent to
## PlayerSim, from spawn through a bank. The simulation owns the clock and score.

const DURATION := 20 * 60
const HEADER := 12 # ASCII format, UTC day and banked score as little-endian u32s.
const FRAME := 24 # Five float32 axes, flags, swipe, grab and turn.
# The same park-space inputs have different movement laws. Pick the law
# from the recording, independently of the camera used to watch the line.
const LEGACY := 0x31305344 # DS01
const CARVING := 0x32305344 # DS02
const MAX_LENGTH := 38416 # Base64 of HEADER + FRAME * DURATION, no padding.

var watching := false
var invalid := false
var duration := DURATION
var _tape := PackedByteArray()


func _init(day: int, replay := "") -> void:
	watching = not replay.is_empty()
	if watching:
		_tape = _decode(replay, day)
		invalid = _tape.is_empty()
		duration = 0 if invalid else (_tape.size() - HEADER) / FRAME
	else:
		_tape.resize(HEADER + DURATION * FRAME)
		_tape.encode_u32(0, CARVING)
		_tape.encode_u32(4, day)


static func valid_replay(replay: String, day: int, score: int) -> bool:
	var data := _decode(replay, day)
	return not data.is_empty() and data.decode_u32(8) == score


static func _decode(replay: String, day: int) -> PackedByteArray:
	if replay.length() < 48 or replay.length() > MAX_LENGTH or (replay.length() - 16) % 32 != 0:
		return PackedByteArray()
	# Validate untrusted input before decoding. No Variant, tuning, scene path
	# or transform can enter the game via a leaderboard reply.
	if RegEx.create_from_string("[^A-Za-z0-9+/]").search(replay) != null:
		return PackedByteArray()
	var data := Marshalls.base64_to_raw(replay)
	if data.size() * 4 != replay.length() * 3 or data.decode_u32(0) not in [LEGACY, CARVING] \
			or data.decode_u32(4) != day or data.decode_u32(8) == 0:
		return PackedByteArray()
	for i in range(HEADER, data.size(), FRAME):
		for axis in range(i, i + 20, 4):
			var value := data.decode_float(axis)
			if not is_finite(value) or absf(value) > 1.0:
				return PackedByteArray()
		var swipe := data[i + 21] - 1
		if data[i + 20] >= 128 or (swipe != TrickRun.NONE and swipe not in TrickRun.SWIPES) \
				or data[i + 22] > TrickRun.GRAB_NAMES.size() or data[i + 23] > 2:
			return PackedByteArray()
	return data


func finished(sim: PlayerSim) -> bool:
	return invalid or sim.daily_elapsed >= duration


## Called on physics ticks only, after sampling input unless watching.
func step(sim: PlayerSim) -> void:
	if finished(sim) or sim.daily_elapsed < 0:
		return
	var offset := HEADER + sim.daily_elapsed * FRAME
	if watching:
		_play_input(sim, offset)
	else:
		if sim.daily_elapsed == 0:
			_tape.encode_u32(0, CARVING if sim.carving else LEGACY)
		_record_input(sim, offset)
	sim.tick()
	if watching:
		# A neutral first frame would prevent the clock advancing. The last
		# frame has to earn the claimed score on this engine and this park.
		if sim.daily_elapsed == 0:
			invalid = true
		elif sim.daily_elapsed == duration:
			var score := _tape.decode_u32(8)
			invalid = sim.tricks.award != score or sim.tricks.best_combo != score


func bank_replay(sim: PlayerSim) -> String:
	var score := sim.tricks.award
	if watching or score <= 0 or score != sim.tricks.best_combo or sim.daily_elapsed <= 0:
		return ""
	_tape.encode_u32(8, score)
	return Marshalls.raw_to_base64(_tape.slice(0, HEADER + sim.daily_elapsed * FRAME))


func _record_input(sim: PlayerSim, i: int) -> void:
	_tape.encode_float(i, sim.last_wish.x)
	_tape.encode_float(i + 4, sim.last_wish.y)
	_tape.encode_float(i + 8, sim.grind_tweak.x)
	_tape.encode_float(i + 12, sim.grind_tweak.y)
	_tape.encode_float(i + 16, sim.manual_axis)
	_tape[i + 20] = int(sim.action_held) | int(sim.action_just) << 1 \
			| int(sim.ollie_pressed) << 2 | int(sim.ollie_just_released) << 3 \
			| int(sim.rotate_left) << 4 | int(sim.rotate_right) << 5 | int(sim.stick_held) << 6
	_tape[i + 21] = sim.swipe_kind + 1
	_tape[i + 22] = sim.grab_held + 1
	_tape[i + 23] = sim.turn_just + 1


func _play_input(sim: PlayerSim, i: int) -> void:
	var flags := _tape[i + 20]
	sim.set_input(Vector2(_tape.decode_float(i), _tape.decode_float(i + 4)),
			bool(flags & 1), bool(flags & 2), bool(flags & 4), bool(flags & 8),
			bool(flags & 16), bool(flags & 32), false, false, 0.0, _tape[i + 21] - 1,
			Vector2(_tape.decode_float(i + 8), _tape.decode_float(i + 12)),
			_tape[i + 22] - 1, _tape[i + 23] - 1, _tape.decode_float(i + 16), bool(flags & 64),
			_tape.decode_u32(0) == CARVING)

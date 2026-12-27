extends RefCounted
## Use the actual Quick Lines scene and viewport, including the two independent
## contacts. Only the player's physics callback advances the run.

const LEFT := Vector2(460, 380)
const RIGHT := Vector2(900, 380)
var _fixture := PlayerRuntimeFixture.new()
var _hud: BridgeHud


func cases() -> Array:
	return ["steering", "late_charge", "pad_retry", "pad_exclusive", "thumb_retry"]


func run() -> bool:
	return steering() and late_charge() and pad_retry() and pad_exclusive() and thumb_retry()


func steering() -> bool:
	return _exercise(_steering)


func late_charge() -> bool:
	return _exercise(_late_charge)


func pad_retry() -> bool:
	return _exercise(_handoff)


func pad_exclusive() -> bool:
	return _exercise(_pad_exclusive)


func thumb_retry() -> bool:
	return _exercise(_thumb_retry)


func _exercise(scenario: Callable) -> bool:
	var path := GameSession.pending_level_path
	var pad := GameSession._active_pad
	GameSession.pending_level_path = BridgeTrial.COURSE
	var ok := _fixture.setup(BridgeTrial.COURSE)
	if ok:
		_fixture.player.completed_tick.disconnect(_fixture.main.get_node("SkateAudio").observe_tick)
		_hud = _fixture.player.bridge
		_step()
		ok = scenario.call()
	_fixture.teardown()
	GameSession.pending_level_path = path
	GameSession._active_pad = pad
	return ok


func _steering() -> bool:
	return _touch_steering() and _two_thumbs() and _keys_or_pad(false) and _keys_or_pad(true)


func _step(count := 1) -> PlayerSim:
	for i in count:
		_fixture.player._physics_process(SimTolerances.FIXED_DT)
	return _fixture.player.get_sim()


func _send(event: InputEvent) -> void:
	_fixture.tree.root.push_input(event, true)


func _finger(id: int, down: bool, point: Vector2, canceled := false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = id
	event.position = _hud.get_transform() * point
	event.pressed = down
	event.canceled = canceled
	_send(event)


func _drag(id: int, point: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = id
	event.position = _hud.get_transform() * point
	_send(event)


func _touch_steering() -> bool:
	_finger(1, true, LEFT)
	if _step().state.tick != 0:
		return false
	_drag(1, LEFT + Vector2(-100, -100))
	var sim := _step(8)
	if sim.state.position.x >= sim.model.spawn_x or sim.state.position.y <= sim.model.spawn_z or sim.ollie_charge != 0:
		print("Left thumb did not steer before charging")
		return false
	if _hud._curb_cue != "ROLL RIGHT" or _hud._gold_ready(true):
		return false
	var depth := sim.state.position.y
	# A fresh left finger cannot steal movement. The first finger can
	# cross the midpoint, brake and reverse without launching a trick.
	_finger(2, true, LEFT + Vector2(0, 120))
	_drag(2, LEFT + Vector2(0, 20))
	_drag(1, RIGHT)
	_step(26)
	if sim.state.tangent_velocity.x <= 0 or sim.state.position.y != depth or _hud._held:
		return false
	if _hud._curb_cue != "STEER DOWN TO THE CURB":
		return false
	_finger(1, false, RIGHT, true)
	_finger(2, false, LEFT)
	_step()
	if sim.last_wish != Vector2.ZERO or sim.state.is_airborne():
		return false
	_hud.interrupt()
	return _step().state.tick == 0


func _two_thumbs() -> bool:
	_finger(3, true, RIGHT)
	_finger(4, true, LEFT)
	_drag(4, LEFT + Vector2.RIGHT * 90)
	var sim := _step(20)
	_finger(3, false, RIGHT + Vector2.UP * 110)
	_step(4)
	if not sim.state.is_airborne() or sim.tricks.active != TrickRun.Kind.KICKFLIP or sim.state.spin_yaw >= 0:
		print("Right swipe and left drag did not combine")
		return false
	var yaw := sim.state.spin_yaw
	var velocity := sim.state.velocity.x
	_drag(4, LEFT + Vector2.LEFT * 90)
	_step(2)
	if sim.state.spin_yaw <= yaw or sim.state.velocity.x != velocity:
		return false
	_drag(4, LEFT)
	_step()
	yaw = sim.state.spin_yaw
	_step(3)
	if sim.state.spin_yaw != yaw:
		return false
	# A vertical flick in flight rotates without adding depth velocity.
	_drag(4, LEFT + Vector2.UP * 100)
	_step()
	if sim.state.spin_yaw <= yaw or sim.state.velocity.y != 0:
		return false
	_finger(4, false, LEFT)
	_step()
	if sim.rotate_left or sim.rotate_right or sim.stick_held:
		return false
	_hud.interrupt()
	return _step().state.tick == 0


func _move(pad: bool, vertical: bool, amount: float, device := 4) -> void:
	if pad:
		var motion := InputEventJoypadMotion.new()
		motion.device = device
		motion.axis = JOY_AXIS_LEFT_Y if vertical else JOY_AXIS_LEFT_X
		motion.axis_value = amount
		_send(motion)
	else:
		var key := InputEventKey.new()
		key.physical_keycode = KEY_W if vertical else KEY_LEFT
		key.pressed = amount != 0
		_send(key)


func _keys_or_pad(pad: bool) -> bool:
	_move(pad, true, -1)
	var sim := _step(5)
	if sim.state.position.y <= sim.model.spawn_z or sim.state.position.x != sim.model.spawn_x:
		print("Depth steering alone should move off the center lane ", pad)
		return false
	_move(pad, true, 0)
	_move(pad, false, -1)
	var jump: InputEvent
	if pad:
		jump = InputEventJoypadButton.new()
		jump.device = 4
		jump.button_index = JOY_BUTTON_A
		_move(true, false, 1, 5)
		_move(true, true, 1, 5)
	else:
		jump = InputEventKey.new()
		jump.physical_keycode = KEY_SPACE
	jump.pressed = true
	_send(jump)
	var depth := sim.state.position.y
	_step(18)
	if sim.state.position.x >= sim.model.spawn_x or sim.state.position.y != depth or sim.ollie_charge <= 0:
		return false
	jump.pressed = false
	_send(jump)
	_step(4)
	if not sim.state.is_airborne() or sim.state.spin_yaw <= 0 or sim.state.velocity.x >= 0:
		print("Leftward pop did not carry left rotation ", pad)
		return false
	_move(pad, false, 0)
	_step(2)
	if sim.rotate_left or sim.rotate_right or sim.stick_held:
		return false
	_hud.interrupt()
	return _step().state.tick == 0 and not _hud.in_play()


# The last press may still be down when the run ends. A left stick often
# sends one last centering event just before the player releases that button.
func _handoff() -> bool:
	var jump := InputEventJoypadButton.new()
	jump.device = 4
	jump.button_index = JOY_BUTTON_A
	jump.pressed = true
	_send(jump)
	_step(135)
	if not _hud.trial.finished or not _hud._held:
		return false
	_move(true, false, 0.0)
	jump.pressed = false
	_send(jump)
	if not _hud._between_runs() or _hud.line_pad != -1:
		return false
	# A controller may already be tilted when it claims the next attempt.
	# Feed Input itself so the held value remains available at button-down.
	var stick := InputEventJoypadMotion.new()
	stick.device = jump.device
	stick.axis = JOY_AXIS_LEFT_X
	stick.axis_value = -1.0
	Input.parse_input_event(stick)
	Input.flush_buffered_events()
	var idle := _hud._between_runs() and _hud.line_pad == -1
	jump.pressed = true
	_send(jump)
	var sim := _step()
	var left := sim.last_wish.x < 0 and sim.state.tangent_velocity.x < 0
	stick.axis_value = 0
	Input.parse_input_event(stick)
	Input.flush_buffered_events()
	_step()
	return idle and left and sim.last_wish == Vector2.ZERO


func _late_charge() -> bool:
	_finger(1, true, LEFT)
	_drag(1, LEFT + Vector2.RIGHT * 90)
	for tick in 120:
		var sim := _step()
		if sim.state.position.x >= _hud.trial.edge - BridgeTrial.WINDOW:
			break
	if _hud._gold_ready(true) or _hud.trial.finished:
		return false
	_finger(2, true, RIGHT)
	_step(4)
	var early := _hud._gold_ready(true)
	var full := _step(12)
	return not early and _hud._gold_ready(true) and full.state.position.x < _hud.trial.edge


func _pad_exclusive() -> bool:
	var key := InputEventKey.new()
	key.physical_keycode = KEY_Q
	key.pressed = true
	_send(key)
	var jump := InputEventJoypadButton.new()
	jump.device = 4
	jump.button_index = JOY_BUTTON_X
	jump.pressed = true
	_send(jump)
	_step(96)
	jump.pressed = false
	_send(jump)
	var sim := _step(4)
	return sim.state.is_airborne() and not sim.rotate_left and is_zero_approx(sim.state.spin_yaw)


func _thumb_retry() -> bool:
	_finger(1, true, LEFT)
	_drag(1, LEFT + Vector2.RIGHT * 90)
	_finger(2, true, RIGHT)
	_step(135)
	_finger(2, false, RIGHT)
	if not _hud._between_runs():
		return false
	# Hold on the right to play again without lifting the steering thumb.
	_finger(2, true, RIGHT)
	var sim := _step()
	_drag(1, LEFT + Vector2.LEFT * 90)
	_step(8)
	return sim.last_wish.x < 0 and sim.state.tangent_velocity.x < 0 and sim.ollie_charge > 0

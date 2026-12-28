extends RefCounted
## Real park, controller actions and the same camera node used during play.

const STEP := SimTolerances.FIXED_DT
var _fixture := PlayerRuntimeFixture.new()


func cases() -> Array:
	return ["mode_scope", "brake_and_turn", "ollie_and_spin", "pause_and_switch", "air_out_return"]


func run() -> bool:
	return mode_scope() and brake_and_turn() and ollie_and_spin() and pause_and_switch() and air_out_return()


func mode_scope() -> bool:
	var preview := GameSession.rear_preview
	var selected := GameSession.rear_selected
	var path := GameSession.pending_level_path
	var day := GameSession.daily_day
	GameSession.rear_preview = true
	GameSession.rear_selected = true
	var ok := true
	for park in GameSession.PARKS:
		GameSession.pending_level_path = park
		ok = ok and GameSession.rear_view
	GameSession.daily_day = 1
	ok = ok and not GameSession.can_change_view
	GameSession.daily_day = -1
	for excluded in [GameSession.RAIL_LEVEL, BridgeTrial.COURSE, ""]:
		GameSession.pending_level_path = excluded
		ok = ok and not GameSession.can_change_view
	GameSession.rear_preview = false
	GameSession.pending_level_path = GameSession.YARD_LEVEL
	ok = ok and not GameSession.rear_view
	GameSession.pending_level_path = path
	GameSession.rear_preview = preview
	GameSession.rear_selected = selected
	GameSession.daily_day = day
	return ok


func brake_and_turn() -> bool:
	return _play(_reverse)


func ollie_and_spin() -> bool:
	return _play(_jump)


func pause_and_switch() -> bool:
	return _play(_switch)


func _play(check: Callable) -> bool:
	var preview := GameSession.rear_preview
	var selected := GameSession.rear_selected
	var path := GameSession.pending_level_path
	GameSession.rear_preview = true
	GameSession.rear_selected = true
	GameSession.pending_level_path = GameSession.YARD_LEVEL
	var ok := _fixture.setup(GameSession.YARD_LEVEL)
	if ok:
		_fixture.player.completed_tick.disconnect(_fixture.main.get_node("SkateAudio").observe_tick)
		ok = check.call()
		_fixture.player.cancel_controls()
	_fixture.teardown()
	GameSession.pending_level_path = path
	GameSession.rear_preview = preview
	GameSession.rear_selected = selected
	return ok


func _step(count: int) -> void:
	for i in count:
		_fixture.player._physics_process(STEP)


func _reverse() -> bool:
	var state := _fixture.sim.state
	var origin := state.position
	Input.action_press("move_up")
	Input.action_press("move_right")
	_step(27)
	Input.action_release("move_right")
	Input.action_release("move_up")
	if state.position.x <= origin.x or state.position.y >= origin.y:
		return false
	Input.action_press("move_down")
	_step(72)
	Input.action_release("move_down")
	var z := state.position.y
	if state.tangent_velocity.x >= -500 or _fixture.player.travel_sign != -1.0:
		return false
	# Up now accelerates in the return direction. Screen right is +depth.
	Input.action_press("move_up")
	Input.action_press("move_right")
	_step(4)
	return state.position.y > z and state.tangent_velocity.x < -500


func _jump() -> bool:
	var state := _fixture.sim.state
	Input.action_press("move_up")
	_step(10)
	Input.action_press("ollie")
	_step(18)
	Input.action_release("ollie")
	_step(7)
	if not state.is_airborne() or state.spin_yaw != 0.0:
		return false
	Input.action_press("move_left")
	_step(25)
	return state.spin_yaw > PI and state.velocity.x > 0.0 and _fixture.player.travel_sign == 1.0


func _switch() -> bool:
	var pause := _fixture.main.get_node("PauseMenu")
	var rig := _fixture.main.get_node("World3D/CameraRig3D") as CameraRig3D
	var camera := rig.get_node("Camera3D") as Camera3D
	Input.action_press("move_up")
	_step(9)
	var checkpoint := _fixture.sim.gameplay_hash()
	rig._process(STEP)
	if not camera.current or -camera.global_basis.z.x > -0.85:
		return false
	pause.open_pause()
	pause._view.pressed.emit()
	rig._process(STEP)
	if GameSession.rear_view or not GameSession.can_change_view or pause.is_open() or -camera.global_basis.z.z < 0.85:
		return false
	if checkpoint != _fixture.sim.gameplay_hash() or Input.is_action_pressed("move_up"):
		return false
	Input.action_press("move_right")
	_step(1)
	if _fixture.sim.last_wish != Vector2.RIGHT:
		return false
	pause.open_pause()
	pause._view.pressed.emit()
	rig._process(STEP)
	return GameSession.rear_view and -camera.global_basis.z.x < -0.85 and is_zero_approx(camera.h_offset)


func air_out_return() -> bool:
	return _play(_return_line)


func _return_line() -> bool:
	var rig := _fixture.main.get_node("World3D/CameraRig3D") as CameraRig3D
	var camera := rig.get_node("Camera3D") as Camera3D
	var rider := _fixture.main.get_node("World3D/PlayerVisual") as LogicalPosePresenter3D
	var prior := Vector3.ZERO
	var high := false
	var returning := false
	Input.action_press("move_up")
	for i in 600:
		_step(1)
		rider._process(STEP)
		rig._process(STEP)
		var forward := -camera.global_basis.z
		if not forward.is_finite() or (prior != Vector3.ZERO and prior.angle_to(forward) > 0.20):
			return false
		prior = forward
		var state := _fixture.sim.state
		if state.is_hanging():
			high = true
		elif high and state.is_grounded() and _fixture.player.travel_sign < 0.0 and forward.x > 0.9:
			returning = true
			break
	return returning and _fixture.sim.last_wish.x < 0.0

class_name LessonCoach
extends RefCounted
## Read the rider and show the next input. Never advance the run here.

const L = preload("res://scripts/sim/skate_lesson.gd")
enum Device { TOUCH, PAD, KEYS, TRACKPAD }
enum Cue { NONE, PUSH, BRAKE, RIGHT, PRESS, FLICK, UP, ARC, BOTH }

var device: Device
var recipe: Array
var line := ""
var cue := Cue.NONE
var gold := false
var _push: String
var _brake: String
var _turn: String
var _hold: String
var _lift: String
var _flip: String
var _grab: String
var _nose: String
var _bank: String
var _exit: String
var _pivot: String


func _init(id: int, scheme: Device) -> void:
	device = scheme
	var steer := Device.KEYS if scheme == Device.TRACKPAD else scheme
	var trick := Device.TOUCH if scheme == Device.TRACKPAD else scheme
	_push = ["Drag left thumb ↑", "Left stick ↑", "Hold W"][steer]
	_brake = ["Drag ↓ to stop", "Left stick ↓", "Hold S"][steer]
	_turn = ["Drag left thumb →", "Left stick →", "Hold D"][steer]
	_hold = ["Hold with right thumb", "Hold A", "Hold Space", "Hold the trackpad"][scheme]
	_lift = ["Lift in gold", "Release A in gold", "Release in gold"][trick]
	_flip = ["Flick → in gold", "Right stick → + release A", "2 + release in gold"][trick]
	_grab = ["Flick → in air", "Right stick → in air", "Tap L in air"][trick]
	_nose = ["Drag right thumb ↑", "Right stick ↑", "Hold K", "Drag ↑ on the trackpad"][scheme]
	_bank = ["Hold right again", "Hold A again", "Hold Space again", "Touch again"][scheme]
	_exit = ["Flick →", "Flick right stick →", "2 + release Space"][trick]
	_pivot = ["Left thumb → ↑ ←", "Left stick → ↑ ←", "Sweep D W A"][steer]
	match id:
		L.BRAKE: recipe = [_push, "Reach gold", _brake]
		L.CARVE: recipe = [_push, "Nudge right", "Aim between cones"]
		L.OLLIE: recipe = [_hold, _lift, "Clear the curb"]
		L.FLIP: recipe = [_hold, _flip, "Stick the landing"]
		L.GRAB: recipe = [_hold, _lift, _grab]
		L.SPIN: recipe = [_hold, _lift, _turn + " for 180°"]
		L.SWITCH_FLIP: recipe = [_hold, _lift, "Spin 180°", "Flip in switch"]
		L.FLIP_GRAB: recipe = [_hold, _flip, _grab]
		L.MANUAL: recipe = [_hold, _lift, _bank + " before landing"]
		L.NOSE: recipe = [_hold, _lift, _bank + " + aim ↑"]
		L.PIVOT: recipe = [_hold, _lift, "Manual", _pivot]
		L.LINK: recipe = [_hold, _flip, "Manual", _exit]
		L.SLAPPY: recipe = [_push, "Roll straight onto the curb"]
		L.CHANGE: recipe = [_hold, "Ride onto the bar", _nose]
		L.FIFTY: recipe = [_hold, _lift, "Land straight"]
		L.SLIDE: recipe = [_hold, _lift, _turn + " for 90°"]
		L.EXIT: recipe = [_hold, "Ride onto the curb", _exit]
		L.CHAIN: recipe = [_hold, _lift, "Manual the gap", _lift]
		L.WALL: recipe = [_hold, _turn + " at the wall"]
		L.QUARTER: recipe = [_push, "Stay straight up the ramp"]
		L.REVERT: recipe = [_hold, "Keep holding through landing"]
		L.SPINE: recipe = [_push, "Hold through the spine"]
		L.FLY_OUT: recipe = [_push, "Hold forward over the lip"]
		L.ACID:
			var both := "Left thumb ↑ + hold right side" if device == Device.TOUCH else _push + " + " + _hold.to_lower()
			recipe = [both, _lift, "Keep pushing"]


func _show(text: String, gesture := Cue.NONE) -> void:
	line = text
	cue = gesture


func update(spot: SkateLesson, sim: PlayerSim) -> void:
	var id := spot.move
	var s := sim.state
	var airborne := s.is_airborne()
	gold = spot.in_gold() and not airborne
	if spot.elapsed == 0:
		var start := Cue.PUSH if id in [L.BRAKE, L.CARVE, L.SLAPPY, L.QUARTER, L.SPINE, L.FLY_OUT] else Cue.PRESS
		_show("   ›   ".join(recipe), Cue.BOTH if id == L.ACID else start)
		return
	match id:
		L.BRAKE:
			if spot.x < L.STOP.x - 90:
				_show("Keep rolling to the gold")
			else:
				_show(_brake + " in the gold", Cue.BRAKE)
		L.CARVE:
			if s.tangent_velocity.y < -165 or spot.depth < -65:
				_show("Let go and coast between the cones")
			else:
				_show(_turn + " briefly", Cue.RIGHT)
		L.SLAPPY:
			_show("Ride off the end" if spot.mounted else "Roll onto the curb without jumping")
		L.CHANGE:
			if spot.changed:
				_show("Keep holding to the end")
			elif spot.mounted:
				_show(_nose + " and hold", Cue.UP)
			else:
				_show(_hold + " through the cones")
		L.EXIT:
			if airborne:
				_show("Let the board finish the flip")
			elif spot.mounted:
				_show(_exit + " before the curb ends", Cue.FLICK)
			else:
				_show(_hold + " onto the curb")
		L.WALL:
			if spot.mounted:
				_show("Let go of steering and ride it out")
			elif spot.x > 838:
				_show(_turn + " into the wall", Cue.RIGHT)
			else:
				_show("Head for the striped wall")
		L.QUARTER, L.SPINE, L.FLY_OUT:
			_show(_push + " all the way over" if not spot.turned else "Land on the other side")
		L.REVERT:
			_show(_hold + " through the landing")
		L.CHAIN:
			if spot.follow_up:
				_show("Roll off the second rail" if sim.tricks.rails.size() > 1 else
						("Keep the board straight" if airborne else _lift))
			elif spot.mounted:
				_show(_bank + " for a manual", Cue.PRESS if not sim.ollie_pressed else Cue.NONE)
			else:
				_show("Land straight on the first rail" if airborne else _lift)
		L.ACID:
			_show(_push + " into the pipe" if airborne else _lift + " and keep pushing")
		_:
			_jump(spot, sim)


func _jump(spot: SkateLesson, sim: PlayerSim) -> void:
	var id := spot.move
	var s := sim.state
	var run := sim.tricks
	if spot.follow_up:
		if s.is_airborne():
			_show("Let the board finish")
		elif id == L.SWITCH_FLIP:
			_show("Flick → in switch" if device in [Device.TOUCH, Device.TRACKPAD] else
					("Flick right stick →" if device == Device.PAD else "Hold Space + 2, then release"), Cue.FLICK)
		elif id == L.PIVOT:
			_show("Keep holding" if run.turn == TrickRun.Turn.PIVOT else _pivot + " in one sweep", Cue.ARC)
		elif id == L.LINK:
			_show(_exit + " out of the manual", Cue.FLICK)
		else:
			_show("Stay on two wheels to the finish")
	elif spot.mounted:
		_show("Ride off the end")
	elif not s.is_airborne():
		var flip := id in [L.FLIP, L.FLIP_GRAB, L.LINK]
		_show(_flip if flip else _lift, Cue.FLICK if flip else Cue.NONE)
	elif id in [L.SPIN, L.SWITCH_FLIP, L.SLIDE]:
		var goal := 90 if id == L.SLIDE else 180
		if absf(rad_to_deg(s.spin_yaw)) < goal - 31:
			_show(_turn + " for %d°" % goal, Cue.RIGHT)
		else:
			_show("Release the turn")
	elif id in [L.GRAB, L.FLIP_GRAB] and run.last_grab == TrickRun.NONE and run.pending_grab == TrickRun.NONE:
		_show(_grab, Cue.FLICK)
	elif id in [L.MANUAL, L.NOSE, L.PIVOT, L.LINK]:
		if not sim.ollie_pressed:
			_show(_bank + " before landing", Cue.PRESS)
		elif id == L.NOSE:
			_show(_nose + " to land on the nose", Cue.UP)
		else:
			_show("Keep holding as you land")
	else:
		_show("Land straight on the rail" if id == L.FIFTY else "Let the board land")

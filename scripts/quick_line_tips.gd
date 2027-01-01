class_name QuickLineTips
extends RefCounted
## One next move, based on the obstacles and tricks that actually counted.

static func stamps(course: String) -> Array:
	match course:
		BridgeTrial.SPLIT:
			return ["STREET", "BOTH", "MIX"]
		BridgeTrial.RELAY:
			return ["PAIR", "TRIPLE", "SPIN"]
	return ["LINK", "FLIP IN", "FLIP OUT"]


static func task(course: String, marks: int) -> String:
	match course:
		BridgeTrial.SPLIT:
			if not marks & BridgeTrial.STREET:
				return "FLIP FROM RAIL ONE TO THE STREET"
			if not marks & BridgeTrial.BOTH:
				return "LINK BOTH RAILS"
			if not marks & BridgeTrial.MIX:
				return "LAND TWO DIFFERENT FLIPS"
		BridgeTrial.RELAY:
			if not marks & BridgeTrial.PAIR:
				return "LINK THE FIRST TWO RAILS"
			if not marks & BridgeTrial.TRIPLE:
				return "LINK ALL THREE RAILS"
			if not marks & BridgeTrial.SPIN:
				return "ADD A SPIN AND LINK ALL THREE"
		_:
			if not marks & BridgeTrial.LINK:
				return "LINK THE CURB AND RAIL"
			if not marks & BridgeTrial.FLIP_IN:
				return "FLIP ONTO THE RAIL"
			if not marks & BridgeTrial.FLIP_OUT:
				return "FLIP OFF THE RAIL"
	return "ALL THREE MARKS   /   FREESTYLE"


## A free approach can start beside the curb, in reverse or without a jump hold.
static func approach(state: SimState, curb: RailSurface) -> String:
	if not state.is_grounded() or state.falling:
		return ""
	if state.tangent_velocity.x <= 0:
		return "TURN BACK TO THE CURB" if state.tangent_velocity.x < 0 else "PUSH FORWARD"
	var gap := curb.z - state.position.y
	if absf(gap) > RailSurface.CURB_CATCH:
		return "STEER LEFT TO THE CURB" if gap > 0 else "STEER RIGHT TO THE CURB"
	return ""


static func outcome(line: BridgeTrial) -> String:
	if line.timed_out:
		return "TIME’S UP"
	if not line.caught:
		if line.early:
			return "EARLY JUMP"
		return "MISSED THE RAIL" if line.takeoff >= 0 else "PAST THE EDGE"
	if not line.bank:
		return "MISSED THE LANDING"
	if not line.marks:
		return "ONE RAIL" if line.rail_number == 1 else "LINE LANDED"
	match line.course:
		BridgeTrial.SPLIT:
			return "STREET FINISH" if line.marks & BridgeTrial.STREET else "BOTH RAILS"
		BridgeTrial.RELAY:
			return "THREE RAILS" if line.marks & BridgeTrial.TRIPLE else "TWO RAILS"
	return "FLIP IN   /   FLIP OUT" if line.marks == BridgeTrial.ALL else "LINE LANDED"


static func miss_detail(line: BridgeTrial) -> String:
	if line.caught:
		return "Reached rail %d" % line.rail_number
	if line.takeoff < 0:
		return "No jump from the curb" if line.last_jump < 0 else "Reached the curb   /   No jump to the rail"
	if line.early:
		var gap := ceili(line.edge - BridgeTrial.WINDOW - line.takeoff)
		return "%d cm before gold" % gap if gap < 100 else "%.1f m before gold" % (gap / 100.0)
	return "Gold timing   /   %d%% charge" % roundi(line.takeoff_charge * 100.0)


static func mix(first: int, touch: bool, pad: bool) -> String:
	if touch:
		return "Swipe a different way for a Mix bonus."
	var kick := first == TrickRun.Kind.KICKFLIP
	var next := ("Y" if kick else "X") if pad else ("2" if kick else "1")
	return "Hold %s and release for a Mix bonus." % next


static func hint(line: BridgeTrial, touch: bool, pad: bool, goals: bool, marks: int, trackpad := false) -> String:
	if line.timed_out:
		return "Roll forward and land your line in eight seconds."
	if not line.caught:
		if line.early:
			return "Hold longer. Release inside the gold strip."
		if line.last_jump < 0:
			return "Release before the curb ends."
		return "Hold again before landing on the curb. Release in bright gold."
	if not line.bank:
		return "Hold again on the rail. Wait for a full charge."
	if line.repeated_grind() and not goals:
		return "Jump to a new rail or land the exit to grow your multiplier."
	if goals and marks == BridgeTrial.ALL:
		return "All three marks are yours. Try the next course."
	var spin := "Drag on the left while airborne to spin." if touch else "Steer left or right in the air to spin."
	var swipe := touch or trackpad
	match line.course:
		BridgeTrial.SPLIT:
			var street := line.marks & BridgeTrial.STREET
			if not line.marks or (goals and not marks & BridgeTrial.STREET):
				return "Flip off in mint for street. Wait for gold for both rails."
			if street and (not goals or not marks & BridgeTrial.BOTH):
				return "Wait for gold on the first rail to reach the second."
			if not (marks if goals else line.marks) & BridgeTrial.MIX:
				return "Use two different swipes in one line." if swipe else ("Try X in, Y out." if pad else "Try 1 in, 2 out.")
			if not street:
				return "Flip off the first rail in mint for a street record."
		BridgeTrial.RELAY:
			if line.rail_number < 3:
				return "Hold again as you land. Release in gold on each rail."
			if not line.marks:
				return "Link all three without jumping back onto the same rail."
		_:
			var earned := marks if goals else line.marks
			if not earned & BridgeTrial.FLIP_IN:
				return "Swipe up in gold to flip onto the rail." if swipe else ("Hold X to flip onto the rail." if pad else "Hold 1 instead of Space to flip onto the rail.")
			if not earned & BridgeTrial.FLIP_OUT:
				return "Swipe again before the rail ends." if swipe else ("Hold and release Y on the rail." if pad else "Hold and release 2 on the rail to flip out.")
	if not goals and not line.mixed and line.first_flip != TrickRun.NONE:
		return mix(line.first_flip, swipe, pad)
	if not line.names.any(func(part: String): return part.ends_with("°")):
		return spin
	if line.course == BridgeTrial.COURSE and not goals and line.names[0] == "Slappy":
		return "Try a third flip. Mint onto the curb, gold to the rail."
	return "Try a diagonal swipe for a different flip." if swipe else ("Try swapping X and Y." if pad else "Try a different flip with keys 1–8.")

extends RefCounted
## Test feedback against actual contacts and scoring. None of this logic can
## change the banked score or the DS01 inputs.

const FLAT := "ssk 2\nname practice\n---\nlayer 0\nheight 0\n=======@===================================\n"
const DAY := DailySpots.START_DAY
const MEDALS := [100, 500, 1500]


func cases() -> Array:
	return ["targets", "rivals", "bank_on_buzzer", "timeout_in_manual", "lost_on_fall"]


func run() -> bool:
	for method in cases():
		if not call(method):
			return false
	return true


func targets() -> bool:
	var first := DailyChase.new(0, MEDALS)
	var returning := DailyChase.new(100, MEDALS)
	return first.target == 100 and first.gap(100) == 0 and first.medal(100) == 0 \
			and first.medal(499) == 0 and first.medal(500) == 1 and first.medal(1500) == 2 \
			and returning.target == 100 and returning.gap(100) == 1 and returning.gap(101) == 0 \
			and returning.result(100).contains("Tied") and returning.result(101).contains("+1") \
			and returning.result(96).contains("5 to beat 100")


func rivals() -> bool:
	var scores := [{"score": 9900, "name": "Ivy Bee 7A4F"}, {"score": 900, "name": "Mint Cat 4210"},
			{"score": 400, "name": "Sun Owl B182"}, {"score": 100, "name": "Pink Fin 451D"}]
	var next := DailyChase.next_rival(scores, 400)
	if next != scores[1] or not DailyChase.next_rival(scores, 0).is_empty() \
			or not DailyChase.next_rival(scores, 9900).is_empty() or not DailyChase.next_rival([], 400).is_empty():
		return false
	var chase := DailyChase.new(400, MEDALS, next)
	var tied := DailyChase.new(900, MEDALS, next)
	var won := DailyChase.new(901, MEDALS, next)
	return chase.target == 900 and chase.gap(900) == 1 and chase.gap(901) == 0 \
			and chase.result(899).contains("2 to beat Mint Cat 4210") \
			and chase.result(950).contains("Beat Mint Cat 4210 by 50") \
			and tied.rival == next and won.rival.is_empty() and won.target == 901


func bank_on_buzzer() -> bool:
	return _ride(false, false)


func timeout_in_manual() -> bool:
	return _ride(true, false)


func lost_on_fall() -> bool:
	return _ride(true, true)


func _ride(manual: bool, fall: bool) -> bool:
	var sim := PlayerSim.new()
	if not sim.setup_from_text(FLAT):
		return false
	sim.daily_elapsed = 0
	var run := DailyRun.new(DAY)
	var chase := DailyChase.new(0, MEDALS)
	var offered := false
	for i in 90:
		var flip := TrickRun.Kind.KICKFLIP if i == 17 else TrickRun.NONE
		sim.set_input(Vector2.ZERO, false, false, i < 17 or (manual and i > 40), i == 17,
				false, false, false, false, 0.0, flip)
		run.step(sim)
		var contact := sim.tricks.award > 0 or sim.tricks.stance != TrickRun.Stance.RIDE
		chase.observe(sim, contact and not fall)
		if chase.can_land:
			if sim.tricks.progress < TrickRun.CATCH and sim.tricks.active != TrickRun.NONE:
				return false
			offered = offered or chase.status(0) == "LAND FOR BRONZE"
		if contact:
			break
	if not offered:
		return false
	if not manual:
		return sim.tricks.award == 100 and chase.target == 100 and chase.live == 0 \
				and chase.status(100) == "TARGET HIT" and not chase.can_land \
				and chase.tip(100, true, false, "").contains("grab") \
				and DailyRun.valid_replay(run.bank_replay(sim), DAY, 100)
	if sim.tricks.stance != TrickRun.Stance.MANUAL or chase.live <= 100:
		return false
	var dropped := chase.live
	if fall:
		sim.begin_fall()
		run.step(sim)
		chase.observe(sim, true)
	var message := chase.tip(sim.tricks.best_combo, true, false, "")
	return sim.tricks.best_combo == 0 and message.contains(str(dropped)) \
			and message.contains("fall" if fall else "manual") and run.bank_replay(sim).is_empty() \
			and not chase.tip(dropped, true, false, "").contains(str(dropped))

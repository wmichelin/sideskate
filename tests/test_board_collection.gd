extends RefCounted

const MENU := preload("res://scenes/start_menu.tscn")


func cases() -> Array:
	return ["score_rewards", "line_rewards", "closet", "locked_preview"]


func run() -> bool:
	for method in cases():
		if not call(method):
			return false
	return true


func score_rewards() -> bool:
	var records := ParkProgress.new("")
	var look := SkaterLook.new(0, records)
	var decks := look.available_decks()
	if decks != [0, 2, 3, 4, 5, 6] or records.finish_bridge(4999, 0):
		return false
	if not records.finish_bridge(5000, 0) or records.finish_bridge(5500, 0):
		return false
	if BoardGraphics.PANDA not in look.available_decks() or BoardGraphics.MINT in look.available_decks():
		return false
	if records.finish_bridge(7000, 0, BridgeTrial.SPLIT, BridgeTrial.BOTH):
		return false
	if not records.finish_bridge(2100, 0, BridgeTrial.SPLIT, BridgeTrial.STREET):
		return false
	if records.finish_bridge(19999, 0, BridgeTrial.RELAY) or not records.finish_bridge(20000, 0, BridgeTrial.RELAY):
		return false
	look.reward_days = DailyProgress.DECK_DAY
	return look.available_decks() == BoardRack.BOARD_ORDER and look.option_count("Deck") == 10


func line_rewards() -> bool:
	for course in BoardGraphics.PRIZES:
		var progress := ParkProgress.new("")
		var look := SkaterLook.new(0, progress)
		var design: int = BoardGraphics.PRIZES[course]
		if progress.finish_bridge(0, 3, course) or design in look.available_decks():
			return false
		if not progress.finish_bridge(0, 4, course) or design not in look.available_decks():
			return false
		if progress.finish_bridge(30000, 7, course) or look.available_decks().size() != 7:
			return false
	return true


func closet() -> bool:
	var path := "user://test-boards-%d.cfg" % Time.get_ticks_usec()
	var records := ParkProgress.new(path)
	var look := SkaterLook.new(0, records)
	var ok := true
	for deck in BoardGraphics.NAMES.size():
		look.choices.Deck = deck
		if deck not in look.available_decks():
			ok = ok and look.save(path + ".skater") == ERR_INVALID_DATA
			if deck == BoardGraphics.MINT:
				look.reward_days = DailyProgress.DECK_DAY
			else:
				records.finish_bridge(0, BridgeTrial.ALL, BoardGraphics.PRIZES.find_key(deck))
		ok = ok and look.save(path + ".skater") == OK
		var restored := SkaterLook.new(look.reward_days, ParkProgress.new(path))
		restored.read(path + ".skater")
		ok = ok and restored.choices.Deck == deck
	var fresh := SkaterLook.new()
	fresh.read(path + ".skater")
	for suffix in ["", ".bak", ".skater", ".skater.bak"]:
		DirAccess.remove_absolute(path + suffix)
	return ok and fresh.choices.Deck == BoardGraphics.CLASSIC


func locked_preview() -> bool:
	var saved := GameSession.skater_look
	var path := GameSession.skater_path
	var progress := GameSession.progress
	GameSession.progress = ParkProgress.new("")
	GameSession.skater_look = SkaterLook.new(0, GameSession.progress)
	GameSession.skater_path = ""
	var menu = MENU.instantiate()
	(Engine.get_main_loop() as SceneTree).root.add_child(menu)
	menu.get_node("%SkaterButton").pressed.emit()
	var creator: SkaterCreator = menu._creator
	var rider: TitleRider = menu._rider
	rider.turn(51.0)
	rider.set_zoom(1.8)
	creator._tabs[3].pressed.emit()
	creator._boards.get_node("Board6").pressed.emit()
	creator._boards.get_node("Board9").pressed.emit()
	creator._save()
	var ok: bool = creator._save_button.disabled and menu._creator == creator and rider._design == BoardGraphics.KRAKEN
	ok = ok and creator._look.choices.Deck == BoardGraphics.VIPER and GameSession.skater_look.choices.Deck == 0
	creator._tabs[0].pressed.emit()
	ok = ok and not creator._save_button.disabled and rider._design == BoardGraphics.VIPER and rider._rider.visible
	ok = ok and is_equal_approx(rider._yaw, 51.0) and is_equal_approx(rider.zoom, 1.8)
	creator._tabs[3].pressed.emit()
	for i in 12:
		creator._shuffle()
		ok = ok and creator._look.choices.Deck in BoardGraphics.STARTERS
	creator._reset()
	ok = ok and rider._design == BoardGraphics.CLASSIC and not rider._rider.visible
	creator._boards.get_node("Board4").pressed.emit()
	creator.closed.emit()
	ok = ok and rider._rider.visible and rider._design == BoardGraphics.CLASSIC
	menu.free()
	GameSession.skater_path = path
	GameSession.progress = progress
	GameSession.skater_look = saved
	return ok

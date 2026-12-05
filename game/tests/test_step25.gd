extends SceneTree

const SaveGuard := preload("res://tests/test_save_guard.gd")
var failures := 0


func _initialize() -> void:
	SaveGuard.isolate(self, "step25")
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	failures += int(not ok)


func advance(dialogue: CanvasLayer) -> void:
	for i in dialogue._beats.size():
		dialogue._advance()
	await process_frame
	await process_frame


func run() -> void:
	var game := root.get_node("GameManager")
	var save := root.get_node("SaveManager")
	save.record_run({"total_time": 35.0, "baby_time": 0.0, "gold": 15, "level": 4, "kills": 2})
	save.reset_records()
	save.load_data()
	check(save.runs == 0 and save.best_level == 0 and save.best_time == 0.0 and save.history.is_empty() and save.total_gold == 15,
		"Reset clears records and preserves gold after reloading")
	change_scene_to_file("res://scenes/ui/title.tscn")
	await scene_changed
	var buttons: Array = ["%StartButton", "%RecordsButton", "%DisplaySettingsButton"].map(
		func(path): return current_scene.get_node(path).text)
	check(buttons == ["시작하기", "점수 보기", "화면 설정"], "Title offers start, records and display buttons")
	check(current_scene.get_node_or_null("ResetRecords") == null, "Title itself has no reset button")
	current_scene.get_node("%RecordsButton").pressed.emit()
	await process_frame
	var reset := current_scene.find_child("ResetRecords", true, false)
	check(current_scene.get_node("Records")._view == "records" and reset != null and reset.text == "기록 초기화",
		"Records page from the title offers a reset button")
	reset.pressed.emit()
	await process_frame
	check(reset.get_child(0) is ConfirmationDialog and save.total_gold == 15, "Reset asks for confirmation")
	change_scene_to_file("res://scenes/main/main.tscn")
	await scene_changed
	var bosses = current_scene.get_node("FamilyBosses")
	var dog = current_scene.get_node("FrodoRescue")
	current_scene.get_node("EnemySpawner").enabled = false
	var upgrades := current_scene.get_node("UpgradeManager")
	upgrades.config = upgrades.config.duplicate()
	upgrades.config.parent_choice_every = 100
	upgrades.config.baby_choice_every = 100
	game.level = 9
	bosses._physics_process(0.0)
	check(bosses.phase == bosses.Phase.WAITING, "New bosses wait for Frodo's rescue")
	dog.stage = dog.Stage.ALLY
	for i in bosses.ENCOUNTERS.size():
		var entry: Dictionary = bosses.ENCOUNTERS[i]
		game.level = entry.level - 1
		bosses._physics_process(0.0)
		check(bosses.phase == bosses.Phase.WAITING, "%s waits for level %d" % [entry.name, entry.level])
		game.level = entry.level
		bosses._physics_process(0.0)
		check(paused and bosses.phase == bosses.Phase.GUIDE, "%s opens the warning dialogue" % entry.name)
		var warning_art: String = bosses._dialogue._backdrop_path
		check(ResourceLoader.exists(warning_art) and bosses._dialogue._beats.size() == 3, "Boss warning has its own background and three lines")
		await advance(bosses._dialogue)
		bosses._physics_process(0.0)
		check(bosses._hud.visible, "%s provides direction and distance" % entry.name)
		game.current_target.global_position = bosses.marker
		bosses._physics_process(0.0)
		check(paused and bosses.phase == bosses.Phase.FIGHT and not bosses._hud.visible, "Approaching opens encounter dialogue")
		var encounter_art: String = bosses._dialogue._backdrop_path
		check(ResourceLoader.exists(encounter_art) and encounter_art != warning_art
			and bosses._dialogue._beats[1].art == entry.art, "Encounter changes the scene and introduces the correct boss")
		await advance(bosses._dialogue)
		check(is_instance_valid(bosses.boss) and bosses.boss.data.display_name == entry.name, "Dialogue completion spawns the correct boss")
		check(bosses.boss.data.get_meta("art_key") == entry.art
			and ResourceLoader.exists("res://assets/art/first/%s.png" % entry.art), "Boss has its own art in dialogue and combat")
		bosses.boss.take_damage(1000000.0)
		bosses._physics_process(0.0)
		check(paused and bosses.phase == bosses.Phase.REWARD and entry.loot.size() == 3, "Defeat offers three rewards")
		bosses._choose(entry.loot[1])
		bosses._choose(entry.loot[0])
		await process_frame
		await process_frame
		check(not paused and bosses.next_boss == i + 1 and dog.gear.size() == i + 1, "One gear item equips and advances the encounter")
	check(dog.gear_bite > 0.0 and dog.gear_bark_force > 0.0, "Gear changes Frodo's own stats")
	change_scene_to_file("res://scenes/ui/result.tscn")
	await scene_changed
	check(current_scene.get_node("ResetRecords").text == "기록 초기화", "Result displays a reset button")
	quit(1 if failures else 0)

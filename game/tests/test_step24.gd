extends SceneTree

const SaveGuard := preload("res://tests/test_save_guard.gd")
var fails := 0


func _initialize() -> void:
	SaveGuard.isolate(self, "step24")
	run.call_deferred()


func check(value: bool, message: String) -> void:
	print(("PASS " if value else "FAIL ") + message)
	fails += int(not value)


func escape() -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_ESCAPE
	key.pressed = true
	Input.parse_input_event(key)
	var release := key.duplicate() as InputEventKey
	release.pressed = false
	Input.parse_input_event(release)
	await process_frame


func run() -> void:
	var gm := root.get_node("GameManager")
	var save := root.get_node("SaveManager")
	var legacy := ConfigFile.new()
	legacy.set_value("record", "runs", 5)
	legacy.set_value("record", "best_time", 40.0)
	legacy.set_value("record", "best_level", 7)
	legacy.save(save.save_path)
	save.load_data()
	check(save.runs == 5 and save.best_time == 40.0 and save.best_level == 7 and save.history.is_empty(),
		"Older aggregate-only saves retain their records")
	change_scene_to_file("res://scenes/main/main.tscn")
	await scene_changed
	var menu = current_scene.get_node("PauseMenu")
	await escape()
	var time: float = gm.parent_time
	await process_frame
	check(paused and menu._view == "menu" and gm.parent_time == time, "Escape opens pause and freezes survival time")
	menu._show_skills()
	check(paused and menu._view == "skills", "Skills are accessible while paused")
	await escape()
	check(paused and menu._view == "menu", "Escape from a subpage returns to pause")
	await escape()
	check(not paused, "Escape from the pause menu resumes")
	await escape()
	var growth := current_scene.get_node("LevelUpUI")
	current_scene.get_node("ExperienceSystem").debug_level_up()
	await process_frame
	await process_frame
	check(not growth.is_open, "Growth choices wait behind the pause menu")
	await escape()
	await process_frame
	check(growth.is_open, "Queued growth choices open after resuming")
	growth._close()
	await escape()
	menu._go_home()
	await scene_changed
	gm.finish_run()
	check(current_scene.name == "Title" and not paused and save.runs == 5 and save.history.is_empty(),
		"Going home discards the active run and does not add rewards")
	change_scene_to_file("res://scenes/main/main.tscn")
	await scene_changed
	gm.parent_time = 35.0
	gm.kills = 20
	gm.level = 5
	gm.finish_run()
	gm.finish_run()
	check(save.history.size() == 1 and save.runs == 6 and save.history[0].score == 735,
		"A completed attempt is scored and saved only once")
	save.record_run({"total_time": 60.0, "baby_time": 0.0, "gold": 0, "level": 4, "kills": 0})
	save.load_data()
	check(save.history.size() == 2 and save.ranked_runs()[0].attempt == 6,
		"Completed attempts persist and rank by score")
	check(save.ranked_runs("total_time")[0].attempt == 7 and save.best_time == 60.0 and save.best_level == 7,
		"Survival ordering and existing top level are accurate")
	quit(1 if fails else 0)

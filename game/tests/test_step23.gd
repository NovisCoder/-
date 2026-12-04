extends SceneTree

const SaveGuard = preload("res://tests/test_save_guard.gd")
var failed := 0


func _initialize() -> void:
	SaveGuard.isolate(self, "step23")
	_run.call_deferred()


func _run() -> void:
	var gm = root.get_node("GameManager")
	gm.play_opening_next_run = true
	var arena: Node = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(arena)
	current_scene = arena
	await process_frame
	var opening = arena.get_node("OpeningStory")
	_check(paused and not gm.parent.can_process(), "Opening blocks combat")
	_check(opening._picture.texture != null, "Opening displays nursery shot")
	for i in range(opening.SHOTS.size()):
		_check(opening._picture.texture != null, "Opening art shot %d" % (i + 1))
		opening._next_shot()
	_check(opening._prompt.visible and paused and not gm.parent.can_process(), "Start prompt keeps gameplay paused")
	var key := InputEventKey.new()
	key.keycode = KEY_ENTER
	key.pressed = true
	Input.parse_input_event(key)
	await process_frame
	_check(not paused and gm.parent.can_process(), "Enter begins the game")
	quit(1 if failed else 0)


func _check(value: bool, message: String) -> void:
	print(("PASS " if value else "FAIL ") + message)
	failed += int(not value)

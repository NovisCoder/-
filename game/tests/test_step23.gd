extends SceneTree

const SaveGuard = preload("res://tests/test_save_guard.gd")
var failed := 0


func _initialize() -> void:
	SaveGuard.isolate(self, "step23")
	_run.call_deferred()


func _run() -> void:
	var gm = root.get_node("GameManager")
	var title: Node = load("res://scenes/ui/title.tscn").instantiate()
	root.add_child(title)
	current_scene = title
	title.get_node("%StartButton").pressed.emit()
	var opening = title.get_node("OpeningStory")
	_check(paused and current_scene.name == "Title", "Opening is before character selection")
	_check(opening.SHOTS.size() >= 12, "Opening has at least twelve illustrated beats")
	_check(opening._caption.get_theme_constant("line_spacing") >= 12, "Subtitles have readable line spacing")
	opening._toggle_reading_pause()
	opening._process(20.0)
	_check(opening._index == 0, "Reading pause prevents auto-advance")
	opening._toggle_reading_pause()
	opening._process(6.9)
	_check(opening._index == 0, "A subtitle has at least seven seconds to read")
	opening._show_shot()
	for i in range(opening.SHOTS.size()):
		_check(opening._picture.texture != null, "Opening art shot %d" % (i + 1))
		opening._next_shot()
	for i in range(4):
		await process_frame
	_check(current_scene.name == "Lobby" and not paused, "Opening leads to the character lobby")
	current_scene.get_node("%BeginButton").pressed.emit()
	for i in range(4):
		await process_frame
	opening = current_scene.get_node("OpeningStory")
	_check(opening._prompt.visible and not opening._montage.visible and paused and not gm.parent.can_process(),
		"Only the start prompt appears after selection and keeps gameplay paused")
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

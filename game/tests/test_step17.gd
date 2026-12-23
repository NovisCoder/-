extends SceneTree

const SaveGuard = preload("res://tests/test_save_guard.gd")
const DisplaySettings = preload("res://scenes/ui/display_settings.gd")

var failures := 0
var config_path := "user://test_display_%d.cfg" % Time.get_ticks_usec()


func _initialize() -> void:
	SaveGuard.isolate(self, "step17")
	_verify.call_deferred()


func _verify() -> void:
	var title_screen := _open_title()
	for output in [Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(3840, 2160)]:
		root.size = output
		await process_frame
		await process_frame
		var bounds := title_screen.get_viewport_rect()
		var start: Button = title_screen.get_node("%StartButton")
		var settings: Button = title_screen.get_node("%DisplaySettingsButton")
		var records: Button = title_screen.get_node("%RecordsButton")
		var keys: Control = title_screen.get_node("KeyGuide")
		var story: Control = title_screen.get_node("Story")
		var menu := start.get_global_rect().merge(records.get_global_rect()).merge(settings.get_global_rect())
		_check(root.size == output and bounds.encloses(menu)
			and bounds.encloses(keys.get_global_rect()) and bounds.encloses(story.get_global_rect())
			and start.has_focus()
			and not menu.intersects(keys.get_global_rect()) and not menu.intersects(story.get_global_rect())
			and not keys.get_global_rect().intersects(story.get_global_rect()),
			"Title controls fit %d × %d" % [output.x, output.y])

	var available := DisplaySettings.available_resolutions(Vector2i(2560, 1440))
	_check(Vector2i(2560, 1440) in available and Vector2i(3840, 2160) not in available,
		"Window presets exclude unsupported sizes")
	var dialog: DisplaySettings = title_screen.get_node("DisplaySettings")
	dialog._open()
	await process_frame
	_check(dialog.size.y <= 660, "Settings and Apply fit within 720p with room for the title bar")
	_check(dialog.visible and not dialog.resolution.disabled, "Window mode offers a resolution choice")
	dialog.resolution.select(2)
	dialog.confirmed.emit()
	dialog.mode_choice.select(1)
	dialog._update_controls(1)
	_check(dialog.resolution.disabled, "Fullscreen uses the current monitor resolution")
	dialog.confirmed.emit()
	title_screen.free()
	await process_frame

	var reopened := _open_title()
	var stored: DisplaySettings = reopened.get_node("DisplaySettings")
	_check(stored.fullscreen and stored.window_size == Vector2i(1920, 1080),
		"Fullscreen and the previous window resolution persist")
	DirAccess.remove_absolute(config_path)
	print("RESULT fails=", failures)
	quit(1 if failures else 0)


func _open_title() -> Control:
	var title_screen: Control = load("res://scenes/ui/title.tscn").instantiate()
	var settings: DisplaySettings = title_screen.get_node("DisplaySettings")
	settings.settings_path = config_path
	root.add_child(title_screen)
	current_scene = title_screen
	return title_screen


func _check(ok: bool, description: String) -> void:
	print(("PASS " if ok else "FAIL ") + description)
	if not ok:
		failures += 1

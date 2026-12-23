extends AcceptDialog

const SETTINGS_PATH := "user://display.cfg"
const AUTO := Vector2i.ZERO
const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(3840, 2160),
]

var mode_choice := OptionButton.new()
var resolution := OptionButton.new()
var note := Label.new()
var fullscreen := false
var window_size := AUTO
var settings_path := SETTINGS_PATH


func _ready() -> void:
	title = "화면·소리 설정"
	ok_button_text = "적용"
	min_size = Vector2i(340, 180)
	var fields := VBoxContainer.new()
	fields.add_theme_constant_override("separation", 8)
	note.add_theme_color_override("font_color", Color("#523b40"))
	add_child(fields)

	mode_choice.add_item("창 모드")
	mode_choice.add_item("전체 화면")
	_add_field(fields, "표시 모드", mode_choice)
	_add_field(fields, "창 해상도", resolution)
	# 첫 배치 전에도 안내문이 한 글자씩 줄바꿈되어 창이 커지지 않게 한다.
	note.custom_minimum_size.x = 320
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_add_volume_sliders(fields)
	fields.add_child(note)

	get_parent().get_node("%DisplaySettingsButton").pressed.connect(_open)
	mode_choice.item_selected.connect(_update_controls)
	confirmed.connect(_apply_selection)
	visibility_changed.connect(_restore_title_focus)

	var config := ConfigFile.new()
	if config.load(settings_path) == OK:
		fullscreen = config.get_value("display", "fullscreen", false) == true
		var saved = config.get_value("display", "resolution", AUTO)
		if saved is Vector2i and (saved == AUTO or saved in RESOLUTIONS):
			window_size = saved
	_apply_window.call_deferred()


func _add_field(container: VBoxContainer, label_text: String, field: OptionButton) -> void:
	var label := Label.new()
	label.text = label_text
	label.add_theme_color_override("font_color", Color("#462c33"))
	container.add_child(label)
	container.add_child(field)


func _window_limit() -> Vector2i:
	if DisplayServer.get_name() == "headless":
		return RESOLUTIONS.back()
	var screen := get_tree().root.current_screen
	# Leave space for the window border and title bar.
	return (DisplayServer.screen_get_usable_rect(screen).size - Vector2i(24, 70)).max(Vector2i(1, 1))


static func available_resolutions(limit: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = [AUTO]
	for size in RESOLUTIONS:
		if size.x <= limit.x and size.y <= limit.y:
			result.append(size)
	return result


func _open() -> void:
	mode_choice.select(1 if fullscreen else 0)
	resolution.clear()
	var sizes := available_resolutions(_window_limit())
	for size in sizes:
		var label := "자동 (화면에 맞춤)" if size == AUTO else "%d × %d" % [size.x, size.y]
		resolution.add_item(label)
		resolution.set_item_metadata(resolution.item_count - 1, size)
	resolution.select(maxi(0, sizes.find(window_size)))
	_update_controls(mode_choice.selected)
	popup_centered(Vector2i(400, 440))


func _update_controls(index: int) -> void:
	resolution.disabled = index == 1
	note.text = "전체 화면은 모니터의 현재 해상도로 표시합니다." if index == 1 else "현재 모니터에 맞는 창 크기만 표시합니다."


func _apply_selection() -> void:
	fullscreen = mode_choice.selected == 1
	if not fullscreen:
		window_size = resolution.get_selected_metadata()
	var config := ConfigFile.new()
	config.set_value("display", "fullscreen", fullscreen)
	config.set_value("display", "resolution", window_size)
	if config.save(settings_path) != OK:
		push_warning("화면 설정을 저장하지 못했습니다.")
	_apply_window()


func _restore_title_focus() -> void:
	if not visible:
		get_parent().get_node("%DisplaySettingsButton").grab_focus()


func _apply_window() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var window := get_tree().root
	if fullscreen:
		window.mode = Window.MODE_FULLSCREEN
		return
	var usable := DisplayServer.screen_get_usable_rect(window.current_screen)
	var limit := _window_limit()
	var size := window_size
	if size == AUTO or size.x > limit.x or size.y > limit.y:
		var width := mini(3840, mini(limit.x, floori(limit.y * 16.0 / 9.0)))
		size = Vector2i(width, floori(width * 9.0 / 16.0))
	window.mode = Window.MODE_WINDOWED
	window.size = size
	window.position = usable.position + (usable.size - size) / 2


## 소리 크기: 음악·효과음·목소리. 움직이는 즉시 들리고, 창을 닫을 때 저장합니다 (autoload/audio.gd).
func _add_volume_sliders(fields: VBoxContainer) -> void:
	# 테스트가 이 스크립트를 미리 불러올 때도 컴파일되도록 자동 로드를 이름 대신 경로로 찾음
	var audio := get_node("/root/Audio")
	var names := {"Music": "배경 음악", "Sfx": "효과음", "Voice": "목소리"}
	for bus_name in audio.BUSES:
		var label := Label.new()
		label.text = names[bus_name]
		label.add_theme_color_override("font_color", Color("#462c33"))
		fields.add_child(label)
		var slider := HSlider.new()
		slider.name = "Volume" + bus_name
		slider.min_value = 0.0
		slider.max_value = 1.0
		slider.step = 0.05
		slider.value = audio.volume[bus_name]
		slider.custom_minimum_size.x = 280
		slider.value_changed.connect(func(value: float): audio.set_volume(bus_name, value))
		slider.drag_ended.connect(func(_changed: bool): if bus_name == "Sfx": audio.play("ui_confirm"))
		fields.add_child(slider)
	visibility_changed.connect(func(): if not visible: audio.save_volume())

extends CanvasLayer
## Original illustrated opening. The arena is loaded but frozen until Start.

const FONT := preload("res://assets/fonts/NanumGothic-Bold.ttf")
signal completed

const SHOTS := [
	["night", 9.5, "커다란 달이 아기 방 창가에 걸렸어요.\n엄마와 아빠는 잠든 아기의 숨소리를 가만히 들었지요.", 1.04],
	["night", 8.5, "“오늘도 잘 자는구나.” 엄마가 이불을 덮어 주었어요.\n“내일도 씩씩하게 놀자.” 아빠가 조용히 속삭였지요.", 1.08],
	["morning", 8.5, "아침 햇살이 이불 위에 내려앉자,\n아기가 두 눈을 뜨고 방긋 웃었어요.", 1.05],
	["hands", 8.5, "작은 발에 신발을 신기고,\n가족은 나란히 손을 잡고 집을 나섰답니다.", 1.05],
	["play", 8.5, "놀이터에서는 모래 위에 작은 발자국이 남았어요.\n아기는 뒤를 돌아보고는 까르르 웃었지요.", 1.05],
	["mall", 8.5, "백화점에서는 반짝이는 장난감이 손짓하는 것 같았어요.\n아기는 두 손을 높이 뻗었답니다.", 1.07],
	["park", 8.5, "놀이공원에서는 회전목마가 빙글빙글.\n아기의 웃음도 음악을 따라 빙글빙글 돌았어요.", 1.06],
	["risk_handle", 7.0, "그런데 아기가 손을 뻗은 손잡이에는\n무엇이 숨어 있었을까요?", 1.08],
	["risk_sunbeam", 7.0, "햇살 속 먼지가 이리저리 떠다녔어요.\n눈에 보이지 않는 병균도 그 틈에 숨어 있었지요.", 1.08],
	["risk_cough", 7.0, "콜록, 콜록. 가까이서 기침 소리가 들렸어요.\n엄마와 아빠가 동시에 걸음을 멈췄답니다.", 1.08],
	["resolve", 8.5, "엄마와 아빠는 아기의 손을 꼭 잡았어요.\n“우리 아가가 마음껏 웃고 놀 수 있게 지켜 주자.”", 1.09],
	["promise", 8.5, "아기는 두 사람의 손을 꼭 쥐고 발을 내디뎠어요.\n그렇게 세 식구의 모험이 시작되었답니다.", 1.05],
]
var _arena: Node
var _previous_mode: Node.ProcessMode
var _open := false
var _ready_to_play := false
var _before_lobby := false
var _index := 0
var _duration := 0.0
const VOICES := preload("res://scenes/ui/voice_bank.gd")
var _elapsed := 0.0
var _reading_paused := false
var _pause_button: Button
var _zoom_material: ShaderMaterial
var _montage: Control
var _picture: TextureRect
var _caption: Label
var _prompt: Control
var _start: Button


func begin(arena: Node, before_lobby := false, prompt_only := false) -> void:
	_before_lobby = before_lobby
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 15
	_arena = arena
	_previous_mode = arena.process_mode
	arena.process_mode = Node.PROCESS_MODE_DISABLED
	get_tree().paused = true
	_open = true
	get_window().focus_exited.connect(_on_focus_changed.bind(false))
	get_window().focus_entered.connect(_on_focus_changed.bind(true))
	_build()
	if prompt_only:
		_show_prompt()
	else:
		Audio.music("opening")
		_show_shot()


func _build() -> void:
	var base := Control.new()
	add_child(base)
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	base.theme = preload("res://assets/ui_theme.tres")
	_montage = Control.new()
	base.add_child(_montage)
	_montage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_montage.clip_contents = true
	var background := ColorRect.new()
	background.color = Color("#2e202d")
	_montage.add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_picture = TextureRect.new()
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_montage.add_child(_picture)
	_picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_zoom_material = ShaderMaterial.new()
	_zoom_material.shader = preload("res://scenes/ui/opening_zoom.gdshader")
	_picture.material = _zoom_material

	var footer := CenterContainer.new()
	_montage.add_child(footer)
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	footer.offset_top = -151
	footer.offset_bottom = -21
	var plate := PanelContainer.new()
	var surface := StyleBoxFlat.new()
	surface.bg_color = Color(0.22, 0.13, 0.18, 0.79)
	surface.border_color = Color(0.93, 0.77, 0.63, 0.72)
	surface.set_border_width_all(1)
	surface.set_corner_radius_all(18)
	surface.content_margin_left = 32
	surface.content_margin_right = 32
	surface.content_margin_top = 13
	surface.content_margin_bottom = 13
	plate.add_theme_stylebox_override("panel", surface)
	footer.add_child(plate)
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", 9)
	plate.add_child(lines)
	_caption = _make_label("", 28)
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caption.custom_minimum_size.x = 880.0
	_caption.add_theme_constant_override("line_spacing", 13)
	_caption.add_theme_constant_override("outline_size", 0)
	lines.add_child(_caption)
	lines.add_child(_make_label("Enter / Space  ·  다음 장면", 15))
	var skip := Button.new()
	skip.text = "오프닝 건너뛰기  ·  Esc"
	skip.pressed.connect(_show_prompt)
	_montage.add_child(skip)
	skip.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	skip.offset_left = -220
	skip.offset_right = -22
	skip.offset_top = 20
	skip.offset_bottom = 55
	_pause_button = Button.new()
	_pause_button.text = "일시정지"
	_pause_button.pressed.connect(_toggle_reading_pause)
	_montage.add_child(_pause_button)
	_pause_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_pause_button.offset_left = -356
	_pause_button.offset_right = -232
	_pause_button.offset_top = 20
	_pause_button.offset_bottom = 55

	_prompt = ColorRect.new()
	_prompt.color = Color(0.12, 0.09, 0.15, 0.78)
	base.add_child(_prompt)
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	_prompt.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 25)
	center.add_child(stack)
	stack.add_child(_make_label("세상으로부터 우리 아가의 건강을 지켜주세요", 35))
	_start = Button.new()
	_start.text = "게임 시작하기"
	_start.custom_minimum_size = Vector2(230, 55)
	_start.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_start.add_theme_font_size_override("font_size", 24)
	_start.pressed.connect(_finish)
	stack.add_child(_start)
	_prompt.hide()


func _make_label(value: String, size: int) -> Label:
	var label := Label.new()
	label.text = value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", FONT)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", Color("#fff4de"))
	label.add_theme_color_override("font_outline_color", Color("#422735"))
	label.add_theme_constant_override("outline_size", 11)
	return label



func _show_shot() -> void:
	if _index >= SHOTS.size():
		_show_prompt()
		return
	_elapsed = 0.0
	var shot: Array = SHOTS[_index]
	_zoom_material.set_shader_parameter("focus_uv", shot[4] if shot.size() > 4 else Vector2(0.50, 0.48))
	var path := "res://assets/art/first/opening_%s.jpg" % shot[0]
	_picture.texture = load(path) if ResourceLoader.exists(path) else null
	_zoom_material.set_shader_parameter("zoom", 1.0)
	_picture.modulate.a = 0.0
	_caption.text = shot[2]
	# 나레이션이 장면보다 길면 장면을 목소리 길이에 맞춰 늘림
	_duration = maxf(float(shot[1]), Audio.voice(VOICES.opening_path(_index)) + 1.0)
	_sync_voice_pause()


func _process(delta: float) -> void:
	if not _open:
		return
	if not get_tree().paused:
		get_tree().paused = true
	if _ready_to_play or _reading_paused or (DisplayServer.get_name() != "headless" and not get_window().has_focus()):
		return
	_elapsed += delta
	var shot: Array = SHOTS[_index]
	var duration := _duration
	_zoom_material.set_shader_parameter("zoom", lerpf(1.0, float(shot[3]), clampf(_elapsed / duration, 0.0, 1.0)))
	_picture.modulate.a = clampf(minf(_elapsed / 0.72, (duration - _elapsed) / 0.60), 0.0, 1.0)
	if _elapsed >= duration:
		_next_shot()


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not _open or not key:
		return
	get_viewport().set_input_as_handled()
	if not key.pressed or key.echo:
		return
	if not _ready_to_play and (key.keycode == KEY_ESCAPE or key.physical_keycode == KEY_ESCAPE):
		_show_prompt()
	elif key.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE] or key.physical_keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		if _ready_to_play:
			_finish()
		else:
			_next_shot()


func _toggle_reading_pause() -> void:
	_reading_paused = not _reading_paused
	_pause_button.text = "계속 보기" if _reading_paused else "일시정지"
	_sync_voice_pause()


func _sync_voice_pause() -> void:
	_on_focus_changed(DisplayServer.get_name() == "headless" or get_window().has_focus())


func _on_focus_changed(focused: bool) -> void:
	if _open and not _ready_to_play:
		Audio.pause_voice(_reading_paused or not focused)


func _next_shot() -> void:
	_index += 1
	_show_shot()


func _show_prompt() -> void:
	Audio.stop_voice()
	Audio.music("title" if _before_lobby else "play")
	if _before_lobby:
		_ready_to_play = true
		_finish()
		return
	_ready_to_play = true
	_montage.hide()
	_prompt.show()
	_start.grab_focus()


func _finish() -> void:
	if not _open or not _ready_to_play:
		return
	_open = false
	_arena.process_mode = _previous_mode
	get_tree().paused = false
	completed.emit()
	queue_free()

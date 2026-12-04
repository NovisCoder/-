extends CanvasLayer
## Original illustrated opening. The arena is loaded but frozen until Start.

const FONT := preload("res://assets/fonts/NanumGothic-Bold.ttf")
const SHOTS := [
	["night", 3.4, "오늘도 우리 아가가 건강하게 자라기를.", 1.07],
	["play", 2.3, "다음 날, 햇살 아래 놀이터를 달리고", 1.05],
	["mall", 2.1, "백화점에서 마음에 드는 장난감을 발견하고", 1.07],
	["park", 2.1, "놀이공원에서 맘껏 웃었어요.", 1.06],
	["risk", 1.45, "작은 손이 닿는 물건.", 1.24, Vector2(0.33, 0.74)],
	["risk", 1.35, "빛 사이로 떠도는 작은 먼지.", 1.23, Vector2(0.51, 0.42)],
	["risk", 1.55, "그리고 가까이서 들린 기침 소리.", 1.25, Vector2(0.72, 0.30)],
	["resolve", 3.4, "우리 아가를 지켜야 해!", 1.12],
]

var _arena: Node
var _previous_mode: Node.ProcessMode
var _open := false
var _ready_to_play := false
var _index := 0
var _elapsed := 0.0
var _focal := Vector2(0.50, 0.48)
var _montage: Control
var _picture: TextureRect
var _caption: Label
var _prompt: Control
var _start: Button


func begin(arena: Node) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 15
	_arena = arena
	_previous_mode = arena.process_mode
	arena.process_mode = Node.PROCESS_MODE_DISABLED
	get_tree().paused = true
	_open = true
	_build()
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
	_picture.resized.connect(_center_picture)

	var footer := CenterContainer.new()
	_montage.add_child(footer)
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	footer.offset_top = -108
	footer.offset_bottom = -21
	_caption = _make_label("", 29)
	footer.add_child(_caption)
	var skip := Button.new()
	skip.text = "오프닝 건너뛰기  ·  Esc"
	skip.pressed.connect(_show_prompt)
	_montage.add_child(skip)
	skip.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	skip.offset_left = -220
	skip.offset_right = -22
	skip.offset_top = 20
	skip.offset_bottom = 55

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


func _center_picture() -> void:
	_picture.pivot_offset = _picture.size * _focal


func _show_shot() -> void:
	if _index >= SHOTS.size():
		_show_prompt()
		return
	_elapsed = 0.0
	var shot: Array = SHOTS[_index]
	_focal = shot[4] if shot.size() > 4 else Vector2(0.50, 0.48)
	var path := "res://assets/art/first/opening_%s.jpg" % shot[0]
	_picture.texture = load(path) if ResourceLoader.exists(path) else null
	_picture.scale = Vector2.ONE
	_picture.modulate.a = 0.0
	_caption.text = shot[2]
	_center_picture()


func _process(delta: float) -> void:
	if not _open:
		return
	if not get_tree().paused:
		get_tree().paused = true
	if _ready_to_play:
		return
	_elapsed += delta
	var shot: Array = SHOTS[_index]
	var duration: float = shot[1]
	_picture.scale = Vector2.ONE * lerpf(1.0, float(shot[3]), clampf(_elapsed / duration, 0.0, 1.0))
	_picture.modulate.a = clampf(minf(_elapsed / 0.45, (duration - _elapsed) / 0.32), 0.0, 1.0)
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


func _next_shot() -> void:
	_index += 1
	_show_shot()


func _show_prompt() -> void:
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
	queue_free()

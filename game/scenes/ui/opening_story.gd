extends CanvasLayer
## Original illustrated opening. The arena is loaded but frozen until Start.

const FONT := preload("res://assets/fonts/NanumGothic-Bold.ttf")
signal completed

const FAMILY_PLATES := {
	"night": "family_opening_night",
	"morning": "storybook_frame",
	"play": "family_opening_play",
	"mall": "family_opening_mall",
	"park": "family_opening_park",
	"risk_cough": "family_opening_cough",
	"resolve": "family_opening_cough",
	"promise": "family_opening_promise",
}

const SHOTS := [
	["night", 9.5, "커다란 달이 아기 방 창가에 걸렸어요.\n부모는 아기와 함께 창가에 뜬 달을 바라봤지요.", 1.04],
	["night", 8.5, "“오늘도 즐거웠니?” 부모가 나직하게 물었어요.\n“내일도 씩씩하게 놀자.” 조용히 속삭였지요.", 1.08],
	["morning", 8.5, "아침 햇살이 이불 위에 내려앉자,\n아기가 두 눈을 뜨고 방긋 웃었어요.", 1.05],
	["hands", 8.5, "작은 발에 신발을 신기고,\n가족은 나란히 손을 잡고 집을 나섰답니다.", 1.05],
	["play", 8.5, "놀이터에서는 모래 위에 작은 발자국이 남았어요.\n아기는 뒤를 돌아보고는 까르르 웃었지요.", 1.05],
	["mall", 8.5, "백화점에서는 반짝이는 장난감이 손짓하는 것 같았어요.\n아기는 두 손을 높이 뻗었답니다.", 1.07],
	["park", 8.5, "놀이공원에서는 회전목마가 빙글빙글.\n아기의 웃음도 음악을 따라 빙글빙글 돌았어요.", 1.06],
	["risk_handle", 7.0, "그런데 아기가 손을 뻗은 손잡이에는\n무엇이 숨어 있었을까요?", 1.08],
	["risk_sunbeam", 7.0, "햇살 속 먼지가 이리저리 떠다녔어요.\n눈에 보이지 않는 병균도 그 틈에 숨어 있었지요.", 1.08],
	["risk_cough", 7.0, "콜록, 콜록. 가까이서 기침 소리가 들렸어요.\n부모는 아기 곁에서 걸음을 멈췄답니다.", 1.08],
	["resolve", 8.5, "부모는 아기에게 한 걸음 다가왔어요.\n“우리 아가가 마음껏 웃고 놀 수 있게 지켜 주자.”", 1.09],
	["promise", 8.5, "아기는 부모 곁에서 힘차게 발을 내디뎠어요.\n그렇게 우리 가족의 모험이 시작되었답니다.", 1.05],
]
var _arena: Node
var _previous_mode: Node.ProcessMode
var _open := false
var _ready_to_play := false
var _parent_art: Texture2D
var _baby_art: Texture2D
var _index := 0
var _elapsed := 0.0
var _reading_paused := false
var _pause_button: Button
var _zoom_material: ShaderMaterial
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
	_load_family()
	_show_shot()


func _load_family() -> void:
	var art = preload("res://assets/art/game_art.gd")
	var parent_key := "dad" if GameManager.parent_type == GameManager.ParentType.DAD else "mom"
	var baby_key := "son" if GameManager.baby_gender == GameManager.BabyGender.SON else "daughter"
	_parent_art = art.art_texture("%s%d_sprite" % [parent_key, GameManager.parent_variant])
	_baby_art = art.art_texture("%s%d_sprite" % [baby_key, GameManager.baby_variant])
	_zoom_material.set_shader_parameter("parent_art", _parent_art)
	_zoom_material.set_shader_parameter("baby_art", _baby_art)


func _family_rect(texture: Texture2D, center: Vector2, height: float) -> Vector4:
	if texture == null:
		return Vector4.ZERO
	var width := height * texture.get_width() / texture.get_height() * (9.0 / 16.0)
	return Vector4(center.x - width * 0.5, center.y - height, width, height)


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
	surface.bg_color = Color(0.18, 0.10, 0.15, 0.92)
	surface.border_color = Color("#d6aa83")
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
	var family_plate := FAMILY_PLATES.get(shot[0], "") as String
	var path := "res://assets/art/first/opening_%s.jpg" % shot[0]
	if not family_plate.is_empty():
		path = "res://assets/art/first/%s.jpg" % family_plate
	var floor_y := 0.81
	var parent_x := 0.47 if _index % 2 == 0 else 0.55
	var baby_x := parent_x + (0.12 if _index % 2 == 0 else -0.12)
	var show_family := not family_plate.is_empty()
	_zoom_material.set_shader_parameter("parent_rect", _family_rect(_parent_art, Vector2(parent_x, floor_y), 0.38) if show_family else Vector4.ZERO)
	_zoom_material.set_shader_parameter("baby_rect", _family_rect(_baby_art, Vector2(baby_x, floor_y + 0.02), 0.26) if show_family else Vector4.ZERO)
	_zoom_material.set_shader_parameter("family_light", Color("#c7b5d9") if shot[0] == "night" else Color.WHITE)
	_picture.texture = load(path) if ResourceLoader.exists(path) else null
	_zoom_material.set_shader_parameter("zoom", 1.0)
	_picture.modulate.a = 0.0
	_caption.text = shot[2]


func _process(delta: float) -> void:
	if not _open:
		return
	if not get_tree().paused:
		get_tree().paused = true
	if _ready_to_play or _reading_paused or (DisplayServer.get_name() != "headless" and not get_window().has_focus()):
		return
	_elapsed += delta
	var shot: Array = SHOTS[_index]
	var duration: float = shot[1]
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
	completed.emit()
	queue_free()

extends Button
## 선택 로비의 캐릭터 카드: 작은 초상화 자리 + 이름 + 한 줄 소개 + 선택 표시.
## 카드 장식(card_frame.png)과 선택 표시(selected_mark.png)는 assets/lobby/ 에 넣으면 쓰고,
## 없으면 기본 UI 테마 버튼 모양과 '✓ 선택됨' 글자로 표시합니다.
## 키보드: 방향키로 이동, Enter/Space 로 선택.

const Assets = preload("res://scenes/ui/lobby_assets.gd")
const PortraitSlot = preload("res://scenes/ui/portrait_slot.gd")
const FRAME_MARGIN := 24

var portrait := PortraitSlot.new()
var name_label := Label.new()
var blurb_label := Label.new()
var mark_label := Label.new()
var mark_icon := TextureRect.new()


func setup(key: String, title_text: String, blurb: String, group: ButtonGroup) -> void:
	toggle_mode = true
	button_group = group
	focus_mode = Control.FOCUS_ALL
	custom_minimum_size = Vector2(250, 96)
	portrait.key = key
	portrait.display_name = title_text
	portrait.show_file_hint = false
	name_label.text = title_text
	blurb_label.text = blurb
	tooltip_text = blurb


func _ready() -> void:
	var frame := Assets.texture(Assets.CARD_FRAME)
	if frame != null:
		var box := StyleBoxTexture.new()
		box.texture = frame
		box.set_texture_margin_all(FRAME_MARGIN)
		for state in ["normal", "hover"]:
			add_theme_stylebox_override(state, box)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	add_child(margin)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	margin.add_child(row)
	portrait.custom_minimum_size = Vector2(72, 72)
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(portrait)
	var texts := VBoxContainer.new()
	texts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(texts)
	name_label.add_theme_font_size_override("font_size", 22)
	name_label.add_theme_color_override("font_color", Color("#3f2725"))
	blurb_label.add_theme_font_size_override("font_size", 14)
	blurb_label.add_theme_color_override("font_color", Color("#624137"))
	mark_label.text = "✓ 선택됨"
	mark_label.add_theme_font_size_override("font_size", 14)
	mark_label.add_theme_color_override("font_color", Color("#783a2c"))
	for label in [name_label, blurb_label, mark_label]:
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		texts.add_child(label)
	# 선택 표시 그림이 있으면 카드 오른쪽 위에 겹쳐 표시
	mark_icon.texture = Assets.texture(Assets.SELECTED_MARK)
	mark_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mark_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mark_icon.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	mark_icon.offset_left = -40
	mark_icon.offset_bottom = 40
	add_child(mark_icon)
	toggled.connect(_show_mark)
	_show_mark(button_pressed)


func _show_mark(on: bool) -> void:
	var has_icon := mark_icon.texture != null
	mark_icon.visible = on and has_icon
	# 그림이 없을 때만 글자로 표시. 자리는 항상 유지해 카드 높이가 바뀌지 않게 함
	mark_label.modulate.a = 1.0 if on and not has_icon else 0.0

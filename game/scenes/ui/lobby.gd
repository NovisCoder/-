extends Control
## 캐릭터 선택 로비. 타이틀에서 '시작하기'를 누르면 열립니다.
## 부모 2종·아기 2종 카드 중에서 고르면 큰 초상화가 즉시 바뀌고,
## 고른 값은 기존 인터페이스(GameManager.parent_type / baby_gender)로 바로 넘깁니다.
## 선택은 외형과 호칭만 바꾸며 능력치는 같습니다.
## 배경·초상화·카드 장식은 자리만 잡아 두었습니다 (lobby_assets.gd 경로에 파일을 넣으면 적용).
## 키보드: 방향키·Tab 이동, Enter/Space 선택·출발, Esc 타이틀로.

const Assets = preload("res://scenes/ui/lobby_assets.gd")
const PortraitSlot = preload("res://scenes/ui/portrait_slot.gd")
const Card = preload("res://scenes/ui/character_card.gd")
const BOLD := preload("res://assets/fonts/NanumGothic-Bold.ttf")
const MAIN_SCENE := "res://scenes/main/main.tscn"
const TITLE_SCENE := "res://scenes/ui/title.tscn"

## 카드 정보: [초상화 키, 이름, 한 줄 소개]
const PARENTS := {
	GameManager.ParentType.DAD: ["dad", "아빠", "든든한 품으로 지켜요"],
	GameManager.ParentType.MOM: ["mom", "엄마", "포근하게 안아 지켜요"],
}
const BABIES := {
	GameManager.BabyGender.SON: ["son", "아들", "생각보다 씩씩한 꼬마"],
	GameManager.BabyGender.DAUGHTER: ["daughter", "딸", "작지만 겁 없는 꼬마"],
}

var parent_cards := {}
var baby_cards := {}
var parent_portrait := PortraitSlot.new()
var baby_portrait := PortraitSlot.new()
var parent_name := Label.new()
var baby_name := Label.new()
var begin_button := Button.new()
var back_button := Button.new()
var settings_button := Button.new()
var guide := Label.new()
var parent_appearances: Array[Button] = []
var baby_appearances: Array[Button] = []
var _unique_nodes: Array[Node] = []


func _ready() -> void:
	_build()
	_link_focus()
	_select_parent(GameManager.parent_type)
	_select_baby(GameManager.baby_gender)
	begin_button.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not get_node("DisplaySettings").visible:
		get_viewport().set_input_as_handled()
		_on_back()


# ---- 화면 구성 -----------------------------------------------------------------------------------
func _build() -> void:
	var background := TextureRect.new()
	background.name = "Background"
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	background.texture = preload("res://assets/art/game_art.gd").art_texture("storybook_frame", ".jpg")
	if background.texture == null:
		background.texture = Assets.texture(Assets.BACKGROUND)
	add_child(background)
	var shade := ColorRect.new()
	shade.color = Color(0.23, 0.12, 0.17, 0.27)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if background.texture == null:
		var hint := _label("배경 자리: " + Assets.file_name(Assets.BACKGROUND), 13, Color(0.55, 0.6, 0.57))
		hint.name = "BackgroundHint"
		hint.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		hint.offset_left = -360
		hint.offset_right = -12
		hint.offset_top = 8
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		add_child(hint)

	var root_box := VBoxContainer.new()
	root_box.name = "Layout"
	root_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_box.offset_left = 40
	root_box.offset_right = -40
	root_box.offset_top = 20
	root_box.offset_bottom = -22
	root_box.add_theme_constant_override("separation", 10)
	add_child(root_box)

	var heading := _label("우리 아기를 세상으로부터 지켜주세요", 38, Color("#ffdfa0"), true)
	heading.name = "Heading"
	heading.add_theme_color_override("font_outline_color", Color("#4c2f38"))
	heading.add_theme_constant_override("outline_size", 5)
	root_box.add_child(heading)
	var introduction := VBoxContainer.new()
	introduction.add_theme_constant_override("separation", 5)
	introduction.add_child(_label("부모와 아기를 한 명씩 골라 주세요. 외형에 따른 능력 차이는 없어요.", 19, Color("#fff0d8")))
	introduction.add_child(_label("어떤 가족과 함께 외출해볼까요?", 27, Color("#ffdfa0"), true))
	for line in introduction.get_children():
		line.add_theme_color_override("font_outline_color", Color("#4c2f38"))
		line.add_theme_constant_override("outline_size", 4)
	root_box.add_child(introduction)

	var columns := HBoxContainer.new()
	columns.name = "Columns"
	columns.alignment = BoxContainer.ALIGNMENT_CENTER
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 36)
	root_box.add_child(columns)
	columns.add_child(_column("ParentPanel", "부모", parent_portrait, parent_name, PARENTS, parent_cards, ButtonGroup.new(), _select_parent))
	columns.add_child(_column("BabyPanel", "아기", baby_portrait, baby_name, BABIES, baby_cards, ButtonGroup.new(), _select_baby))

	var bar := HBoxContainer.new()
	bar.name = "BottomBar"
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_theme_constant_override("separation", 18)
	root_box.add_child(bar)
	back_button.text = "← 뒤로"
	back_button.custom_minimum_size = Vector2(130, 54)
	back_button.pressed.connect(_on_back)
	_own(back_button, "BackButton")
	bar.add_child(back_button)
	begin_button.text = "이 가족으로 출발!"
	begin_button.custom_minimum_size = Vector2(320, 58)
	begin_button.add_theme_font_override("font", BOLD)
	begin_button.add_theme_font_size_override("font_size", 26)
	begin_button.pressed.connect(_on_begin)
	_own(begin_button, "BeginButton")
	bar.add_child(begin_button)
	settings_button.text = "화면 설정"
	settings_button.custom_minimum_size = Vector2(130, 54)
	_own(settings_button, "DisplaySettingsButton")
	bar.add_child(settings_button)

	guide.text = "방향키·Tab 고르기 · Enter/Space 선택 · Esc 타이틀로     |     게임: 이동 WASD/방향키 · 공격 자동 · 교대 Q"
	guide.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	guide.add_theme_font_size_override("font_size", 15)
	guide.add_theme_color_override("font_color", Color("#fff2df"))
	guide.add_theme_color_override("font_outline_color", Color("#4c2f38"))
	guide.add_theme_constant_override("outline_size", 5)
	_own(guide, "GuideLabel")
	root_box.add_child(guide)

	_register_unique()
	# 기존 화면 설정 창을 그대로 재사용 (%DisplaySettingsButton 에 연결됨)
	var dialog: AcceptDialog = preload("res://scenes/ui/display_settings.gd").new()
	dialog.name = "DisplaySettings"
	dialog.visible = false
	dialog.theme = preload("res://assets/ui_theme.tres")
	add_child(dialog)


func _column(node_name: String, heading: String, portrait: PortraitSlot, name_label: Label, entries: Dictionary,
		cards: Dictionary, group: ButtonGroup, on_select: Callable) -> Control:
	var panel := PanelContainer.new()
	panel.name = node_name
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var style: StyleBoxFlat = get_theme_stylebox("panel", "PanelContainer").duplicate()
	style.bg_color = Color("#fff2df") if node_name == "ParentPanel" else Color("#fce9dc")
	style.bg_color.a = 0.77
	style.content_margin_left = 24
	style.content_margin_right = 24
	style.content_margin_top = 14
	style.content_margin_bottom = 18
	panel.add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	box.add_child(_label(heading, 20, Color("#714638"), true))
	portrait.custom_minimum_size = Vector2(204, 204)
	portrait.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_own(portrait, node_name.replace("Panel", "Portrait"))
	box.add_child(portrait)
	name_label.add_theme_font_override("font", BOLD)
	name_label.add_theme_font_size_override("font_size", 28)
	name_label.add_theme_color_override("font_color", Color("#462c33"))
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_own(name_label, node_name.replace("Panel", "Name"))
	box.add_child(name_label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(row)
	for key in entries:
		var info: Array = entries[key]
		var card := Card.new()
		card.setup(info[0], info[1], info[2], group)
		_own(card, "%sCard%d" % [node_name.replace("Panel", ""), key])
		card.toggled.connect(_on_card_toggled.bind(on_select, key))
		row.add_child(card)
		cards[key] = card
	var appearances := parent_appearances if node_name == "ParentPanel" else baby_appearances
	var appearance_row := HBoxContainer.new()
	appearance_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(appearance_row)
	var appearance_group := ButtonGroup.new()
	for variant in range(4):
		var button := Button.new()
		button.text = "기본" if variant == 0 else "외형 %d" % (variant + 1)
		button.custom_minimum_size = Vector2(82, 34)
		button.toggle_mode = true
		button.button_group = appearance_group
		button.pressed.connect(_set_appearance.bind(node_name == "ParentPanel", variant))
		_own(button, "%sAppearance%d" % [node_name.replace("Panel", ""), variant])
		appearance_row.add_child(button)
		appearances.append(button)
	return panel


## 방향키 이동 순서를 화면 배치대로 고정: 카드 한 줄(아빠↔엄마↔아들↔딸), 아래 버튼 줄(뒤로↔출발↔화면 설정)
func _link_focus() -> void:
	var row: Array[Control] = [parent_cards[0], parent_cards[1], baby_cards[0], baby_cards[1]]
	var bar: Array[Control] = [back_button, begin_button, settings_button]
	for i in row.size():
		row[i].focus_neighbor_left = row[i].get_path_to(row[maxi(i - 1, 0)])
		row[i].focus_neighbor_right = row[i].get_path_to(row[mini(i + 1, row.size() - 1)])
		row[i].focus_neighbor_top = row[i].get_path_to(row[i])
		row[i].focus_neighbor_bottom = row[i].get_path_to(parent_appearances[0] if i < 2 else baby_appearances[0])
		row[i].focus_next = row[i].get_path_to(row[i + 1] if i + 1 < row.size() else parent_appearances[0])
		row[i].focus_previous = row[i].get_path_to(row[i - 1] if i > 0 else settings_button)
	for i in bar.size():
		bar[i].focus_neighbor_left = bar[i].get_path_to(bar[maxi(i - 1, 0)])
		bar[i].focus_neighbor_right = bar[i].get_path_to(bar[mini(i + 1, bar.size() - 1)])
		bar[i].focus_neighbor_bottom = bar[i].get_path_to(bar[i])
		bar[i].focus_next = bar[i].get_path_to(bar[i + 1] if i + 1 < bar.size() else row[0])
		bar[i].focus_previous = bar[i].get_path_to(bar[i - 1] if i > 0 else baby_appearances[3])
	# 아래 줄에서 위로 가면 현재 선택된 카드로 (뒤로 → 부모, 출발·화면 설정 → 아기)
	var appearances := parent_appearances + baby_appearances
	for i in appearances.size():
		var button: Button = appearances[i]
		button.focus_neighbor_left = button.get_path_to(appearances[maxi(i - 1, 0)])
		button.focus_neighbor_right = button.get_path_to(appearances[mini(i + 1, appearances.size() - 1)])
		button.focus_neighbor_top = button.get_path_to(row[0] if i < 4 else row[2])
		button.focus_neighbor_bottom = button.get_path_to(begin_button)
		button.focus_previous = button.get_path_to(appearances[i - 1] if i > 0 else row[3])
		button.focus_next = button.get_path_to(appearances[i + 1] if i + 1 < appearances.size() else back_button)
	_update_up_targets()


func _update_up_targets() -> void:
	var parent_card: Control = parent_cards[GameManager.parent_type]
	var baby_card: Control = baby_cards[GameManager.baby_gender]
	back_button.focus_neighbor_top = back_button.get_path_to(parent_card)
	begin_button.focus_neighbor_top = begin_button.get_path_to(parent_card)
	settings_button.focus_neighbor_top = settings_button.get_path_to(baby_card)
	for button in parent_appearances:
		button.focus_neighbor_top = button.get_path_to(parent_card)
	for button in baby_appearances:
		button.focus_neighbor_top = button.get_path_to(baby_card)


func _label(text: String, font_size: int, color: Color, bold := false) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if bold:
		label.add_theme_font_override("font", BOLD)
	return label


## %이름 으로 찾을 수 있게 이 씬 소유의 고유 이름으로 등록
func _own(node: Node, node_name: String) -> void:
	node.name = node_name
	_unique_nodes.append(node)


func _register_unique() -> void:
	for node in _unique_nodes:
		node.owner = self
		node.unique_name_in_owner = true


# ---- 선택 ---------------------------------------------------------------------------------------
func _on_card_toggled(on: bool, on_select: Callable, key: int) -> void:
	if on:
		on_select.call(key)


func _select_parent(kind: int) -> void:
	if GameManager.parent_type != kind:
		GameManager.parent_variant = 0
	GameManager.parent_type = kind as GameManager.ParentType
	var info: Array = PARENTS[kind]
	_set_appearance(true, GameManager.parent_variant)
	parent_portrait.display_name = info[1]
	parent_name.text = info[1]
	if not parent_cards[kind].button_pressed:
		parent_cards[kind].button_pressed = true
	if is_node_ready():
		_update_up_targets()


func _select_baby(kind: int) -> void:
	if GameManager.baby_gender != kind:
		GameManager.baby_variant = 0
	GameManager.baby_gender = kind as GameManager.BabyGender
	var info: Array = BABIES[kind]
	_set_appearance(false, GameManager.baby_variant)
	baby_portrait.display_name = info[1]
	baby_name.text = info[1]
	if not baby_cards[kind].button_pressed:
		baby_cards[kind].button_pressed = true
	if is_node_ready():
		_update_up_targets()


func _set_appearance(is_parent: bool, variant: int) -> void:
	if is_parent:
		GameManager.parent_variant = variant
		parent_portrait.key = Assets.appearance_key(PARENTS[GameManager.parent_type][0], variant)
		parent_appearances[variant].set_pressed_no_signal(true)
	else:
		GameManager.baby_variant = variant
		baby_portrait.key = Assets.appearance_key(BABIES[GameManager.baby_gender][0], variant)
		baby_appearances[variant].set_pressed_no_signal(true)


func _on_begin() -> void:
	GameManager.play_opening_next_run = true
	get_tree().change_scene_to_file(MAIN_SCENE)


func _on_back() -> void:
	get_tree().change_scene_to_file(TITLE_SCENE)

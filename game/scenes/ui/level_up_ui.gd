extends CanvasLayer
## 성장 선택 창입니다. 열리면 게임이 일시정지되고, 카드를 고른 뒤 "결정"을 누르면 다시 진행됩니다.
## 부모 카드(4장)와 아기 카드(3장)는 각각 하나씩 골라야 합니다. (해당하는 쪽만 보임)
## 부모가 쓰러질 때는 같은 창을 "유산" 모드로 열어, 아기가 물려받을 것을 하나 고르게 합니다.
## 이 노드는 일시정지 중에도 움직이도록 처리 모드가 "항상(Always)"으로 되어 있습니다.

## 결정했을 때 알림. 고르지 않은 쪽(창에 없던 쪽)은 null.
signal choice_made(parent_choice: UpgradeData, baby_choice: UpgradeData)
## 유산 모드에서 결정했을 때 알림
signal inherit_chosen(card: UpgradeData)

var is_open: bool = false
## 지금 유산 모드로 열려 있는가
var is_inherit: bool = false

const BRANCH_ART := {
	UpgradeData.Branch.HEALTH: "watercolor_heart",
	UpgradeData.Branch.ATTACK: "watercolor_star",
	UpgradeData.Branch.DEFENSE: "watercolor_shield",
	UpgradeData.Branch.GUARD: "watercolor_paw",
	UpgradeData.Branch.SPEED: "storybook_ui_2",
}

const BOLD_FONT := preload("res://assets/fonts/NanumGothic-Bold.ttf")
const ATTACK_NAMES := {
	"p_shot": "기본탄", "b_shot": "기본탄", "p_fan": "다중 발사",
	"p_beam": "관통 광선", "p_orbit": "회전 별", "b_bounce": "연쇄 탄환",
	"b_bubble": "폭발 방울", "b_cry": "범위 공격",
}

@onready var title_label: Label = %TitleLabel
@onready var parent_section: Control = %ParentSection
@onready var parent_cards_box: HBoxContainer = %ParentCards
@onready var baby_section: Control = %BabySection
@onready var baby_cards_box: HBoxContainer = %BabyCards
@onready var inherit_section: Control = %InheritSection
@onready var inherit_label: Label = %InheritLabel
@onready var inherit_cards_box: HFlowContainer = %InheritCards
@onready var hint_label: Label = %HintLabel
@onready var confirm_button: Button = %ConfirmButton

const LobbyAssets = preload("res://scenes/ui/lobby_assets.gd")
var _parent_face: TextureRect
var _baby_face: TextureRect
var _inherit_face: TextureRect
var _parent_header: Label
var _baby_header: Label

var _parent_group: ButtonGroup
var _baby_group: ButtonGroup
var _inherit_group: ButtonGroup


func _ready() -> void:
	visible = false
	confirm_button.pressed.connect(_on_confirm_pressed)
	_parent_header = parent_section.get_node("ParentLabel")
	_baby_header = baby_section.get_node("BabyLabel")
	_parent_face = _add_face(_parent_header, Color("#294967"))
	_baby_face = _add_face(_baby_header, Color("#663d37"))
	_inherit_face = _add_face(inherit_section.get_node("InheritLabel"), Color("#663d37"))


func _add_face(label: Label, color: Color) -> TextureRect:
	var section := label.get_parent()
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	section.add_child(header)
	section.move_child(header, 0)
	var badge := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(13)
	badge.add_theme_stylebox_override("panel", style)
	header.add_child(badge)
	var portrait := TextureRect.new()
	portrait.custom_minimum_size = Vector2(58, 50)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	badge.add_child(portrait)
	label.reparent(header, false)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return portrait


func _refresh_faces() -> void:
	var parent_role := "dad" if GameManager.parent_type == GameManager.ParentType.DAD else "mom"
	var baby_role := "son" if GameManager.baby_gender == GameManager.BabyGender.SON else "daughter"
	_parent_face.texture = LobbyAssets.texture(LobbyAssets.portrait_path(
		LobbyAssets.appearance_key(parent_role, GameManager.parent_variant)))
	_baby_face.texture = LobbyAssets.texture(LobbyAssets.portrait_path(
		LobbyAssets.appearance_key(baby_role, GameManager.baby_variant)))
	_parent_face.texture = _crop_face(_parent_face.texture)
	_baby_face.texture = _crop_face(_baby_face.texture)
	_inherit_face.texture = _baby_face.texture
	_parent_header.text = ("아빠" if parent_role == "dad" else "엄마") + "의 스킬 · 하나 선택"
	_baby_header.text = "아기의 스킬 · 하나 선택"


func _crop_face(source: Texture2D) -> Texture2D:
	if not source:
		return null
	var atlas := AtlasTexture.new()
	atlas.atlas = source
	var size := source.get_size()
	atlas.region = Rect2(size * Vector2(0.22, 0.09), size * Vector2(0.56, 0.56))
	return atlas


## UpgradeManager 가 부릅니다.
func open(level: int, parent_cards: Array[UpgradeData], baby_cards: Array[UpgradeData]) -> void:
	_refresh_faces()
	title_label.text = "레벨 업!  Lv %d" % level
	_parent_group = _fill_cards(parent_cards_box, parent_cards)
	_baby_group = _fill_cards(baby_cards_box, baby_cards)
	parent_section.visible = not parent_cards.is_empty()
	baby_section.visible = not baby_cards.is_empty()
	inherit_section.visible = false
	is_inherit = false
	_show()


## 유산 모드로 엽니다. (UpgradeManager 가 부모가 쓰러질 때 부름)
func open_inherit(parent_word: String, cards: Array[UpgradeData]) -> void:
	_refresh_faces()
	title_label.text = "유산"
	inherit_label.text = "%s가 남긴 것 중 하나를 아기가 물려받아요" % parent_word
	_inherit_group = _fill_cards(inherit_cards_box, cards)
	parent_section.visible = false
	baby_section.visible = false
	inherit_section.visible = true
	is_inherit = true
	_show()


func _show() -> void:
	_update_confirm()
	visible = true
	is_open = true
	get_tree().paused = true  # 게임 일시정지 (적, 시간, 투사체 모두 멈춤)
	_focus_first_card()


func _input(event: InputEvent) -> void:
	if not is_open:
		return
	var key := event as InputEventKey
	if not key or not key.pressed:
		return
	var code := key.physical_keycode if key.physical_keycode != 0 else key.keycode
	var directions := {KEY_W: SIDE_TOP, KEY_A: SIDE_LEFT, KEY_S: SIDE_BOTTOM, KEY_D: SIDE_RIGHT}
	if not directions.has(code):
		return
	get_viewport().set_input_as_handled()
	var focused := get_viewport().gui_get_focus_owner()
	if focused == null or not $Center.is_ancestor_of(focused):
		_focus_first_card()
		return
	var next := focused.find_valid_focus_neighbor(directions[code])
	if next and $Center.is_ancestor_of(next):
		next.grab_focus()


func _focus_first_card() -> void:
	for section in [inherit_cards_box, parent_cards_box, baby_cards_box]:
		if section.is_visible_in_tree() and section.get_child_count() > 0:
			section.get_child(0).grab_focus()
			return


## 카드 버튼들을 새로 만듭니다.
func _fill_cards(box: Container, cards: Array[UpgradeData]) -> ButtonGroup:
	for old in box.get_children():
		box.remove_child(old)
		old.queue_free()
	var group := ButtonGroup.new()
	for data in cards:
		var card := Button.new()
		card.toggle_mode = true
		card.button_group = group
		card.custom_minimum_size = Vector2(210, 144)
		card.set_meta("data", data)
		card.toggled.connect(func(_pressed: bool) -> void: _update_confirm())

		# 카드 안 글자: 방향·단계(작게) / 이름(크게) / 설명
		var content := VBoxContainer.new()
		content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 9)
		content.alignment = BoxContainer.ALIGNMENT_CENTER
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE  # 클릭은 카드(버튼)가 받도록
		content.add_theme_constant_override("separation", 5)
		var step := ("%d단계" % data.tier) if data.tier > 0 else "완료"
		var head_color := Color("#754737")
		if data.effect == UpgradeData.Effect.WEAPON:
			step = "새 무기!" if data.tier == 1 else "무기 Lv %d" % data.tier
			head_color = Color("#754737") if data.tier == 1 else Color("#355967")
		var head := "%s · %s" % [UpgradeData.branch_name(data.branch), step]
		if data.has_meta("head"):  # 유산 카드는 머리글을 따로 가짐
			head = data.get_meta("head")
			head_color = Color("#754737")
		if data.effect == UpgradeData.Effect.WEAPON and not data.has_meta("head"):
			var badge := PanelContainer.new()
			badge.name = "AttackBadge"
			badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
			badge.custom_minimum_size.y = 30
			var ribbon := StyleBoxFlat.new()
			ribbon.bg_color = Color("#9c422e") if data.tier == 1 else Color("#245668")
			ribbon.set_corner_radius_all(9)
			badge.add_theme_stylebox_override("panel", ribbon)
			var action := "새 공격" if data.tier == 1 else "공격 강화"
			badge.add_child(_card_label("%s · %s" % [action, ATTACK_NAMES.get(data.special_id, "무기")], 16, Color("#fff7db"), true))
			content.add_child(badge)
			head = "새 무기 장착" if data.tier == 1 else "Lv.%d → Lv.%d" % [data.tier - 1, data.tier]
		else:
			var artwork := TextureRect.new()
			artwork.texture = preload("res://assets/art/game_art.gd").art_texture(BRANCH_ART[data.branch])
			artwork.custom_minimum_size = Vector2(30, 30)
			artwork.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			artwork.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			artwork.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			artwork.mouse_filter = Control.MOUSE_FILTER_IGNORE
			content.add_child(artwork)
		content.add_child(_card_label(head, 15, head_color, false))
		content.add_child(_card_label(data.title, 21, Color("#462c33"), true))
		content.add_child(_card_label(data.description, 15, Color("#523b40"), false))
		card.add_child(content)
		box.add_child(card)
	return group


func _card_label(text: String, size: int, color: Color, bold: bool) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	if bold:
		label.add_theme_font_override("font", BOLD_FONT)
	return label


func _selected(group: ButtonGroup) -> UpgradeData:
	if group == null:
		return null
	var button := group.get_pressed_button()
	return button.get_meta("data") if button else null


## 고를 것을 다 골랐을 때만 "결정" 버튼을 켭니다.
func _update_confirm() -> void:
	if is_inherit:
		confirm_button.disabled = _selected(_inherit_group) == null
		hint_label.text = "물려받을 것을 하나 고르세요" if confirm_button.disabled else "결정을 누르면 아기의 차례가 시작됩니다"
		if not confirm_button.disabled:
			confirm_button.grab_focus()
		return
	var need_parent := parent_section.visible and _selected(_parent_group) == null
	var need_baby := baby_section.visible and _selected(_baby_group) == null
	confirm_button.disabled = need_parent or need_baby
	if need_parent and need_baby:
		hint_label.text = "부모와 아기의 성장을 하나씩 고르세요"
	elif need_parent:
		hint_label.text = "부모의 성장을 하나 고르세요"
	elif need_baby:
		hint_label.text = "아기의 성장을 하나 고르세요"
	else:
		hint_label.text = "결정을 누르면 게임이 이어집니다"
	if not confirm_button.disabled:
		confirm_button.grab_focus()


func _on_confirm_pressed() -> void:
	if confirm_button.disabled:
		return  # 아직 다 고르지 않음
	if is_inherit:
		var card := _selected(_inherit_group)
		_close()
		inherit_chosen.emit(card)
		return
	var parent_choice := _selected(_parent_group) if parent_section.visible else null
	var baby_choice := _selected(_baby_group) if baby_section.visible else null
	_close()
	choice_made.emit(parent_choice, baby_choice)


func _close() -> void:
	visible = false
	is_open = false
	is_inherit = false
	get_tree().paused = false

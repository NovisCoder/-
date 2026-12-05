extends CanvasLayer
## 정식 게임 화면 표시(HUD)입니다. 값을 "읽기만" 하고, 게임 규칙은 바꾸지 않습니다.
## - 왼쪽 위: 지금 조작하는 캐릭터의 HP 를 크게, 다른 캐릭터를 작게
##     부모 단계: 크게 = 부모, 작게 = 아기("보호받는 중")
##     아기 단계: 크게 = 아기, 작게 = 부모("쓰러짐")
## - 맨 위: 경험치 바 / 가운데 위: 생존 시간, 레벨 / 오른쪽 위: 처치 수, 골드
## - 아래: 부모·아기가 가진 무기와 레벨
## - 부모가 쓰러지는 순간: "이제 아기가 스스로를 지킬 차례!"

const PARENT_COLOR := Color("#86bbc2")
const BABY_COLOR := Color("#efb582")
const DANGER_COLOR := Color("#ec8d87")
const XP_COLOR := Color("#efcf94")

@onready var xp_bar: ProgressBar = %XpBar
@onready var main_name: Label = %MainName
@onready var main_bar: ProgressBar = %MainBar
@onready var main_hp_text: Label = %MainHpText
@onready var main_status: Label = %MainStatus
@onready var sub_name: Label = %SubName
@onready var sub_bar: ProgressBar = %SubBar
@onready var time_label: Label = %TimeLabel
@onready var level_label: Label = %LevelLabel
@onready var swap_button: Button = %SwapButton
@onready var kills_label: Label = %KillsLabel
@onready var gold_label: Label = %GoldLabel
@onready var weapon_lines: RichTextLabel = %WeaponLines
@onready var banner: Label = %Banner

@onready var _ground = get_parent().get_node_or_null("Ground")
var _zone := -1
var _zone_label := Label.new()

var _main_fill: StyleBoxFlat
var _sub_fill: StyleBoxFlat
var _last_weapon_text := ""
const LOBBY_ASSETS = preload("res://scenes/ui/lobby_assets.gd")
var _parent_portrait: Texture2D
var _baby_portrait: Texture2D
var _main_portrait := TextureRect.new()
var _sub_portrait := TextureRect.new()


func _ready() -> void:
	var parent_role := "mom" if GameManager.parent_type == GameManager.ParentType.MOM else "dad"
	var baby_role := "daughter" if GameManager.baby_gender == GameManager.BabyGender.DAUGHTER else "son"
	_parent_portrait = LOBBY_ASSETS.texture(LOBBY_ASSETS.portrait_path(LOBBY_ASSETS.appearance_key(parent_role, GameManager.parent_variant)))
	_baby_portrait = LOBBY_ASSETS.texture(LOBBY_ASSETS.portrait_path(LOBBY_ASSETS.appearance_key(baby_role, GameManager.baby_variant)))
	for portrait in [_main_portrait, _sub_portrait]:
		portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	$Root.add_child(_main_portrait)
	_main_portrait.position = Vector2(14, 19)
	_main_portrait.size = Vector2(62, 78)
	_sub_portrait.custom_minimum_size = Vector2(24, 24)
	var sub_row := sub_name.get_parent()
	sub_row.add_child(_sub_portrait)
	sub_row.move_child(_sub_portrait, 0)
	var badge := TextureRect.new()
	badge.texture = preload("res://assets/art/game_art.gd").art_texture("watercolor_paw")
	badge.custom_minimum_size = Vector2(24, 24)
	badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	badge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var zone_row := HBoxContainer.new()
	zone_row.add_child(badge)
	zone_row.add_child(_zone_label)
	_zone_label.add_theme_font_size_override("font_size", 15)
	_zone_label.add_theme_color_override("font_color", Color("#583930"))
	level_label.get_parent().add_child(zone_row)
	_main_fill = _style_bar(main_bar, PARENT_COLOR, 6)
	_sub_fill = _style_bar(sub_bar, BABY_COLOR, 4)
	_style_bar(xp_bar, XP_COLOR, 0)
	%DebugHint.visible = OS.is_debug_build()
	GameManager.state_changed.connect(_on_state_changed)
	swap_button.pressed.connect(GameManager.swap)


## 막대 모양 꾸미기: 어두운 바탕 + 색 채움
func _style_bar(bar: ProgressBar, color: Color, radius: int) -> StyleBoxFlat:
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.54, 0.39, 0.37, 0.29)
	bg.border_color = Color(0.40, 0.26, 0.25, 0.56)
	bg.set_border_width_all(1)
	bg.set_corner_radius_all(radius)
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(radius)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	return fill


func _process(_delta: float) -> void:
	var parent := GameManager.parent as CharacterBase
	var baby := GameManager.baby as CharacterBase
	if not is_instance_valid(parent) or not is_instance_valid(baby):
		return

	var active := GameManager.current_target
	if _ground and is_instance_valid(active):
		var zone: int = _ground.zone_at(active.global_position)
		if zone != _zone:
			_zone = zone
			_zone_label.text = _ground.ZONE_NAMES[zone]

	var parent_word := "엄마" if GameManager.parent_type == GameManager.ParentType.MOM else "아빠"
	var parent_alive := parent.mode != CharacterBase.Mode.DOWNED
	var alone := GameManager.state == GameManager.State.BABY_ACTIVE or bool(baby.get("is_alone"))
	# 크게: 지금 조작하는 캐릭터 (Q 스왑으로 바뀜). 작게: 다른 캐릭터
	var parent_main: bool = GameManager.controlled == parent or (GameManager.controlled == null and not alone)
	var main: CharacterBase = parent if parent_main else baby
	var sub: CharacterBase = baby if parent_main else parent
	var main_art := _parent_portrait if parent_main else _baby_portrait
	if _main_portrait.texture != main_art:
		_main_portrait.texture = main_art
		_sub_portrait.texture = _baby_portrait if parent_main else _parent_portrait
	_sub_portrait.modulate.a = 0.48 if not parent_alive else 1.0

	if parent_main:
		main_name.text = parent_word
	else:
		main_name.text = "아기 · 혼자 버티는 중" if alone else "아기"
	main_bar.max_value = main.stats.max_hp
	main_bar.value = main.hp
	main_hp_text.text = "%d / %d" % [ceili(main.hp), roundi(main.stats.max_hp)]
	var base_color := PARENT_COLOR if parent_main else BABY_COLOR
	_main_fill.bg_color = DANGER_COLOR if main.hp < main.stats.max_hp * 0.3 else base_color

	var status: Array[String] = []
	if main.shield > 0.0:
		status.append("보호막 %d" % ceili(main.shield))
	if main.get_temp_damage_left() > 0.0:
		status.append("우산 %.0f초" % ceilf(main.get_temp_damage_left()))
	if alone and main.get_invincible_left() > 0.3:
		status.append("무적 %.1f초" % main.get_invincible_left())
	if alone and GameManager.inherited != "":
		status.append("유산: %s" % GameManager.inherited)
	main_status.text = "   ".join(status)
	var cooldown := GameManager.get_swap_cooldown_left()
	swap_button.visible = parent_alive and GameManager.state == GameManager.State.PARENT_ACTIVE
	swap_button.disabled = not GameManager.can_swap()
	swap_button.text = "교대 대기 %.1f초" % cooldown if cooldown > 0.0 else "Q  부모 ↔ 아기 교대"

	# 작게: 다른 캐릭터
	if parent_main:
		sub_name.text = "아기 · 보호받는 중"
		_sub_fill.bg_color = BABY_COLOR
	elif parent_alive:
		sub_name.text = "%s · 동행 중" % parent_word
		_sub_fill.bg_color = PARENT_COLOR
	else:
		sub_name.text = "%s · 쓰러짐" % parent_word
	if parent_main or parent_alive:
		sub_bar.max_value = sub.stats.max_hp
		sub_bar.value = sub.hp
	else:
		sub_bar.max_value = 1.0
		sub_bar.value = 0.0

	# 위쪽 정보
	var total := int(GameManager.parent_time + GameManager.baby_time)
	time_label.text = "%02d:%02d" % [total / 60, total % 60]
	var experience := get_tree().get_first_node_in_group("experience_system")
	if experience:
		level_label.text = "Lv %d" % experience.level
		xp_bar.max_value = experience.xp_needed()
		xp_bar.value = experience.xp
	kills_label.text = "처치 %d" % GameManager.kills
	var gold_text := "골드 %d" % GameManager.get_gold()
	if gold_text != gold_label.text and GameManager.get_gold() > 0:
		Audio.play("gold")
	gold_label.text = gold_text

	_update_weapons(parent, baby, parent_word)


## 아래쪽 무기 줄. 바뀌었을 때만 다시 씀 (매 프레임 새로 쓰면 느려짐)
func _update_weapons(parent: CharacterBase, baby: CharacterBase, parent_word: String) -> void:
	var manager := get_tree().get_first_node_in_group("upgrade_manager")
	if manager == null:
		return
	var lines: Array[String] = []
	for row in [[parent, UpgradeData.Owner.PARENT, parent_word], [baby, UpgradeData.Owner.BABY, "아기"]]:
		var character: CharacterBase = row[0]
		var parts: Array[String] = []
		for w in manager.weapons.values():
			var lv: int = character.get_weapon_level(w)
			# 자기 무기 + 유산으로 물려받은 상대 무기(기본 공격 제외)
			var inherited: bool = w.owner != row[1]
			if inherited and (w.weapon_script == null or lv == 0):
				continue
			if lv > 0:
				parts.append("[color=#%s]●[/color] %s Lv%d%s" % [w.color.to_html(false), w.title, lv, " [color=#ffd27a](유산)[/color]" if inherited else ""])
		var label: String = row[2]
		if character.mode == CharacterBase.Mode.DOWNED or character.mode == CharacterBase.Mode.DEAD:
			label = "[color=#888888]%s (쓰러짐)[/color]" % label
		lines.append("%s   %s" % [label, "    ".join(parts)])
	var text := "\n".join(lines)
	if text != _last_weapon_text:
		_last_weapon_text = text
		weapon_lines.text = text


## 부모가 쓰러지는 순간 가운데에 문구 (2.5초 동안 보였다가 사라짐)
func _on_state_changed(new_state: GameManager.State) -> void:
	if new_state != GameManager.State.BABY_ACTIVE:
		return
	banner.visible = true
	banner.modulate = Color(1, 1, 1, 0)
	banner.scale = Vector2(0.9, 0.9)
	banner.pivot_offset = banner.size / 2.0
	var tween := create_tween()
	tween.tween_property(banner, "modulate:a", 1.0, 0.25)
	tween.parallel().tween_property(banner, "scale", Vector2.ONE, 0.25)
	tween.tween_interval(2.0)
	tween.tween_property(banner, "modulate:a", 0.0, 0.5)
	tween.tween_callback(func() -> void: banner.visible = false)

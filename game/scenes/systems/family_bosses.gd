extends Node2D
## Sequential encounters unlock while the parent is still in the run.

const STORY := preload("res://scenes/ui/frodo_intro.gd")
const FRODO := preload("res://scenes/systems/frodo_rescue.gd")
const THEME := preload("res://assets/ui_theme.tres")
const ART := preload("res://assets/art/game_art.gd")
const ENCOUNTERS := [
	{"level": 9, "base": "dust", "art": "malaria_boss", "name": "말라리아 모기", "clue": "놀이터 구석에서 윙윙 소리가 들려. 프로도와 살펴보자.",
	 "meet": "말라리아 모기다! 날개를 펴면 옆으로 비켜 보자, 아가야.", "hp": 295, "speed": 52, "color": Color("#c68648"),
	 "loot": [["폭신한 목줄", "짖음 범위 +16", "bark_range", 16.0], ["말랑한 고무뼈", "물기 피해 +15%", "bite", 0.15], ["첫 산책 하네스", "프로도 이동 속도 +22", "speed", 22.0]]},
	{"level": 12, "base": "pollen", "art": "hfmd_encounter_boss", "name": "수족구 바이러스", "clue": "모래밭 너머에 동그란 그림자가 숨어 있어. 가까이 가 볼까?",
	 "meet": "수족구 바이러스가 길을 막았어. 돌진하는 쪽을 보고 옆으로 피하자!", "hp": 365, "speed": 63, "color": Color("#de8d67"),
	 "loot": [["소풍 간식 주머니", "선물 재사용 시간 −2초", "fetch", 2.0], ["민들레 방울 목걸이", "짖음 밀치기 +24", "bark_force", 24.0], ["노란 산책 조끼", "프로도 이동 속도 +26", "speed", 26.0]]},
	{"level": 15, "base": "cigarette_smoke", "art": "tobacco_boss", "name": "담배 연기", "clue": "저 멀리 보랏빛 연기가 피어오르고 있어. 바람이 부는 쪽을 따라가 보자.",
	 "meet": "담배 연기가 길을 막았어. 연기 덩어리가 오면 넓게 돌아가자.", "hp": 445, "speed": 68, "color": Color("#91718b"),
	 "loot": [["별무늬 터그 장난감", "물기 피해 +20%", "bite", 0.20], ["삑삑이 공", "짖음 범위 +20", "bark_range", 20.0], ["방울 리드줄", "선물 재사용 시간 −3초", "fetch", 3.0]]},
	{"level": 18, "base": "smog_cloud", "art": "rsv_boss", "name": "RSV 바이러스", "clue": "길 건너에서 푸른 솜털이 둥둥 떠올라. 어디서 오는지 알아보자.",
	 "meet": "RSV 바이러스다! 안개 속에서도 움직이는 방향을 잘 보자.", "hp": 535, "speed": 68, "color": Color("#6aaeb7"),
	 "loot": [["튼튼한 노즈워크 매트", "선물 재사용 시간 −4초", "fetch", 4.0], ["달빛 방울 목걸이", "짖음 밀치기 +36", "bark_force", 36.0], ["구름무늬 씹기 장난감", "물기 피해 +25%", "bite", 0.25]]},
	{"level": 21, "base": "cart", "art": "pneumonia_boss", "name": "폐렴 바이러스", "clue": "저 앞에 자줏빛 먹구름이 낮게 깔렸어. 프로도, 우리와 같이 가자.",
	 "meet": "폐렴 바이러스가 앞으로 다가와! 프로도와 함께 움직이며 빈틈을 찾자.", "hp": 650, "speed": 104, "color": Color("#8774bb"),
	 "loot": [["별빛 산책 하네스", "프로도 이동 속도 +38", "speed", 38.0], ["용감한 코기 터그", "물기 피해 +35%", "bite", 0.35], ["멀리 울리는 인식표", "짖음 범위 +28", "bark_range", 28.0]]},
]

enum Phase { WAITING, GUIDE, FIGHT, REWARD }
var phase := Phase.WAITING
var next_boss := 0
var marker := Vector2.ZERO
var boss: Enemy
var _dialogue: CanvasLayer
var _reward: CanvasLayer
var _clock := 0.0
var _hud := Label.new()
var _hp := ProgressBar.new()

@onready var _arena := get_parent()
@onready var _spawner := _arena.get_node("EnemySpawner")
@onready var _frodo := _arena.get_node("FrodoRescue") as FRODO


func _ready() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 8
	add_child(layer)
	layer.add_child(_hud)
	layer.add_child(_hp)
	_hp.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_hp.offset_left = -155
	_hp.offset_right = 155
	_hp.offset_top = 105
	_hp.offset_bottom = 116
	_hp.show_percentage = false
	_hp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for key in ["background", "fill"]:
		var paint := StyleBoxFlat.new()
		paint.set_corner_radius_all(5)
		paint.bg_color = Color("#532d39") if key == "background" else Color("#e98b88")
		_hp.add_theme_stylebox_override(key, paint)
	_hp.hide()
	_hud.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_hud.offset_left = -210
	_hud.offset_right = 210
	_hud.offset_top = 75
	_hud.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud.add_theme_font_size_override("font_size", 21)
	_hud.add_theme_color_override("font_color", Color("#fff1c7"))
	_hud.add_theme_color_override("font_outline_color", Color("#442530"))
	_hud.add_theme_constant_override("outline_size", 8)
	_hud.hide()


func _physics_process(delta: float) -> void:
	if get_tree().paused:
		return
	if GameManager.state == GameManager.State.GAME_OVER:
		_hud.hide()
		_hp.hide()
		return
	if next_boss >= ENCOUNTERS.size() or is_instance_valid(_dialogue) or is_instance_valid(_reward):
		return
	var target := GameManager.current_target
	if not is_instance_valid(target):
		return
	var event: Dictionary = ENCOUNTERS[next_boss]
	match phase:
		Phase.WAITING:
			if _frodo.stage == FRODO.Stage.ALLY and GameManager.is_parent_active() and not GameManager.is_transitioning and GameManager.level >= event.level:
				marker = target.global_position + Vector2(-570 if target.global_position.x > 0 else 570, -330 if target.global_position.y > 0 else 330)
				phase = Phase.GUIDE
				_story(event.clue)
		Phase.GUIDE:
			var offset: Vector2 = marker - target.global_position
			if offset.length() < 245.0:
				_hud.hide()
				phase = Phase.FIGHT
				_story(event.meet, event.art, _spawn.bind(event))
			else:
				var arrows := ["→", "↘", "↓", "↙", "←", "↖", "↑", "↗"]
				var direction := posmod(roundi(offset.angle() / (PI / 4.0)), arrows.size())
				_hud.text = "%s  %s   ·   %d m" % [arrows[direction], event.name, ceili(offset.length() / 16.0)]
				_hud.show()
		Phase.FIGHT:
			if is_instance_valid(boss):
				_hud.text = "%s   ·   %d / %d HP" % [event.name, ceili(boss.hp), ceili(boss.data.max_hp * boss.hp_multiplier)]
				_hud.show()
				_hp.max_value = boss.data.max_hp * boss.hp_multiplier
				_hp.value = boss.hp
				_hp.show()
		Phase.REWARD:
			_show_reward(event)
	_clock += delta
	queue_redraw()


func _story(line: String, guest := "", after := Callable()) -> void:
	var parent := "엄마" if GameManager.parent_type == GameManager.ParentType.MOM else "아빠"
	var beats: Array[Dictionary] = [
		{"speaker": "아기", "text": "아우! [color=#9b5449]아기가 저쪽을 바라봐요.[/color]", "voice": 2},
		{"speaker": parent, "text": line, "voice": 1},
	]
	if not guest.is_empty():
		beats.append({"speaker": ENCOUNTERS[next_boss].name, "text": "이 길은 쉽게 못 지나갈걸!", "voice": 3, "art": guest})
	_dialogue = STORY.new()
	if after.is_valid():
		_dialogue.finished.connect(after, CONNECT_ONE_SHOT)
	add_child(_dialogue)
	_dialogue.begin(null, _arena, "boss", {}, beats)


func _spawn(event: Dictionary) -> void:
	var seed := load("res://data/enemies/%s.tres" % event.base) as EnemyData
	var data := seed.duplicate() as EnemyData
	data.set_meta("art_key", event.art)
	data.display_name = event.name
	data.max_hp = event.hp
	data.move_speed = event.speed
	data.contact_damage = 17.0 + next_boss * 3.0
	data.radius = 36.0 + next_boss * 2.0
	data.xp_reward = 16 + next_boss * 3
	data.color = event.color
	if data.attack_type == EnemyData.AttackType.RANGED:
		data.keep_distance = 110.0
		data.fire_range = 265.0
	var spawn_point := marker
	var target := GameManager.current_target
	if is_instance_valid(target) and target.global_position.distance_to(spawn_point) < 120.0:
		var away: Vector2 = target.global_position.direction_to(spawn_point)
		spawn_point = target.global_position + (away if away != Vector2.ZERO else Vector2.UP) * 125.0
	boss = _spawner.spawn_at(spawn_point, data)
	if not is_instance_valid(boss):
		phase = Phase.GUIDE
		return
	boss.add_to_group("active_rescue_boss")
	_spawner.set_boss_encounter(true)
	boss.died.connect(_defeated, CONNECT_ONE_SHOT)
	var nameplate := _ink_label(event.name, 16)
	nameplate.add_theme_color_override("font_color", Color("#fff4db"))
	nameplate.add_theme_color_override("font_outline_color", Color("#512a33"))
	nameplate.add_theme_constant_override("outline_size", 7)
	nameplate.position = Vector2(-110, -data.radius * 1.6)
	nameplate.size.x = 220
	boss.add_child(nameplate)


func _defeated(_enemy: Enemy) -> void:
	_spawner.set_boss_encounter(false)
	_hud.hide()
	_hp.hide()
	phase = Phase.REWARD


func _show_reward(event: Dictionary) -> void:
	_reward = CanvasLayer.new()
	_reward.layer = 22
	_reward.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_reward)
	get_tree().paused = true
	var overlay := ColorRect.new()
	overlay.color = Color(0.18, 0.10, 0.16, 0.68)
	overlay.theme = THEME
	_reward.add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	var paper := THEME.get_stylebox("panel", "PanelContainer").duplicate() as StyleBoxFlat
	paper.bg_color = Color("#fff1db")
	paper.content_margin_left = 24
	paper.content_margin_right = 24
	paper.content_margin_top = 22
	paper.content_margin_bottom = 24
	panel.add_theme_stylebox_override("panel", paper)
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	panel.add_child(column)
	column.add_child(_ink_label("%s 격파!" % event.name, 26))
	column.add_child(_ink_label("이번 모험에서 프로도가 사용할 장비를 하나 고르세요.", 17))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	column.add_child(row)
	for option: Array in event.loot:
		var button := Button.new()
		button.custom_minimum_size = Vector2(218, 94)
		button.add_theme_font_size_override("font_size", 17)
		button.text = "%s
%s" % [option[0], option[1]]
		button.pressed.connect(_choose.bind(option))
		row.add_child(button)
	row.get_child(0).grab_focus()


func _choose(option: Array) -> void:
	if phase != Phase.REWARD or not is_instance_valid(_reward):
		return
	_frodo.equip_gear({"title": option[0], "detail": option[1], "stat": option[2], "amount": option[3]})
	phase = Phase.WAITING
	next_boss += 1
	_reward.hide()
	_reward.queue_free()
	get_tree().paused = false
	_arena.get_node("UpgradeManager").call_deferred("_open_next")


func is_showing_reward() -> bool:
	return is_instance_valid(_reward) and _reward.visible and phase == Phase.REWARD


func _ink_label(value: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color("#462c33"))
	return label


func _draw() -> void:
	if phase == Phase.GUIDE:
		var radius := 38.0 + 5.0 * sin(_clock * 5.0)
		draw_circle(marker, radius + 10, Color(1.0, 0.78, 0.38, 0.16), true, -1.0, true)
		draw_arc(marker, radius, 0, TAU, 48, Color("#ffdd8a"), 4.0, true)
	elif phase == Phase.FIGHT and is_instance_valid(boss):
		draw_arc(boss.global_position, boss.data.radius * 1.18, 0, TAU, 48,
			Color(ENCOUNTERS[next_boss].color, 0.82), 4.0, true)

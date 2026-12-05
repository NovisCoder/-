extends Node2D
## One rescue per run. Frodo is a visual ally with no hurtbox.

const Art = preload("res://assets/art/game_art.gd")
const BOSS := preload("res://data/enemies/influenza_boss.tres")
const RESCUE_LEVEL := 6
const FETCH_COOLDOWN := 20.0
const GIFTS := ["별 리본", "포근한 코트", "작은 운동화", "달 모양 장난감"]
enum Stage { WAITING, TRAPPED, FOUND, FIGHT, REUNION, SKILLS, ALLY }
enum Skill { NONE, BARK, BITE }

var stage := Stage.WAITING
var intro_enabled := true
var intro_pending := false
var intro: CanvasLayer
var skill := Skill.NONE
var fetch_enabled := false
var gear: Array[Dictionary] = []
var gear_speed := 0.0
var gear_bite := 0.0
var gear_bark_range := 0.0
var gear_bark_force := 0.0
var gear_fetch_reduction := 0.0
var fetch_remaining := 0.0
var away_remaining := 0.0
var rescue_point := Vector2.ZERO
var boss: Enemy
var dog := Sprite2D.new()
var _clock := 0.0
var _alert_left := 0.0
var _boss_panel: Control
var _boss_bar: ProgressBar
var _boss_text: Label
var _warning: Label
var _alert: Label
var _pending_gift := {}
var _wander_offset := Vector2(40, 60)
var _wander_left := 0.0
var _wander_step := 0
var _fetch_direction := Vector2.RIGHT
var _action_timer := 0.0
var _ring := 0.0
var _message := ""
var _message_timer := 0.0
var _interface: Control
var _status: Label
var _buttons: Array[Button] = []
var _gifts: Array[String] = []
var _whistle := AudioStreamPlayer.new()
var _rattle := AudioStreamPlayer.new()

@onready var _main := get_parent()
@onready var _spawner = _main.get_node("EnemySpawner")


func _ready() -> void:
	dog.z_index = 3
	dog.visible = false
	add_child(dog)
	_whistle.stream = _make_bark()
	add_child(_whistle)
	_rattle.stream = _make_rattle()
	_rattle.volume_db = -14.0
	add_child(_rattle)
	_main.get_node("ExperienceSystem").leveled_up.connect(_on_level)
	_build_ui()


func _on_level(value: int) -> void:
	if intro_enabled and value >= RESCUE_LEVEL and stage == Stage.WAITING and not is_instance_valid(intro):
		intro_pending = true


func _start_intro() -> void:
	intro_pending = false
	_open_scene("intro", _start_rescue)


func _open_scene(chapter: String, done: Callable, gift: Dictionary = {}) -> void:
	intro = preload("res://scenes/ui/frodo_intro.gd").new()
	intro.finished.connect(done, CONNECT_ONE_SHOT)
	add_child(intro)
	intro.begin(_whistle.stream, _main, chapter, gift)


func _start_rescue() -> void:
	stage = Stage.TRAPPED
	var target := GameManager.current_target
	var center: Vector2 = target.global_position if is_instance_valid(target) else Vector2.ZERO
	rescue_point = Vector2(clampf(center.x + (660.0 if center.x < 0.0 else -660.0), -1600.0, 1600.0),
		clampf(center.y + (390.0 if center.y < 0.0 else -390.0), -1600.0, 1600.0))
	dog.position = rescue_point
	_set_dog("frodo_waiting")
	dog.visible = true
	_whistle.play()
	_notice("어디선가 강아지가 짖어요! 표시를 따라 강아지를 구하러 가요.", 5.0)


func _physics_process(delta: float) -> void:
	if GameManager.state == GameManager.State.GAME_OVER:
		_interface.hide()
		_boss_panel.hide()
		_warning.hide()
		_alert.hide()
		return
	if stage == Stage.WAITING and not is_instance_valid(intro):
		_on_level(GameManager.level)
		if intro_pending and not GameManager.is_transitioning:
			_start_intro()
			return
	_clock += delta
	_message_timer = maxf(0.0, _message_timer - delta)
	_ring = maxf(0.0, _ring - delta)
	var target := GameManager.current_target
	if not is_instance_valid(target):
		return
	_alert_left = maxf(0.0, _alert_left - delta)
	if stage == Stage.TRAPPED and target.global_position.distance_to(rescue_point) < 270.0:
		boss = _spawner.spawn_at(rescue_point + Vector2(0, -95), BOSS)
		if boss:
			stage = Stage.FOUND
			queue_redraw()
			_status.text = ""
			boss.died.connect(_rescue)
			for i in range(3):
				var guard_offset := Vector2.from_angle(TAU * i / 3.0) * 82.0
				_spawner.spawn_at(rescue_point + guard_offset)
			_open_scene("found", _begin_fight)
			return
	elif stage == Stage.FIGHT:
		dog.position = rescue_point + Vector2(sin(_clock * 52.0) * 2.9, cos(_clock * 45.0) * 1.7)
		dog.rotation = sin(_clock * 42.0) * 0.07
	elif stage == Stage.REUNION and not is_instance_valid(intro):
		_open_scene("reunion", _finish_reunion)
		return
	elif stage == Stage.SKILLS and not is_instance_valid(intro):
		_open_scene("skills", _join)
		return
	elif stage == Stage.ALLY:
		if not _pending_gift.is_empty() and not is_instance_valid(intro):
			var gift := _pending_gift
			_pending_gift = {}
			_open_scene("gift", _gift_seen, gift)
			return
		_follow(target, delta)
	_update_ui(target)
	if stage != Stage.WAITING:
		queue_redraw()


func _begin_fight() -> void:
	boss.add_to_group("active_rescue_boss")
	_spawner.set_boss_encounter(true)
	_add_boss_nameplate()
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if enemy != boss and enemy.global_position.distance_to(boss.global_position) < 220.0:
			enemy.apply_knockback(boss.global_position.direction_to(enemy.global_position) * 475.0)
	stage = Stage.FIGHT
	_alert_left = 3.0
	_set_dog("frodo_scared")


func _add_boss_nameplate() -> void:
	var nameplate := Label.new()
	nameplate.name = "BossNameplate"
	nameplate.text = boss.data.display_name
	nameplate.z_index = 5
	nameplate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nameplate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nameplate.position = Vector2(-104.0, -boss.data.radius * 1.75)
	nameplate.custom_minimum_size.x = 208.0
	nameplate.add_theme_font_override("font", preload("res://assets/fonts/NanumGothic-Bold.ttf"))
	nameplate.add_theme_font_size_override("font_size", 19)
	nameplate.add_theme_color_override("font_color", Color("#fff0c9"))
	nameplate.add_theme_color_override("font_outline_color", Color("#5c2631"))
	nameplate.add_theme_constant_override("outline_size", 9)
	boss.add_child(nameplate)


func _rescue(_enemy: Enemy) -> void:
	_spawner.set_boss_encounter(false)
	stage = Stage.REUNION
	_alert_left = 0.0
	_boss_panel.hide()
	_warning.hide()
	dog.rotation = 0.0
	_set_dog("frodo_happy")


func _finish_reunion() -> void:
	stage = Stage.SKILLS
	_open_scene("skills", _join)


func _join() -> void:
	stage = Stage.ALLY
	_set_dog("frodo")
	_notice("프로도가 가족과 함께해요!", 4.0)

func _follow(target: Node2D, delta: float) -> void:
	fetch_remaining = maxf(0.0, fetch_remaining - delta)
	_action_timer = maxf(0.0, _action_timer - delta)
	if away_remaining > 0.0:
		away_remaining = maxf(0.0, away_remaining - delta)
		if away_remaining > 3.1:
			dog.position += _fetch_direction * delta * 820.0
			dog.flip_h = _fetch_direction.x < 0.0
		elif away_remaining > 0.9:
			dog.hide()
		else:
			dog.show()
			dog.position = (target.global_position + Vector2(50, 25)) + _fetch_direction * away_remaining * 820.0
			dog.flip_h = _fetch_direction.x > 0.0
		if away_remaining == 0.0:
			dog.position = target.global_position + Vector2(50, 25)
			dog.show()
			_deliver_gift()
		return
	if fetch_enabled and fetch_remaining <= 0.0:
		fetch_remaining = maxf(8.0, FETCH_COOLDOWN - gear_fetch_reduction)
		away_remaining = 4.0
		_fetch_direction = Vector2.from_angle(_clock)
		_notice("프로도가 선물을 찾으러 갔어요.", 3.0)
		return
	_wander_left -= delta
	if _wander_left <= 0.0:
		_wander_step += 1
		_wander_left = 0.65 + float(_wander_step % 4) * 0.22
		var radius := 53.0 if skill == Skill.BARK else 105.0
		var turn := float(posmod(_wander_step * 137, 360)) * PI / 180.0
		_wander_offset = Vector2.from_angle(turn) * radius * (0.48 + float(_wander_step % 5) * 0.12)
	var destination := target.global_position + _wander_offset
	var victim: Enemy = null
	if skill == Skill.BITE:
		victim = _nearest(target.global_position, 190.0)
		if victim:
			destination = victim.global_position
	var previous := dog.position
	dog.position = previous.move_toward(destination, (255.0 + gear_speed) * delta)
	if absf(dog.position.x - previous.x) > 0.5:
		dog.flip_h = dog.position.x < previous.x
	dog.rotation = sin(_clock * 21.0) * 0.095
	if _action_timer > 0.0:
		return
	if skill == Skill.BARK:
		var hit := false
		for enemy in get_tree().get_nodes_in_group("enemies"):
			if enemy.global_position.distance_to(dog.position) <= 92.0 + gear_bark_range:
				enemy.apply_knockback(dog.position.direction_to(enemy.global_position) * (120.0 + gear_bark_force))
				hit = true
		if hit:
			_ring = 0.28
			_whistle.play()
			_action_timer = 1.45
	elif victim and dog.position.distance_to(victim.global_position) <= 34.0:
		var baby := GameManager.baby as CharacterBase
		if is_instance_valid(baby):
			victim.take_damage(baby.stats.attack_damage * (1.0 + gear_bite))
			_ring = 0.18
			_action_timer = 1.25


func equip_gear(item: Dictionary) -> void:
	gear.append(item)
	var amount: float = item.amount
	match item.stat:
		"speed": gear_speed += amount
		"bite": gear_bite += amount
		"bark_range": gear_bark_range += amount
		"bark_force": gear_bark_force += amount
		"fetch": gear_fetch_reduction += amount


func _nearest(point: Vector2, radius: float) -> Enemy:
	var closest: Enemy
	var best := radius * radius
	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Enemy
		if not enemy or enemy.is_dying():
			continue
		var distance := point.distance_squared_to(enemy.global_position)
		if distance < best:
			best = distance
			closest = enemy
	return closest


func _deliver_gift() -> void:
	var roll := randf()
	var gift := ""
	var art := "frodo_ui_2"
	var baby := GameManager.baby as CharacterBase
	if roll < 0.24 and is_instance_valid(baby):
		baby.heal_fraction(0.24)
		_rattle.play()
		art = "frodo_gift_0"
		gift = "딸랑이 · 기분이 좋아져 최대 체력의 24% 회복"
	elif roll < 0.42 and is_instance_valid(baby):
		baby.add_stat("attack_damage", 2.0)
		art = "frodo_gift_1"
		gift = "아빠 핸드폰 · 신이 나서 아기 공격력 +2"
	elif roll < 0.57 and is_instance_valid(baby):
		baby.multiply_stat("damage_taken_multiplier", 0.95)
		art = "frodo_gift_2"
		gift = "폭신한 무릎 보호대 · 받는 피해 5% 감소"
	elif roll < 0.68 and is_instance_valid(baby):
		baby.multiply_stat("move_speed", 1.05)
		art = "frodo_gift_3"
		gift = "삑삑이 신발 · 아기 이동 속도 +5%"
	else:
		gift = GIFTS[randi_range(0, GIFTS.size() - 1)]
	_gifts.append(gift)
	var parts := gift.split(" · ", false, 1)
	_pending_gift = {"name": parts[0], "effect": parts[1] if parts.size() > 1 else "꾸미기 선물 · 전투 능력치 변화 없음", "art": art}


func _gift_seen() -> void:
	_notice("프로도의 선물을 받았어요!", 2.6)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not key or not key.pressed or key.echo or stage != Stage.ALLY:
		return
	match key.physical_keycode:
		KEY_J: _toggle(0)
		KEY_K: _toggle(1)
		KEY_L: _toggle(2)
		_: return
	get_viewport().set_input_as_handled()


func _toggle(index: int) -> void:
	if stage != Stage.ALLY:
		return
	if index == 2:
		fetch_enabled = not fetch_enabled
	else:
		var next := (index + 1) as Skill
		skill = Skill.NONE if skill == next else next


func _set_dog(key: String) -> void:
	dog.texture = Art.art_texture(key)
	if dog.texture:
		dog.scale = Vector2.ONE * (67.0 / maxf(dog.texture.get_width(), dog.texture.get_height()))


func _notice(message: String, duration: float) -> void:
	_message = message
	_message_timer = duration


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 4
	add_child(layer)
	_interface = CenterContainer.new()
	layer.add_child(_interface)
	_interface.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_interface.offset_top = -122
	_interface.offset_bottom = -49
	_interface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_interface.theme = preload("res://assets/ui_theme.tres")
	var column := VBoxContainer.new()
	_interface.add_child(column)
	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_color_override("font_color", Color("#fff4df"))
	_status.add_theme_color_override("font_outline_color", Color("#472c28"))
	_status.add_theme_constant_override("outline_size", 8)
	column.add_child(_status)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(row)
	for i in range(3):
		var button := Button.new()
		button.icon = Art.art_texture("frodo_ui_%d" % i)
		button.add_theme_constant_override("icon_max_width", 35)
		button.add_theme_font_size_override("font_size", 17)
		button.custom_minimum_size = Vector2(180, 42)
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(_toggle.bind(i))
		row.add_child(button)
		_buttons.append(button)
	_interface.hide()
	_build_boss_hud(layer)
	_alert = Label.new()
	_alert.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_alert.add_theme_font_override("font", preload("res://assets/fonts/NanumGothic-Bold.ttf"))
	_alert.add_theme_font_size_override("font_size", 34)
	_alert.add_theme_color_override("font_color", Color("#fff3d3"))
	_alert.add_theme_color_override("font_outline_color", Color("#632c33"))
	_alert.add_theme_constant_override("outline_size", 12)
	_alert.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_alert)
	_alert.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_alert.offset_top = 151
	_alert.offset_bottom = 209
	_alert.hide()


func _build_boss_hud(layer: CanvasLayer) -> void:
	var panel := VBoxContainer.new()
	layer.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	panel.offset_left = -215
	panel.offset_right = 215
	panel.offset_top = 13
	panel.add_theme_constant_override("separation", 4)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_panel = panel
	get_viewport().size_changed.connect(_position_boss_hud)
	_position_boss_hud()
	_boss_text = Label.new()
	_boss_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boss_text.add_theme_font_size_override("font_size", 20)
	_boss_text.add_theme_color_override("font_outline_color", Color("#4e2228"))
	_boss_text.add_theme_constant_override("outline_size", 8)
	panel.add_child(_boss_text)
	_boss_bar = ProgressBar.new()
	_boss_bar.custom_minimum_size.y = 12
	_boss_bar.show_percentage = false
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("#54242c")
	bg.set_corner_radius_all(8)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("#f27b83")
	fill.set_corner_radius_all(8)
	_boss_bar.add_theme_stylebox_override("background", bg)
	_boss_bar.add_theme_stylebox_override("fill", fill)
	panel.add_child(_boss_bar)
	_warning = Label.new()
	_warning.text = "%s 등장!" % BOSS.display_name
	_warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_warning.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_warning.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_warning.add_theme_font_override("font", preload("res://assets/fonts/NanumGothic-Bold.ttf"))
	_warning.add_theme_font_size_override("font_size", 61)
	_warning.add_theme_color_override("font_color", Color("#fff2cb"))
	_warning.add_theme_color_override("font_outline_color", Color("#7b2634"))
	_warning.add_theme_constant_override("outline_size", 17)
	layer.add_child(_warning)
	_warning.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_boss_panel.hide()
	_warning.hide()


func _position_boss_hud() -> void:
	var width := get_viewport_rect().size.x
	# On very narrow windows put the bar under the health panel instead of over it.
	_boss_panel.offset_top = 13.0 if width >= 1140.0 else 141.0


func _update_ui(target: Node2D) -> void:
	_interface.visible = stage != Stage.WAITING
	_boss_panel.visible = stage == Stage.FIGHT and is_instance_valid(boss)
	_warning.visible = _boss_panel.visible and _alert_left > 0.0
	if _boss_panel.visible:
		_boss_bar.max_value = boss.data.max_hp * boss.hp_multiplier
		_boss_bar.value = boss.hp
		_boss_text.text = "%s   %d / %d" % [boss.data.display_name, ceili(boss.hp), ceili(_boss_bar.max_value)]
	var basic := "강아지까지 %d m" % roundi(target.global_position.distance_to(rescue_point) / 10.0)
	if stage == Stage.ALLY:
		basic = "프로도 · 선물 %d개" % _gifts.size()
	elif stage == Stage.FIGHT and is_instance_valid(boss):
		basic = "강아지를 지켜 주세요!"
	_status.text = basic
	_alert.visible = _message_timer > 0.0 and not _warning.visible
	_alert.text = _message
	for i in _buttons.size():
		var button := _buttons[i]
		button.visible = stage == Stage.ALLY
		var active := fetch_enabled if i == 2 else int(skill) == i + 1
		button.set_pressed_no_signal(active)
		button.modulate = Color.WHITE
		var color := Color("#472a20") if active else Color("#38252c")
		button.add_theme_color_override("font_color", color)
		button.text = ["J  짖어! 프로도", "K  물어! 프로도", "L  가져와! 프로도"][i]
		if i == 2 and fetch_remaining > 0.0:
			button.text += "  %d초" % ceili(fetch_remaining)


func _draw() -> void:
	if stage == Stage.TRAPPED:
		var target := GameManager.current_target
		if is_instance_valid(target):
			var aim := target.global_position.direction_to(rescue_point)
			var point := target.global_position + aim * minf(145.0, target.global_position.distance_to(rescue_point))
			var pulse := 0.5 + sin(_clock * 8.0) * 0.5
			for i in range(1, 5):
				var dot := target.global_position + aim * minf(25.0 + i * 23.0, target.global_position.distance_to(rescue_point))
				draw_circle(dot, 4.0 + pulse * 3.0, Color(1, 0.83, 0.38, 0.9))
			draw_circle(point, 27.0 + pulse * 5.0, Color(0.38, 0.18, 0.16, 0.78))
			draw_colored_polygon(PackedVector2Array([point + aim * 23, point + aim.rotated(2.45) * 18,
				point + aim.rotated(-2.45) * 18]), Color("#ffe27a"))
		draw_arc(rescue_point, 57.0, 0.0, TAU, 32, Color("#f6ca78"), 3.0, true)
		for i in range(12):
			var petal := Vector2.from_angle(TAU * i / 12.0)
			draw_line(rescue_point + petal * 49, rescue_point + petal * 65, Color("#ad6253"), 4.0, true)
	elif _ring > 0.0:
		draw_arc(dog.position, 30.0 + (0.28 - _ring) * 180.0, 0.0, TAU, 24,
			Color(1.0, 0.73, 0.38, _ring * 2.4), 3.0, true)


func _make_bark() -> AudioStreamWAV:
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate = 16000
	var data := PackedByteArray()
	data.resize(3200 * 2)
	for i in range(3200):
		var t := float(i) / 16000.0
		var envelope := minf(t * 100.0, 1.0) * exp(-t * 24.0)
		var sample := (sin(TAU * (340.0 * t - 560.0 * t * t))
			+ sin(TAU * (610.0 * t - 780.0 * t * t)) * 0.46) * envelope
		data.encode_s16(i * 2, int(sample * 5600.0))
	clip.data = data
	return clip

func _make_rattle() -> AudioStreamWAV:
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate = 16000
	var data := PackedByteArray()
	data.resize(5200 * 2)
	for i in range(5200):
		var t := float(i) / 16000.0
		var pulse := exp(-fmod(t, 0.095) * 75.0) * (1.0 - t / 0.325)
		var sample := sin(TAU * 1200.0 * t) + sin(TAU * 2317.0 * t) * 0.45
		data.encode_s16(i * 2, int(sample * pulse * 4200.0))
	clip.data = data
	return clip

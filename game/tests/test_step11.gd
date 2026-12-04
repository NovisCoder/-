extends SceneTree
# 실제 저장 파일 보호: _initialize 첫 줄에서 테스트 전용 저장 경로로 바꿈 (test_save_guard.gd)
const SaveGuard = preload("res://tests/test_save_guard.gd")
# 속도 점검: 게임 속도 배율, 플레이어 최저 속도, 적·플레이어 실제 이동, 속도형 카드

var frame := 0
var fails := 0
var saved := {}

func _initialize() -> void:
	SaveGuard.isolate(self, "step11")
	var main := (load("res://scenes/main/main.tscn") as PackedScene).instantiate()
	# Keep this fixture's staged scenarios on their original intervals.
	var picker = main.get_node("UpgradeManager")
	picker.config = picker.config.duplicate()
	picker.config.parent_choice_every = 5
	picker.config.baby_choice_every = 10
	main.result_delay = 9999.0
	root.add_child(main)
	current_scene = main

func gm(): return root.get_node("GameManager")
func p(): return current_scene.get_node("World/Parent")
func b(): return current_scene.get_node("World/Baby")
func sp(): return current_scene.get_node("EnemySpawner")
func um(): return current_scene.get_node("UpgradeManager")
func ui(): return current_scene.get_node("LevelUpUI")
func cards(box: String) -> Array: return ui().get_node("%" + box).get_children().filter(func(c): return not c.is_queued_for_deletion())

func make(pos: Vector2, path: String) -> Node2D:
	var d: EnemyData = (load(path) as EnemyData).duplicate()
	d.max_hp = 999999.0
	d.contact_damage = 0.0
	var e: Node2D = (load("res://scenes/enemies/enemy.tscn") as PackedScene).instantiate()
	e.data = d
	e.global_position = pos
	current_scene.get_node("World/Enemies").add_child(e)
	return e

func key(code: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new(); ev.physical_keycode = code; ev.keycode = code; ev.pressed = pressed
		Input.parse_input_event(ev)

func check(name: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + name)
	if not ok: fails += 1

func near(a: float, b: float, tol: float) -> bool: return absf(a - b) <= tol

func _physics_process(_delta: float) -> bool:
	if current_scene:
		var rescue := current_scene.get_node_or_null("FrodoRescue")
		if rescue:
			rescue.intro_enabled = false
	frame += 1
	root.get_node("GameManager").transition_effect_time = 0.0  # 전환 연출은 test_step15 에서 따로 점검
	if current_scene and current_scene.get_node_or_null("GriefPopup"): current_scene.get_node("GriefPopup").enabled = false
	root.get_node("GameManager").grief_stat_factor = 1.0  # 슬픔(-20%%)은 test_step14 에서 따로 점검
	var _um = current_scene.get_node_or_null("UpgradeManager") if current_scene else null
	if _um: _um.inheritance_enabled = false  # 이 테스트는 유산 창 없이 (유산은 test_step13)
	match frame:
		3:
			sp().enabled = false
			p().stats.attack_range = 1.0
			b().stats.attack_range = 1.0
			check("시작 게임 속도 0.6", near(gm().pace, 0.6, 0.01))
			check("가장 빠른 적 기본 속도 110 (감기 바이러스)", sp().fastest_enemy_speed() == 110.0)
			check("플레이어 최저 속도 = 110×0.6×1.03 ≈ 68", near(gm().min_player_speed, 110.0 * 0.6 * 1.03, 0.5))
			check("시작 부모 속도 = 200×0.6 = 120", near(p().get_move_speed(), 120.0, 0.5))
			saved["v"] = make(p().global_position + Vector2(600, 0), "res://data/enemies/cold_virus.tres")
			saved["v0"] = saved["v"].global_position.distance_to(p().global_position)
			Input.action_press("move_left")
			saved["px"] = p().global_position.x
		63:
			Input.action_release("move_left")
			var moved: float = saved["px"] - p().global_position.x
			check("부모가 1초에 약 120 이동 (%.0f)" % moved, near(moved, 120.0, 6.0))
			saved["v"].queue_free()
		66:
			# 적: 시작 속도 = 110×0.6 = 66
			saved["v"] = make(p().global_position + Vector2(600, 0), "res://data/enemies/cold_virus.tres")
			saved["d0"] = saved["v"].global_position.distance_to(p().global_position)
		126:
			var d: float = saved["d0"] - saved["v"].global_position.distance_to(p().global_position)
			check("감기 바이러스가 1초에 약 66 이동 (%.0f)" % d, near(d, 66.0, 5.0))
			saved["v"].queue_free()
			# 시간을 5분 앞으로
			for i in 5: sp().debug_skip_minute()
		128:
			check("5분: 게임 속도 1.0", near(gm().pace, 1.0, 0.01))
			check("5분: 부모 속도 200", near(p().get_move_speed(), 200.0, 1.0))
			for i in 5: sp().debug_skip_minute()
		130:
			check("10분: 게임 속도 최대 1.4", near(gm().pace, 1.4, 0.01))
			check("10분: 적 속도는 1.06으로 제한", near(gm().enemy_pace, 1.06, 0.01))
			for i in 10: sp().debug_skip_minute()
		132:
			check("20분: 그래도 최대 1.4", near(gm().pace, 1.4, 0.001))
			check("20분: 부모 속도 280", near(p().get_move_speed(), 280.0, 1.0))
			sp().debug_time_offset = 0.0
		134:
			# 아기: 혼자 되면 0.65배 → 110.5×pace, 최저 속도 규칙 없음
			key(KEY_2)
		138:
			# (결정 변경) 혼자 남은 아기는 최저 속도 규칙을 따르지 않음
			check("혼자가 된 아기 = 170×0.65×pace (최저 속도 무시)", near(b().get_move_speed(), 170.0 * 0.65 * gm().pace, 0.1))
			check("혼자가 된 아기는 최저 속도보다 느릴 수 있음 (%.1f < %.1f)" % [b().get_move_speed(), gm().min_player_speed], b().get_move_speed() < gm().min_player_speed)
			for t in [0, 3, 6, 9, 15]:
				sp().debug_time_offset = t * 60.0
				sp()._update_pace()
				if not near(b().get_move_speed(), 170.0 * 0.65 * gm().pace, 0.1): saved["fail_t"] = t
			check("0~15분 내내 아기 속도 = 자기 속도 × 진행 속도", not saved.has("fail_t"))
			sp().debug_time_offset = 0.0
			sp()._update_pace()
			um().apply(load("res://data/upgrades/baby_speed_1.tres"))
			check("아장아장(+15%%) 뒤 아기 속도 = 170×0.65×1.15×pace", near(b().get_move_speed(), 170.0 * 0.65 * 1.15 * gm().pace, 0.1))
			key(KEY_0)
		145:
			var picker = um()
			picker.config = picker.config.duplicate()
			picker.config.parent_choice_every = 5
			picker.config.baby_choice_every = 10
			sp().enabled = false
			# 카드: 부모 Lv 5 → 4장, 마지막이 속도형
			var xp = current_scene.get_node("ExperienceSystem")
			while xp.level < 5: xp.debug_level_up()
		148:
			check("Lv 5: 부모 카드 4장", cards("ParentCards").size() == 4)
			var last: UpgradeData = cards("ParentCards")[3].get_meta("data")
			check("네 번째 카드 '속도형 · 가벼운 발걸음'", last.branch == UpgradeData.Branch.SPEED and last.title == "가벼운 발걸음")
			cards("ParentCards")[3].button_pressed = true
			saved["ps"] = p().stats.move_speed
			ui().get_node("%ConfirmButton").pressed.emit()
		151:
			check("가벼운 발걸음: 부모 이동 속도 수치 ×1.08", near(p().stats.move_speed, saved["ps"] * 1.08, 0.01))
			var xp = current_scene.get_node("ExperienceSystem")
			while xp.level < 10: xp.debug_level_up()
		154:
			check("Lv 10: 부모 4장 + 아기 3장", cards("ParentCards").size() == 4 and cards("BabyCards").size() == 3)
			check("부모 속도형 다음 단계 '날랜 걸음'", cards("ParentCards")[3].get_meta("data").title == "날랜 걸음")
			check("아기 세 번째 카드 '속도형 · 아장아장'", cards("BabyCards")[2].get_meta("data").title == "아장아장")
			check("아기 보호형 2단계는 '포근한 담요' (받는 피해 -15%%)", (load("res://data/upgrades/baby_guard_2.tres") as UpgradeData).title == "포근한 담요")
			cards("ParentCards")[0].button_pressed = true
			cards("BabyCards")[2].button_pressed = true
			ui().get_node("%ConfirmButton").pressed.emit()
			print("RESULT fails=", fails)
			return true
	return false

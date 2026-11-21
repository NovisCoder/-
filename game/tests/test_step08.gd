extends SceneTree
# 실제 저장 파일 보호: _initialize 첫 줄에서 테스트 전용 저장 경로로 바꿈 (test_save_guard.gd)
const SaveGuard = preload("res://tests/test_save_guard.gd")
# 8단계 자동 점검: 유산 3개(1회 발동), 보호막 흡수, 우산 10초, 호통, 우렁찬 울음, 유산 없을 때

var frame := 0
var fails := 0
var saved := {}
var near_p: Node2D; var far_p: Node2D; var cry_near: Node2D; var cry_far: Node2D
var cry_hits := 0

func _initialize() -> void:
	SaveGuard.isolate(self, "step08")
	var main := (load("res://scenes/main/main.tscn") as PackedScene).instantiate()
	main.result_delay = 9999.0
	root.add_child(main)
	current_scene = main

func gm(): return root.get_node("GameManager")
func p(): return current_scene.get_node("World/Parent")
func b(): return current_scene.get_node("World/Baby")
func cfg(): return load("res://data/balance/balance_config.tres")

func make(pos: Vector2, hp: float) -> Node2D:
	var d: EnemyData = (load("res://data/enemies/cold_virus.tres") as EnemyData).duplicate()
	d.move_speed = 0.0
	d.max_hp = hp
	var e: Node2D = (load("res://scenes/enemies/enemy.tscn") as PackedScene).instantiate()
	e.data = d
	e.global_position = pos
	current_scene.get_node("World/Enemies").add_child(e)
	return e

func key(code: Key) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new(); e.physical_keycode = code; e.keycode = code; e.pressed = pressed
		Input.parse_input_event(e)

func check(name: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + name)
	if not ok: fails += 1

func _physics_process(_delta: float) -> bool:
	frame += 1
	root.get_node("GameManager").transition_effect_time = 0.0  # 전환 연출은 test_step15 에서 따로 점검
	if current_scene and current_scene.get_node_or_null("GriefPopup"): current_scene.get_node("GriefPopup").enabled = false
	root.get_node("GameManager").grief_stat_factor = 1.0  # 슬픔(-20%%)은 test_step14 에서 따로 점검
	var _um = current_scene.get_node_or_null("UpgradeManager") if current_scene else null
	if _um: _um.inheritance_enabled = false  # 이 테스트는 유산 창 없이 (유산은 test_step13)
	match frame:
		3:
			current_scene.get_node("EnemySpawner").enabled = false
			check("카드 설명에서 '8단계' 문구 사라짐", not (load("res://data/upgrades/parent_health_3.tres") as UpgradeData).description.contains("8단계"))
			# 업그레이드 경로로 유산·호통 얻기 (카드 고른 것과 같음)
			var um = current_scene.get_node("UpgradeManager")
			for f in ["parent_health_3", "parent_attack_3", "parent_defense_3", "parent_defense_4"]:
				um.apply(load("res://data/upgrades/%s.tres" % f))
			check("부모 특별 능력 4개", p().specials.size() == 4)
			check("아기 특별 능력 없음 (울음은 무기로 옮김)", b().specials.is_empty())
		10:
			# 호통: 부모 옆 튼튼한 적 → 부모가 맞으면 밀려나야 함
			saved["php"] = p().hp
			near_p = make(p().global_position + Vector2(25, 0), 999999.0)
		60:
			check("부모가 맞음", p().hp < saved["php"])
			check("호통: 붙어 있던 적이 밀려남 (25 → %.0f)" % near_p.global_position.distance_to(p().global_position), near_p.global_position.distance_to(p().global_position) > 90.0)
			near_p.queue_free()
		430:
			# 전환: 부모 주변(260 안)에 적 3마리, 밖에 1마리
			saved["e_in"] = [make(p().global_position + Vector2(150, 0), 100.0), make(p().global_position + Vector2(-200, 50), 100.0), make(p().global_position + Vector2(0, 240), 100.0)]
			saved["e_out"] = make(p().global_position + Vector2(400, 0), 100.0)
			for e in saved["e_in"]: saved[e.get_instance_id()] = e.global_position.distance_to(p().global_position)
		432:
			key(KEY_2)
		436:
			check("전환됨", gm().get_state_name() == "BABY_ACTIVE")
			check("마지막 포옹: 아기 보호막 20", b().shield == 20.0)
			check("남겨진 우산: 8초 동안", b().get_temp_damage_left() > 7.8 and b().get_temp_damage_left() <= 8.0)
			var ok_dmg := true
			for e in saved["e_in"]: ok_dmg = ok_dmg and e.hp <= 75.0 + 0.01
			check("마지막 외침: 범위 안 적 피해 25", ok_dmg)
			check("마지막 외침: 범위 밖 적 피해 없음", saved["e_out"].hp == 100.0)
		450:
			var ok_push := true
			for e in saved["e_in"]:
				if is_instance_valid(e): ok_push = ok_push and e.global_position.distance_to(p().global_position) > saved[e.get_instance_id()] + 40.0
			check("마지막 외침: 범위 안 적 밀려남", ok_push)
			for e in get_nodes_in_group("enemies"): e.queue_free()
		560:  # 전환 후 약 2초 (무적 1.5초 끝)
			b().take_damage(10.0)  # 10×1.5×0.7 = 10.5 → 보호막이 다 막음
			check("보호막이 막음: HP 40, 보호막 9.5", b().hp == 40.0 and is_equal_approx(b().shield, 9.5))
		580:
			b().take_damage(10.0)  # 10.5 → 보호막 9.5 가 막고 1 이 HP 로
			check("보호막 소진: HP 39, 보호막 0", is_equal_approx(b().hp, 39.0) and b().shield == 0.0)
		600:
			b().take_damage(20.0)  # 20×1.5×0.7 = 21 → HP 18
			check("우산 중 피해 30% 감소: HP 18", is_equal_approx(b().hp, 18.0))
		1060:  # 전환 후 약 10.5초
			check("우산 끝남", b().get_temp_damage_left() == 0.0)
			b().take_damage(10.0)  # 10×1.5 = 15 → HP 3
			check("우산 끝난 뒤 원래 피해: HP 3", is_equal_approx(b().hp, 3.0))
			key(KEY_2)
		1070:
			check("유산은 한 번만 (보호막 다시 안 생김)", b().shield == 0.0)
			key(KEY_0)
		1080:
			check("새 판: 특별 능력 초기화", p().specials.is_empty() and b().specials.is_empty() and b().shield == 0.0)
			current_scene.get_node("EnemySpawner").enabled = false
			key(KEY_2)  # 유산 없이 전환
		1085:
			check("유산 없을 때: 보호막·우산 없음", b().shield == 0.0 and b().get_temp_damage_left() == 0.0)
			print("RESULT fails=", fails)
			return true
	return false

extends SceneTree
# 실제 저장 파일 보호: _initialize 첫 줄에서 테스트 전용 저장 경로로 바꿈 (test_save_guard.gd)
const SaveGuard = preload("res://tests/test_save_guard.gd")
# 5단계 자동 점검: 자동 공격 범위·피해량·공격 주체 전환·적 사망·처치 수

var frame := 0
var fails := 0
var hits20 := 0
var hits10 := 0
var hits3 := 0  # 동행 중인 아기의 공격 (10 × 동행 피해 30%)
var A: Node2D; var B: Node2D; var C: Node2D; var D: Node2D; var E: Node2D; var F: Node2D

func _initialize() -> void:
	SaveGuard.isolate(self, "step05")
	var main := (load("res://scenes/main/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	current_scene = main

func gm(): return root.get_node("GameManager")
func p(): return current_scene.get_node("World/Parent")
func b(): return current_scene.get_node("World/Baby")
func sp(): return current_scene.get_node("EnemySpawner")

func key(code: Key) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.pressed = pressed
		Input.parse_input_event(e)

func check(name: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + name)
	if not ok: fails += 1

func make(pos: Vector2, hp: float) -> Node2D:
	var d: EnemyData = (load("res://data/enemies/cold_virus.tres") as EnemyData).duplicate()
	d.move_speed = 0.0
	d.max_hp = hp
	var e: Node2D = (load("res://scenes/enemies/enemy.tscn") as PackedScene).instantiate()
	e.data = d
	e.global_position = pos
	current_scene.get_node("World/Enemies").add_child(e)
	e.damaged.connect(func(a):
		if a == 20.0: hits20 += 1
		elif a == 10.0: hits10 += 1
		elif is_equal_approx(a, 10.0 * 0.3): hits3 += 1)  # 동행 중 아기 (피해 30%)
	return e

func _physics_process(_delta: float) -> bool:
	frame += 1
	root.get_node("GameManager").transition_effect_time = 0.0  # 전환 연출은 test_step15 에서 따로 점검
	if current_scene and current_scene.get_node_or_null("GriefPopup"): current_scene.get_node("GriefPopup").enabled = false
	root.get_node("GameManager").grief_stat_factor = 1.0  # 슬픔(-20%%)은 test_step14 에서 따로 점검
	match frame:
		3:
			key(KEY_5)  # 자동 생성 끄기
			key(KEY_6)  # 범위 표시 켜기 (오류 없는지)
			A = make(Vector2(150, 0), 15.0)   # 부모 범위(180) 안, 아기 범위 밖
			B = make(Vector2(320, 0), 15.0)   # 둘 다 범위 밖
		60:
			check("범위 안 적(150px)을 부모가 한 발에 처치", not is_instance_valid(A) or A.is_dying())
			check("처치 수 1", gm().kills == 1)
			check("부모 피해량 20", hits20 == 1 and hits10 == 0)
		130:
			check("범위 밖 적(320px)은 공격 안 함", is_instance_valid(B) and B.hp == 15.0)
			check("적 그룹에서 죽은 적 빠짐", get_nodes_in_group("enemies").size() == 1)
			hits20 = 0; hits10 = 0
			C = make(b().global_position + Vector2(-90, 0), 100000.0)  # 아기·부모 범위 둘 다 안
		320:
			check("부모 단계: 부모가 공격 (피해 20 여러 번)", hits20 >= 2)
			check("부모 단계: 동행 중인 아기도 공격 (피해 10 × 30% = 3, 100% 피해는 없음)", hits3 >= 1 and hits10 == 0)
			check("투사체가 아기를 다치게 하지 않음 (아기 HP 40)", b().hp == 40.0)
			check("투사체가 부모를 다치게 하지 않음 (부모 HP 100)", p().hp == 100.0)
			key(KEY_2)
		330:
			hits20 = 0; hits10 = 0
			D = make(b().global_position + Vector2(80, 0), 100000.0)
		520:
			check("전환 후 쓰러진 부모는 공격 안 함", hits20 == 0)
			check("전환 후 아기가 계속 공격 (피해 10)", hits10 >= 1)
			for en in get_nodes_in_group("enemies"): en.queue_free()  # 튼튼한 적들 치우기
			E = make(b().global_position + Vector2(0, -100), 15.0)
		760:
			check("아기가 바이러스(15) 2발에 처치", not is_instance_valid(E) or E.is_dying())
			check("처치 수 2", gm().kills == 2)
			check("투사체가 오래 남지 않음", get_first_node_in_group("projectile_container").get_child_count() <= 4)
			key(KEY_3)
		800:
			key(KEY_3)
		805:
			check("아기 쓰러짐 → GAME_OVER", gm().get_state_name() == "GAME_OVER")
			hits20 = 0; hits10 = 0; hits3 = 0
			F = make(b().global_position + Vector2(50, 0), 100000.0)
		930:
			check("게임 오버 후 아무도 공격 안 함", hits10 == 0 and hits20 == 0 and hits3 == 0)
			key(KEY_0)
		935:
			check("새 판: 처치 수 0", gm().kills == 0)
			print("RESULT fails=", fails)
			return true
	return false

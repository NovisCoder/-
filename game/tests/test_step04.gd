extends SceneTree
# 실제 저장 파일 보호: _initialize 첫 줄에서 테스트 전용 저장 경로로 바꿈 (test_save_guard.gd)
const SaveGuard = preload("res://tests/test_save_guard.gd")
# 4단계 자동 점검: 적 추적, 접촉 피해, 아기 보호, 타겟 전환, 밀어내기, 게임 오버 정지

var frame := 0
var fails := 0
var died_count := 0
var still_enemy: Node2D
var chaser: Node2D
var late: Node2D
var t_switch := -1
var saved := {}

func _initialize() -> void:
	SaveGuard.isolate(self, "step04")
	var main := (load("res://scenes/main/main.tscn") as PackedScene).instantiate()
	main.result_delay = 9999.0  # 6단계부터 생긴 '결과 화면 이동'을 미뤄서 4단계 상황만 확인
	root.add_child(main)
	current_scene = main

func gm(): return root.get_node("GameManager")
func p(): return current_scene.get_node("World/Parent")
func b(): return current_scene.get_node("World/Baby")
func sp(): return current_scene.get_node("EnemySpawner")
func enemies(): return get_nodes_in_group("enemies")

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

func _physics_process(_delta: float) -> bool:
	frame += 1
	root.get_node("GameManager").transition_effect_time = 0.0  # 전환 연출은 test_step15 에서 따로 점검
	if current_scene and current_scene.get_node_or_null("GriefPopup"): current_scene.get_node("GriefPopup").enabled = false
	root.get_node("GameManager").grief_stat_factor = 1.0  # 슬픔(-20%%)은 test_step14 에서 따로 점검
	if frame == 3:
		b().died.connect(func(): died_count += 1)
		key(KEY_5)  # 자동 생성 끄기 (테스트를 통제하기 위해)
		var tank: EnemyData = (load("res://data/enemies/cold_virus.tres") as EnemyData).duplicate()
		tank.max_hp = 999999.0
		sp().enemy_data = tank
		# 움직이지 않는 적을 아기 위에 겹쳐 둠
		var still_data: EnemyData = (load("res://data/enemies/cold_virus.tres") as EnemyData).duplicate()
		still_data.move_speed = 0.0
		still_data.max_hp = 999999.0
		still_enemy = (load("res://scenes/enemies/enemy.tscn") as PackedScene).instantiate()
		still_enemy.data = still_data
		still_enemy.global_position = b().global_position
		current_scene.get_node("World/Enemies").add_child(still_enemy)
		chaser = sp().spawn_at(Vector2(400, 0))
		saved["d0"] = chaser.global_position.distance_to(p().global_position)
	elif frame == 20:
		check("자동 생성 꺼짐", sp().enabled == false)
		check("데이터 원본은 그대로 (속도 110)", (load("res://data/enemies/cold_virus.tres") as EnemyData).move_speed == 110.0)
	elif frame == 65:
		var d1: float = chaser.global_position.distance_to(p().global_position)
		var expect: float = 110.0 * root.get_node("GameManager").pace
		check("적이 부모에게 다가감 (1초에 약 110×게임 속도 = %.0f)" % expect, absf(saved["d0"] - d1 - expect) < 8.0)
		check("적과 겹친 아기 HP 40 (부모 단계)", b().hp == 40.0)
		check("아기 Hurtbox 감지 없음", b().get_node("Hurtbox").get_overlapping_areas().is_empty())
	elif frame == 420:
		check("적에게 닿은 부모가 피해 받음", p().hp < 100.0)
		check("4초 동안 아기 HP 그대로 40", b().hp == 40.0)
		check("아직 PARENT_ACTIVE (또는 부모 HP>0)", gm().get_state_name() == "PARENT_ACTIVE")
		saved["still_d"] = still_enemy.global_position.distance_to(b().global_position)
		key(KEY_2)
		t_switch = frame
	elif t_switch > 0 and frame == t_switch + 3:
		check("전환: BABY_ACTIVE", gm().get_state_name() == "BABY_ACTIVE")
		check("아기 Hurtbox 켜짐", not b().get_node("Hurtbox/CollisionShape2D").disabled)
		check("부모 Hurtbox 꺼짐", p().get_node("Hurtbox/CollisionShape2D").disabled)
	elif t_switch > 0 and frame == t_switch + 15:
		var d: float = still_enemy.global_position.distance_to(b().global_position)
		check("전환 순간 아기 근처 적이 밀려남 (%.0f → %.0f)" % [saved["still_d"], d], d > saved["still_d"] + 60.0)
		late = sp().spawn_at(b().global_position + Vector2(-500, 0))
		saved["late_d0"] = late.global_position.distance_to(b().global_position)
		saved["chaser_b0"] = chaser.global_position.distance_to(b().global_position)
	elif t_switch > 0 and frame == t_switch + 75:
		var dl: float = late.global_position.distance_to(b().global_position)
		check("전환 후 생긴 적도 아기를 쫓음", saved["late_d0"] - dl > 50.0)
		check("기존 적도 아기를 쫓음", chaser.global_position.distance_to(b().global_position) < saved["chaser_b0"] or chaser.global_position.distance_to(b().global_position) < 40.0)
		check("유예 1.5초 동안 아기 HP 40", b().hp == 40.0 or b().get_invincible_left() == 0.0)
		check("쓰러진 부모 HP 그대로 0", p().hp == 0.0)
	elif t_switch > 0 and frame == t_switch + 600:
		check("적에게 맞아 아기 쓰러짐 → GAME_OVER", gm().get_state_name() == "GAME_OVER")
		check("died 신호 1회", died_count == 1)
		saved["pos"] = chaser.global_position
		saved["count"] = enemies().size()
		key(KEY_5)  # 자동 생성 다시 켜기
	elif t_switch > 0 and frame == t_switch + 780:
		check("게임 오버 후 적 정지", chaser.global_position.distance_to(saved["pos"]) < 1.0)
		check("게임 오버 후 새 적 생성 안 됨", enemies().size() == saved["count"])
		check("게임 오버 후 아기 HP 0 유지, 신호 1회", b().hp == 0.0 and died_count == 1)
		key(KEY_0)
	elif t_switch > 0 and frame == t_switch + 785:
		check("새 판: 적 0마리", enemies().size() == 0)
		check("새 판: PARENT_ACTIVE, 아기 Hurtbox 꺼짐", gm().get_state_name() == "PARENT_ACTIVE" and b().get_node("Hurtbox/CollisionShape2D").disabled)
	elif t_switch > 0 and frame == t_switch + 920:
		check("새 판: 2초 뒤 자동 생성 시작", enemies().size() >= 1)
		print("RESULT fails=", fails)
		return true
	return false

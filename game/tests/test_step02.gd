extends SceneTree
# 실제 저장 파일 보호: _initialize 첫 줄에서 테스트 전용 저장 경로로 바꿈 (test_save_guard.gd)
const SaveGuard = preload("res://tests/test_save_guard.gd")
# 2단계 자동 점검: 테스트 키를 실제 키 입력으로 보내 전환 시나리오 확인

var frame := 0
var fails := 0

func _initialize() -> void:
	SaveGuard.isolate(self, "step02")
	var packed: PackedScene = load("res://scenes/main/main.tscn")
	var main := packed.instantiate()
	root.add_child(main)
	current_scene = main

func gm(): return root.get_node("GameManager")
func p(): return current_scene.get_node("World/Parent")
func b(): return current_scene.get_node("World/Baby")

func key(code: Key) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = true
	Input.parse_input_event(e)
	var r := InputEventKey.new()
	r.physical_keycode = code
	r.keycode = code
	r.pressed = false
	Input.parse_input_event(r)

func check(name: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + name)
	if not ok: fails += 1

func _physics_process(_delta: float) -> bool:
	frame += 1
	root.get_node("GameManager").transition_effect_time = 0.0  # 전환 연출은 test_step15 에서 따로 점검
	if current_scene and current_scene.get_node_or_null("GriefPopup"): current_scene.get_node("GriefPopup").enabled = false
	root.get_node("GameManager").grief_stat_factor = 1.0  # 슬픔(-20%%)은 test_step14 에서 따로 점검
	match frame:
		5:
			key(KEY_3)  # 아기 피해 시도 (막혀야 함)
		8:
			check("부모 단계: 아기 HP 그대로 40", b().hp == 40.0)
			key(KEY_1)
		12:
			check("부모 HP 80", p().hp == 80.0)
			key(KEY_1)  # 무적 0.5초 중 → 막혀야 함
		15:
			check("무적 시간 중 추가 피해 없음", p().hp == 80.0)
		60:
			key(KEY_1)
		63:
			check("무적 끝난 뒤 HP 60", p().hp == 60.0)
			check("전환 전 상태 PARENT_ACTIVE", gm().get_state_name() == "PARENT_ACTIVE")
			key(KEY_2)
		66:
			check("상태 BABY_ACTIVE", gm().get_state_name() == "BABY_ACTIVE")
			check("타겟 = 아기", gm().current_target == b())
			check("아기 모드 PLAYER", b().mode == 0)
			check("부모 모드 DOWNED", p().mode == 2)
			check("부모 노드 남아 있음", is_instance_valid(p()) and p().is_inside_tree())
			check("아기 HP 유지 40", b().hp == 40.0)
			check("혼자가 된 아기 속도 약 110 (감기 바이러스 수준)", absf(b().stats.move_speed - 110.5) < 0.1)
			b().set_meta("x0", b().global_position.x)
			Input.action_press("move_right")
		126:
			Input.action_release("move_right")
			var moved: float = b().global_position.x - b().get_meta("x0")
			check("아기만 움직임: 1초에 아기 실제 속도만큼 (%.0f ≈ %.0f)" % [moved, b().get_move_speed()], absf(moved - b().get_move_speed()) < 5.0)
			check("부모는 제자리", p().global_position.length() < 1.0)
			key(KEY_1)
		130:
			check("쓰러진 부모는 피해 안 받음", p().hp == 0.0)
			b()._invincible_left = 0.0  # 3단계에서 생긴 전환 무적(1.5초)을 건너뜀
			key(KEY_3)
		134:
			check("아기 단계: 아기 피해 30 (1.5배) → HP 10", b().hp == 10.0)
			key(KEY_2)  # 이미 쓰러짐: 두 번째 전환 없음
		138:
			check("상태 계속 BABY_ACTIVE", gm().get_state_name() == "BABY_ACTIVE")
		200:
			var cam = current_scene.get_node("CameraController")
			check("카메라가 아기 근처", cam.global_position.distance_to(b().global_position) < 5.0)
			key(KEY_0)
		210:
			check("새 판: 상태 PARENT_ACTIVE", gm().get_state_name() == "PARENT_ACTIVE")
			check("새 판: 부모 HP 100", p().hp == 100.0)
			check("새 판: 아기 HP 40, FOLLOW", b().hp == 40.0 and b().mode == 1)
			check("새 판: 타겟 = 부모", gm().current_target == p())
			key(KEY_2)
		214:
			check("새 판에서도 전환 동작", gm().get_state_name() == "BABY_ACTIVE" and b().mode == 0)
			print("RESULT fails=", fails)
			return true
	return false

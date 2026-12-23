extends SceneTree
# 실제 저장 파일 보호: _initialize 첫 줄에서 테스트 전용 저장 경로로 바꿈 (test_save_guard.gd)
const SaveGuard = preload("res://tests/test_save_guard.gd")
# 3단계 자동 점검: 전환 + 유예 무적 + 아기 쓰러짐 → GAME_OVER + 새 판

var frame := 0
var fails := 0
var died_count := 0

func _initialize() -> void:
	SaveGuard.isolate(self, "step03")
	var main := (load("res://scenes/main/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	current_scene = main

func gm(): return root.get_node("GameManager")
func p(): return current_scene.get_node("World/Parent")
func b(): return current_scene.get_node("World/Baby")
func hud_go(): return current_scene.get_node("DebugHud/GameOverLabel")

func key(code: Key) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.pressed = pressed
		Input.parse_input_event(e)
	Input.flush_buffered_events()

func check(name: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + name)
	if not ok: fails += 1

func _physics_process(_delta: float) -> bool:
	frame += 1
	root.get_node("GameManager").transition_effect_time = 0.0  # 전환 연출은 test_step15 에서 따로 점검
	if current_scene and current_scene.get_node_or_null("GriefPopup"): current_scene.get_node("GriefPopup").enabled = false
	root.get_node("GameManager").grief_stat_factor = 1.0  # 슬픔(-20%%)은 test_step14 에서 따로 점검
	match frame:
		3:
			b().died.connect(func(): died_count += 1)
			key(KEY_3)
		6:
			check("부모 단계: 아기 피해 막힘 (HP 40)", b().hp == 40.0)
			check("부모 단계: GAME OVER 표시 없음", not hud_go().visible)
			for i in 5:  # 부모 HP 100 → 0 (무적 때문에 시간 간격 두고)
				pass
			key(KEY_1)
		40: key(KEY_1)
		75: key(KEY_1)
		110: key(KEY_1)
		145:
			check("부모 HP 20 (네 번 맞음)", p().hp == 20.0)
			check("아직 PARENT_ACTIVE", gm().get_state_name() == "PARENT_ACTIVE")
			key(KEY_1)  # 다섯 번째 → HP 0 → 자연스러운 쓰러짐
		148:
			check("HP 0으로 쓰러짐 → BABY_ACTIVE", gm().get_state_name() == "BABY_ACTIVE")
			check("게임 오버 아님 (부모만 쓰러짐)", gm().get_state_name() != "GAME_OVER")
			check("아기 유예 무적 시작", b().get_invincible_left() > 1.4)
			key(KEY_3)
		151:
			check("유예 중 아기 피해 막힘 (HP 40)", b().hp == 40.0)
		245:  # 전환 후 약 1.6초
			key(KEY_3)
		248:
			check("유예 끝난 뒤 피해 30 → HP 10", b().hp == 10.0)
			check("HP 10이면 아직 살아 있음", gm().get_state_name() == "BABY_ACTIVE")
		270:  # 아기 무적 0.2초 지난 뒤
			key(KEY_3)
		273:
			check("아기 HP 0", b().hp == 0.0)
			check("상태 GAME_OVER", gm().get_state_name() == "GAME_OVER")
			check("아기 모드 DEAD", b().mode == 3)
			check("died 신호 1회", died_count == 1)
			check("타겟 비움", gm().current_target == null)
			check("GAME OVER 표시", hud_go().visible)
			key(KEY_3)
			key(KEY_2)
			Input.action_press("move_right")
		300:
			Input.action_release("move_right")
			check("게임 오버 후 추가 피해·신호 없음", b().hp == 0.0 and died_count == 1)
			check("게임 오버 후 상태 유지", gm().get_state_name() == "GAME_OVER")
			key(KEY_0)
		306:
			check("새 판: PARENT_ACTIVE", gm().get_state_name() == "PARENT_ACTIVE")
			check("새 판: 아기 HP 40, FOLLOW, 살아 있음", b().hp == 40.0 and b().mode == 1 and not b().is_dead)
			check("새 판: 부모 HP 100", p().hp == 100.0)
			check("새 판: GAME OVER 표시 꺼짐", not hud_go().visible)
			key(KEY_2)
		309:
			_check_restart_transition.call_deferred()
	return false


func _check_restart_transition() -> void:
	await process_frame
	check("새 판: 전환 다시 동작", gm().get_state_name() == "BABY_ACTIVE")
	print("RESULT fails=", fails)
	quit(0 if fails == 0 else 1)

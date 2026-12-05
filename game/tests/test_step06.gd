extends SceneTree
# 실제 저장 파일 보호: _initialize 첫 줄에서 테스트 전용 저장 경로로 바꿈 (test_save_guard.gd)
const SaveGuard = preload("res://tests/test_save_guard.gd")
# 6단계 자동 점검: 타이틀 → (엄마·딸 선택) → 플레이 → 부모 쓰러짐 → 아기 쓰러짐 → 결과 → 다시 하기 → 타이틀

const SCENE_CHECKPOINTS := {5: "Title", 7: "Lobby", 10: "Main", 500: "Result", 505: "Main", 625: "Main", 805: "Result", 810: "Title"}
const MAX_SCENE_WAIT_TICKS := 120

var scene_wait_ticks := 0
var frame := 0
var fails := 0
var mark := 0

func _initialize() -> void:
	SaveGuard.isolate(self, "step06")
	change_scene_to_file("res://scenes/ui/title.tscn")

func gm(): return root.get_node("GameManager")
func scene_name() -> String: return current_scene.name if current_scene else "-"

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
	# Scene changes finish during idle processing. Physics can run several ticks first.
	var expected_scene: String = SCENE_CHECKPOINTS.get(frame + 1, "")
	if not expected_scene.is_empty() and scene_name() != expected_scene:
		scene_wait_ticks += 1
		if scene_wait_ticks >= MAX_SCENE_WAIT_TICKS:
			check("씬 전환 시간 초과: %s (현재 %s)" % [expected_scene, scene_name()], false)
			return true
		return false
	scene_wait_ticks = 0
	frame += 1
	root.get_node("GameManager").transition_effect_time = 0.0  # 전환 연출은 test_step15 에서 따로 점검
	if current_scene and current_scene.get_node_or_null("GriefPopup"): current_scene.get_node("GriefPopup").enabled = false
	root.get_node("GameManager").grief_stat_factor = 1.0  # 슬픔(-20%%)은 test_step14 에서 따로 점검
	match frame:
		5:
			check("시작 화면 = 타이틀", scene_name() == "Title")
			check("타이틀 한글 제목", current_scene.get_node("Center/VBox/TitleLabel").text == "아기를 지켜라")
			check("시작 버튼에 초점", current_scene.get_node("%StartButton").has_focus())
			current_scene.get_node("%StartButton").pressed.emit()
			current_scene.get_node("OpeningStory")._show_prompt()
		7:  # 타이틀 '시작하기' → 선택 로비 (카드 이름: ParentCard0=아빠, 1=엄마 / BabyCard0=아들, 1=딸)
			check("시작 → 선택 로비", scene_name() == "Lobby")
			check("기본 선택: 아빠·아들", current_scene.get_node("%ParentCard0").button_pressed and current_scene.get_node("%BabyCard0").button_pressed)
			current_scene.get_node("%ParentCard1").button_pressed = true
			current_scene.get_node("%BabyCard1").button_pressed = true
			check("버튼 그룹: 엄마 누르면 아빠 꺼짐", not current_scene.get_node("%ParentCard0").button_pressed)
			current_scene.get_node("%BeginButton").pressed.emit()
		10:
			var opening := current_scene.get_node("OpeningStory")
			opening._show_prompt()
			opening._finish()
			check("시작 → 메인 게임", scene_name() == "Main")
			check("선택 저장: 엄마·딸", gm().parent_type == 1 and gm().baby_gender == 1)
			check("엄마 색 적용", current_scene.get_node("World/Parent/Visual").color.is_equal_approx(Color(0.85, 0.45, 0.75)))
			check("딸 색 적용", current_scene.get_node("World/Baby/Visual").color.is_equal_approx(Color(1.0, 0.68, 0.55)))
			check("PARENT_ACTIVE 로 시작", gm().get_state_name() == "PARENT_ACTIVE")
			current_scene.get_node("EnemySpawner").enabled = false
		190:  # 약 3초
			check("부모 시간 약 3초", gm().parent_time > 2.8 and gm().parent_time < 3.2)
			check("아기 시간 0", gm().baby_time == 0.0)
			key(KEY_2)
		313:  # 전환 후 약 2초 (무적 1.5초 지남)
			check("아기 시간 약 2초", gm().baby_time > 1.8 and gm().baby_time < 2.2)
			key(KEY_3)
		330:
			key(KEY_3)
		334:
			check("GAME_OVER", gm().get_state_name() == "GAME_OVER")
			check("게임 오버 문구 표시", current_scene.get_node("DebugHud/GameOverLabel").visible)
			mark = frame
			gm().set_meta("bt", gm().baby_time)
		400:
			check("게임 오버 후 시간 멈춤", gm().baby_time == gm().get_meta("bt"))
			check("아직 메인 (2.5초 대기 중)", scene_name() == "Main")
		500:  # 게임 오버 후 약 2.8초
			check("결과 화면으로 이동", scene_name() == "Result")
			check("부모·아기 참조 비움", gm().parent == null and gm().baby == null and gm().current_target == null)
			var r: Dictionary = gm().last_result
			check("결과 기록: 부모 약 3초, 아기 약 2초", r.parent_time > 2.8 and r.parent_time < 3.3 and r.baby_time > 1.9 and r.baby_time < 2.6)
			var pl: String = current_scene.get_node("%ParentLine").text
			var bl: String = current_scene.get_node("%BabyLine").text
			print("  표시: ", pl, " / ", bl, " / ", current_scene.get_node("%TotalLine").text)
			check("결과 문구: 엄마가 3초 동안", pl == "엄마가 3초 동안 아기를 지켰어요.")
			check("결과 문구: 아기 2초", bl == "아기는 혼자서 2초를 버텼어요!")
			check("다시 하기 버튼에 초점", current_scene.get_node("%RetryButton").has_focus())
			current_scene.get_node("%RetryButton").pressed.emit()
		505:
			check("다시 하기 → 메인, 같은 선택 유지", scene_name() == "Main" and current_scene.get_node("World/Parent/Visual").color.is_equal_approx(Color(0.85, 0.45, 0.75)))
			check("새 판: 시간 0, 처치 0, PARENT_ACTIVE", gm().parent_time < 0.2 and gm().baby_time == 0.0 and gm().kills == 0 and gm().get_state_name() == "PARENT_ACTIVE")
			key(KEY_2)
		600:
			key(KEY_3)
		615:
			key(KEY_3)
		620:
			key(KEY_0)  # 게임 오버 대기 중 새 판 → 타이머도 같이 사라져야 함
		625:
			check("대기 중 0 → 새 판", scene_name() == "Main" and gm().get_state_name() == "PARENT_ACTIVE")
		800:
			check("새 판에서 결과 화면으로 잘못 넘어가지 않음", scene_name() == "Main")
			check("format_time 1분 23초", load("res://scenes/ui/result.gd").format_time(83.7) == "1분 23초")
			change_scene_to_file("res://scenes/ui/result.tscn")
		805:
			current_scene.get_node("%TitleButton").pressed.emit()
		810:
			check("결과 → 타이틀로", scene_name() == "Title")
			check("타이틀로 돌아와도 지난 선택 유지 (엄마·딸)", gm().parent_type == 1 and gm().baby_gender == 1)
			print("RESULT fails=", fails)
			return true
	return false

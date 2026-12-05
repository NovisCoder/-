extends SceneTree
# 실제 저장 파일 보호: _initialize 첫 줄에서 테스트 전용 저장 경로로 바꿈 (test_save_guard.gd)
const SaveGuard = preload("res://tests/test_save_guard.gd")
# 11단계 점검: 골드, 기록 저장·불러오기, 결과·타이틀 표시, HUD 전환, Tab 개발용 표시

const SCENE_CHECKPOINTS := {5: "Title", 7: "Lobby", 10: "Main", 400: "Result", 405: "Main", 590: "Result", 595: "Title"}
const MAX_SCENE_WAIT_TICKS := 120

var scene_wait_ticks := 0
var frame := 0
var fails := 0
var saved := {}

func _initialize() -> void:
	SaveGuard.isolate(self, "step12")
	var sm = root.get_node("SaveManager")
	sm.save_path = "user://test_save.cfg"
	sm.reset_all()
	change_scene_to_file("res://scenes/ui/title.tscn")

func gm(): return root.get_node("GameManager")
func sm(): return root.get_node("SaveManager")
func scene_name() -> String: return current_scene.name if current_scene else "-"
func hud(path: String): return current_scene.get_node("Hud").get_node(path)

func key(code: Key) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new(); e.physical_keycode = code; e.keycode = code; e.pressed = pressed
		Input.parse_input_event(e)
	# 대기 중인 입력을 바로 전달: 기기 부하로 물리 틱이 몰려도 정해진 프레임 뒤 점검이 입력보다 먼저 오지 않게 함
	Input.flush_buffered_events()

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
	var _um = current_scene.get_node_or_null("UpgradeManager") if current_scene else null
	if _um: _um.inheritance_enabled = false  # 이 테스트는 유산 창 없이 (유산은 test_step13)
	match frame:
		5:
			check("기록 없음: 타이틀 안내 문구", current_scene.get_node("%RecordLabel").text.contains("아직 기록이 없어요"))
			current_scene.get_node("%StartButton").pressed.emit()
			current_scene.get_node("OpeningStory")._show_prompt()
		7:
			current_scene.get_node("%BeginButton").pressed.emit()
		10:
			var opening := current_scene.get_node("OpeningStory")
			opening._show_prompt()
			opening._finish()
			current_scene.get_node("EnemySpawner").enabled = false
			check("HUD 있음", current_scene.has_node("Hud"))
			check("개발용 정보는 기본 숨김", not current_scene.get_node("DebugHud/Label").visible)
		11:
			key(KEY_TAB)
		18:
			check("Tab → 개발용 정보 보임", current_scene.get_node("DebugHud/Label").visible)
		19:
			key(KEY_TAB)
		26:
			check("Tab 한 번 더 → 숨김", not current_scene.get_node("DebugHud/Label").visible)
			check("HUD 큰 이름 = 아빠", hud("%MainName").text == "아빠")
			check("HUD 큰 HP 100/100", hud("%MainHpText").text == "100 / 100")
			check("HUD 작은 줄 = 아기 보호받는 중", hud("%SubName").text.contains("보호받는 중") and hud("%SubBar").value == 40.0)
			check("HUD 무기 줄: 보호의 빛 Lv1, 딸랑이 Lv1", hud("%WeaponLines").text.contains("보호의 빛 Lv1") and hud("%WeaponLines").text.contains("딸랑이 Lv1"))
			check("HUD 레벨 Lv 1, 처치 0, 골드 0", hud("%LevelLabel").text == "Lv 1" and hud("%KillsLabel").text == "처치 0" and hud("%GoldLabel").text == "골드 0")
			key(KEY_1)
		33:
			check("부모 맞음 → HUD 80 / 100", hud("%MainHpText").text == "80 / 100")
			gm().parent_time = 64.0  # 1분 4초 버틴 것으로
		35:
			check("HUD 시간 01:04", hud("%TimeLabel").text == "01:04")
			check("부모 1분 → 골드 10 (30초마다 5)", gm().get_gold() == 10 and hud("%GoldLabel").text == "골드 10")
			key(KEY_W)
		39:
			check("이동 W로는 무기가 강화되지 않음",
				hud("%WeaponLines").text.contains("보호의 빛 Lv1")
				and not hud("%WeaponLines").text.contains("세 갈래 손길"))
			key(KEY_L)
		42:
			check("무기 얻으면 HUD 무기 줄 갱신", hud("%WeaponLines").text.contains("세 갈래 손길 Lv1"))
			key(KEY_2)
		49:
			check("전환: HUD 큰 이름 = 아기", hud("%MainName").text.contains("아기"))
			check("전환: 작은 줄 = 아빠 쓰러짐", hud("%SubName").text.contains("쓰러짐"))
			check("전환: '이제 아기가 스스로를 지킬 차례!' 문구", hud("%Banner").visible and hud("%Banner").text.contains("스스로를 지킬 차례"))
			check("전환: 무적 표시", hud("%MainStatus").text.contains("무적"))
			check("전환: 무기 줄에 아빠 (쓰러짐)", hud("%WeaponLines").text.contains("(쓰러짐)"))
		230:
			check("문구는 약 3초 뒤 사라짐", not hud("%Banner").visible)
			gm().baby_time = 31.0
			check("아기 30초 → 골드 +10 (총 20)", gm().get_gold() == 20)
			var b = current_scene.get_node("World/Baby")
			b.hp = 1.0
			b._invincible_left = 0.0
			b.take_damage(100.0)
		400:
			check("결과 화면", scene_name() == "Result")
			check("결과: 골드 +20, 모은 골드 20", current_scene.get_node("%GoldLine").text == "획득 골드 +20   ·   보유 20")
			check("결과: 새 최고 기록!", current_scene.get_node("%BestLine").text.begins_with("새 최고 기록!"))
			check("저장됨: 판 1, 골드 20, 최고 약 95초, 아기 최고 약 31초", sm().runs == 1 and sm().total_gold == 20 and sm().best_time > 94.0 and sm().best_baby_time > 30.0)
			# 파일에서 다시 읽기 (게임을 껐다 켠 것과 같음)
			sm().total_gold = 0; sm().best_time = 0.0; sm().runs = 0
			sm().load_data()
			check("파일에서 다시 불러오기: 골드 20, 판 1", sm().total_gold == 20 and sm().runs == 1 and sm().best_time > 94.0)
			current_scene.get_node("%RetryButton").pressed.emit()
		405:
			current_scene.get_node("EnemySpawner").enabled = false
			check("다시 하기: HUD 처음 상태 (골드 0, 시간 00:00)", hud("%GoldLabel").text == "골드 0" and hud("%TimeLabel").text == "00:00")
			key(KEY_2)
		420:
			var b = current_scene.get_node("World/Baby")
			b.hp = 1.0
			b._invincible_left = 0.0
			b.take_damage(100.0)
		590:
			check("두 번째 판(짧음): 새 기록 아님", not current_scene.get_node("%BestLine").text.begins_with("새"))
			check("최고 기록은 그대로, 판 2", sm().runs == 2 and sm().best_time > 94.0)
			current_scene.get_node("%TitleButton").pressed.emit()
		595:
			var t: String = current_scene.get_node("%RecordLabel").text
			check("타이틀: 최고 기록 1분 34초 · 골드 20 (%s)" % t, t.contains("최고 기록 1분 3") and t.contains("골드 20"))
			sm().reset_all()
			print("RESULT fails=", fails)
			return true
	return false

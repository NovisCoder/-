extends SceneTree
# 실제 저장 파일 보호: _initialize 첫 줄에서 테스트 전용 저장 경로로 바꿈 (test_save_guard.gd)
const SaveGuard = preload("res://tests/test_save_guard.gd")
# 슬픔 점검: 부모가 쓰러지면 아기 능력치 20% 감소 + 가운데 알림(게임 멈춤) → 닫히면 유산 창

var frame := 0
var fails := 0
var main: Node
var before := {}

func _initialize() -> void:
	SaveGuard.isolate(self, "step14")
	main = (load("res://scenes/main/main.tscn") as PackedScene).instantiate()
	main.result_delay = 9999.0
	root.add_child.call_deferred(main)
	set_deferred("current_scene", main)

func gm(): return root.get_node("GameManager")
func p(): return main.get_node("World/Parent")
func b(): return main.get_node("World/Baby")
func pop(): return main.get_node("GriefPopup")
func ui(): return main.get_node("LevelUpUI")
func um(): return main.get_node("UpgradeManager")

func check(name: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + name)
	if not ok: fails += 1

func near(a: float, x: float) -> bool: return absf(a - x) < 0.01

const STATS := ["max_hp", "attack_damage", "move_speed", "attack_range", "hp_regen", "invincible_time", "attack_interval", "damage_taken_multiplier"]

func _physics_process(_delta: float) -> bool:
	frame += 1
	root.get_node("GameManager").transition_effect_time = 0.0  # 전환 연출은 test_step15 에서 따로 점검
	match frame:
		5:
			main.get_node("EnemySpawner").enabled = false
			pop().show_seconds = 0.5  # 테스트는 짧게
			um().apply(load("res://data/upgrades/parent_health_1.tres"))  # 유산 후보 1개
			b().stats.hp_regen = 1.0  # 회복 감소도 보려고
			for s in STATS: before[s] = b().stats.get(s)
			before.hp = b().hp
			check("시작 전 알림 숨김", not pop().visible)
			p().debug_knock_down()
		8:
			check("알림 보임 + 게임 멈춤", pop().visible and pop().is_showing and paused)
			check("알림 문구", pop().get_node("Root/Center/VBox/MainLabel").text == "부모의 죽음은 아기에게 가장 큰 슬픔입니다")
			check("아래 문구 20%", pop().get_node("%SubLabel").text == "아기의 모든 능력치는 20% 감소했습니다")
			check("알림 중엔 유산 창 아직 안 열림", not ui().is_open)
			var bs = b().stats
			check("최대 HP 40 → 32", near(bs.max_hp, before.max_hp * 0.8))
			check("HP도 함께 32", near(b().hp, 32.0))
			check("공격력 ×0.8", near(bs.attack_damage, before.attack_damage * 0.8))
			check("이동 속도 ×0.8 (혼자 속도 0.65 위에)", near(bs.move_speed, before.move_speed * 0.65 * 0.8))
			check("공격 범위 ×0.8", near(bs.attack_range, before.attack_range * 0.8))
			check("초당 회복 ×0.8", near(bs.hp_regen, before.hp_regen * 0.8))
			check("무적 시간 ×0.8", near(bs.invincible_time, before.invincible_time * 0.8))
			check("공격 주기 ÷0.8 (느려짐)", near(bs.attack_interval, before.attack_interval / 0.8))
			check("슬픔 뒤 아기 실제 속도 < 감기 바이러스 (%.1f < %.1f)" % [b().get_move_speed(), 110.0 * gm().pace], b().get_move_speed() < 110.0 * gm().pace)
			check("받는 피해 ×1.2", near(bs.damage_taken_multiplier, before.damage_taken_multiplier * 1.2))
		12:
			# 0.8초 전에는 클릭해도 안 닫힘
			var e := InputEventMouseButton.new(); e.button_index = MOUSE_BUTTON_LEFT; e.pressed = true
			Input.parse_input_event(e)
		16:
			check("바로 클릭하면 안 넘어감", pop().is_showing)
		120:
			check("시간이 지나면 알림 닫힘", not pop().visible and not pop().is_showing)
			check("이어서 유산 창 열림 (계속 멈춤)", ui().is_open and ui().is_inherit and paused)
			ui().get_node("%InheritCards").get_child(0).button_pressed = true
		122:
			ui().confirm_button.pressed.emit()
		124:
			check("유산(+15 HP)은 줄지 않고 더해짐: 32 → 47", near(b().stats.max_hp, 47.0))
			check("게임 계속", not paused and not ui().is_open)
			# 클릭으로 넘기기 확인: 새로 띄워 보기
			pop().show_seconds = 30.0
			pop().show_popup()
		180:
			check("다시 띄움 (멈춤)", pop().is_showing and paused)
			var e := InputEventMouseButton.new(); e.button_index = MOUSE_BUTTON_LEFT; e.pressed = true
			Input.parse_input_event(e)
		186:
			check("0.8초 뒤 클릭하면 닫힘 + 게임 계속", not pop().is_showing and not paused)
			print("RESULT fails=", fails)
			return true
	return false

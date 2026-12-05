extends SceneTree
# 실제 저장 파일 보호: _initialize 첫 줄에서 테스트 전용 저장 경로로 바꿈 (test_save_guard.gd)
const SaveGuard = preload("res://tests/test_save_guard.gd")
# 동행형 실시간 스왑 점검 (Game Design Milestone 02-A)
#  1부: Q 스왑(양방향), controlled = current_target = 카메라, 쿨타임 2초, 일시정지 중 쿨타임 정지,
#       위치·HP·무기 쿨타임·무적 유지, 자동 추종(이동 방향 뒤쪽), 동행 면역, 스왑 직후 첫 프레임 피격,
#       동행 피해 30%(기본 공격·무기, 한 번만), 카드 창 중 스왑 차단
#  2부: 부모가 살아 있을 때 아기 사망 → 즉시 게임 오버(종료 원인), 게임 오버 중 스왑 차단
#  3부: (새 판) 아기를 조작 중에 부모가 쓰러짐 → 전환 연출 중 스왑 차단, 전환 효과·유산 1회,
#       조작권 중복 부여 없음, 이후 스왑 불가
# 시간은 일시정지가 아닐 때의 물리 delta 합(게임 시계)으로 잽니다.

const MAX_FRAMES := 4000

var frame := 0
var fails := 0
var clock := 0.0
var phase := ""
var wait := 0
var saved := {}
var baby_active_signals := 0
var controlled_signals := 0
var counting := false

func _initialize() -> void:
	SaveGuard.isolate(self, "step18")
	seed(17)
	var main := (load("res://scenes/main/main.tscn") as PackedScene).instantiate()
	# Keep this fixture's staged scenarios on their original intervals.
	var picker = main.get_node("UpgradeManager")
	picker.config = picker.config.duplicate()
	picker.config.parent_choice_every = 5
	picker.config.baby_choice_every = 10
	main.result_delay = 9999.0
	root.add_child(main)
	current_scene = main
	var g = root.get_node("GameManager")
	g.state_changed.connect(func(s):
		if counting and s == 1: baby_active_signals += 1)
	g.controlled_changed.connect(func(_c):
		if counting: controlled_signals += 1)

func gm(): return root.get_node("GameManager")
func p(): return current_scene.get_node("World/Parent")
func b(): return current_scene.get_node("World/Baby")
func ui(): return current_scene.get_node("LevelUpUI")
func xp(): return current_scene.get_node("ExperienceSystem")
func cam(): return current_scene.get_node("CameraController")

func check(name: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + name)
	if not ok: fails += 1

func key(code: Key) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.pressed = pressed
		Input.parse_input_event(e)
	# 대기 중인 입력을 바로 전달: 기기 부하로 물리 틱이 몰려도 정해진 프레임 뒤 점검이 입력보다 먼저 오지 않게 함
	Input.flush_buffered_events()

func make_enemy(pos: Vector2, contact: float, hp := 999999.0) -> Node2D:
	var d: EnemyData = (load("res://data/enemies/cold_virus.tres") as EnemyData).duplicate()
	d.move_speed = 0.0
	d.max_hp = hp
	d.contact_damage = contact
	var e: Node2D = (load("res://scenes/enemies/enemy.tscn") as PackedScene).instantiate()
	e.data = d
	e.global_position = pos
	current_scene.get_node("World/Enemies").add_child(e)
	return e

func last_projectile_damage() -> float:
	var box = current_scene.get_node("World/Projectiles")
	return box.get_child(box.get_child_count() - 1).damage

func pick_card(box: String, title: String) -> bool:
	for c in ui().get_node("%" + box).get_children():
		if not c.is_queued_for_deletion() and c.get_meta("data").title == title:
			c.button_pressed = true
			return true
	return false

func pick_first(box: String) -> void:
	for c in ui().get_node("%" + box).get_children():
		if not c.is_queued_for_deletion():
			c.button_pressed = true
			return

func snapshot() -> Dictionary:
	return {
		"pp": p().global_position, "bp": b().global_position,
		"php": p().hp, "bhp": b().hp,
		"pcd": p()._attack_cooldown, "bcd": b()._attack_cooldown,
		"pinv": p().get_invincible_left(), "binv": b().get_invincible_left(),
	}

func _physics_process(delta: float) -> bool:
	frame += 1
	if not paused:
		clock += delta
	if frame > MAX_FRAMES:
		check("제한 시간 안에 모든 구간 완료 (멈춘 구간: %s)" % phase, false)
		return _finish()
	match phase:
		"":
			if frame == 3:
				current_scene.get_node("EnemySpawner").enabled = false
				check("시작: 부모 조작, 아기 동행", gm().controlled == p() and p().mode == 0 and b().mode == 1)
				check("시작: current_target = controlled = 부모", gm().current_target == gm().controlled)
				check("시작: 쿨타임 0, 스왑 가능", gm().get_swap_cooldown_left() == 0.0 and gm().can_swap())
				phase = "send_q"
		"send_q":
			# 헤드리스에서 첫 몇 프레임에 보낸 키 입력은 처리되지 않으므로 (다른 테스트도 6프레임 이후 사용)
			# 10프레임에 실제 Q 키 입력을 보냄
			if frame == 10:
				key(KEY_Q)
				phase = "q"
				wait = 3
		"q":
			wait -= 1
			if wait == 0:
				check("1 Q 키 → 아기 조작", gm().controlled == b() and b().mode == 0 and p().mode == 1)
				check("2 current_target = controlled (아기)", gm().current_target == b())
				check("2 카메라가 조작 캐릭터를 따라감", cam().global_position.distance_to(b().global_position) < 1.0)
				saved["cd0"] = gm().get_swap_cooldown_left()
				check("3 스왑 직후 쿨타임 약 2초 (%.3f)" % saved["cd0"], saved["cd0"] > 1.9 and saved["cd0"] <= 2.0)
				check("3 쿨타임 중 스왑 거부", not gm().swap() and gm().controlled == b())
				paused = true
				phase = "pause"
				wait = 60
		"pause":
			wait -= 1
			if wait == 0:
				check("4 일시정지 중 쿨타임 정지 (%.3f → %.3f)" % [saved["cd0"], gm().get_swap_cooldown_left()], is_equal_approx(gm().get_swap_cooldown_left(), saved["cd0"]))
				check("5 일시정지 중 스왑 차단", not gm().can_swap() and not gm().swap())
				paused = false
				saved["t_unpause"] = clock
				saved["cd_unpause"] = gm().get_swap_cooldown_left()
				phase = "cooldown"
		"cooldown":
			var elapsed: float = clock - saved["t_unpause"]
			if not saved.has("mid") and elapsed >= 1.0:
				saved["mid"] = true
				check("3 쿨타임 1초 지난 시점엔 아직 거부", not gm().swap())
			if gm().get_swap_cooldown_left() == 0.0:
				check("3 쿨타임이 게임 시간 %.2f초 뒤 끝남 (남았던 %.3f초)" % [elapsed, saved["cd_unpause"]], absf(elapsed - saved["cd_unpause"]) <= 2.0 / 60.0)
				var before := snapshot()
				var ok: bool = gm().swap()
				var after := snapshot()
				check("1 쿨타임 뒤 다시 스왑 → 부모 조작 (양방향)", ok and gm().controlled == p() and gm().current_target == p() and p().mode == 0 and b().mode == 1)
				check("10 스왑해도 위치 그대로 (순간이동 없음)", before["pp"] == after["pp"] and before["bp"] == after["bp"])
				check("10 스왑해도 HP·무기 쿨타임 그대로", before["php"] == after["php"] and before["bhp"] == after["bhp"] and before["pcd"] == after["pcd"] and before["bcd"] == after["bcd"])
				check("10 스왑으로 무적이 생기지 않음", before["pinv"] == after["pinv"] and before["binv"] == after["binv"])
				Input.action_press("move_right")
				phase = "follow_p"
				wait = 90
		"follow_p":
			wait -= 1
			if wait == 0:
				Input.action_release("move_right")
				phase = "follow_p2"
				wait = 150
		"follow_p2":
			wait -= 1
			if wait == 0:
				var d: float = b().global_position.distance_to(p().global_position)
				check("8 아기가 부모를 따라옴 (거리 %.1f)" % d, d >= 55.0 and d <= 62.0)
				check("8 아기는 부모 이동 방향(오른쪽)의 뒤쪽", b().global_position.x < p().global_position.x - 40.0)
				check("swap 가능 (쿨타임 지남)", gm().swap() and gm().controlled == b())
				Input.action_press("move_up")
				phase = "follow_b"
				wait = 90
		"follow_b":
			wait -= 1
			if wait == 0:
				Input.action_release("move_up")
				phase = "follow_b2"
				wait = 150
		"follow_b2":
			wait -= 1
			if wait == 0:
				var d: float = p().global_position.distance_to(b().global_position)
				check("8 부모가 아기를 따라옴 (거리 %.1f)" % d, d >= 55.0 and d <= 62.0)
				check("8 부모는 아기 이동 방향(위)의 뒤쪽", p().global_position.y > b().global_position.y + 40.0)
				# 동행 부모 위에 피해 20 짜리 적
				saved["php"] = p().hp
				saved["e"] = make_enemy(p().global_position, 20.0)
				phase = "immune"
				wait = 40
		"immune":
			# 적을 동행 부모 위에 계속 붙여 둠
			saved["e"].global_position = p().global_position
			wait -= 1
			if wait == 0:
				check("6 동행 부모는 적과 겹쳐도 면역 (HP %.0f)" % p().hp, p().hp == saved["php"])
				check("6 동행 캐릭터는 직접 피해도 면역", not p().take_damage(50.0) and p().hp == saved["php"])
				check("6 적의 타겟은 조작 중인 아기", gm().current_target == b())
				# 스왑 직후 첫 물리 프레임 피격: 이 프레임에 스왑 → 같은 프레임의 캐릭터 처리에서 맞아야 함
				check("7 스왑 (쿨타임 지남)", gm().swap() and gm().controlled == p())
				saved["swap_frame"] = frame
				phase = "first_hit"
		"first_hit":
			saved["e"].global_position = p().global_position
			check("7 스왑 직후 첫 물리 프레임에 새 조작 캐릭터(부모)가 맞음 (HP %.0f → %.0f)" % [saved["php"], p().hp], p().hp < saved["php"])
			saved["e"].queue_free()
			phase = "factor"
		"factor":
			# 동행 피해 30%: 기본 공격과 무기 모두 같은 배율, 한 번만
			var target := make_enemy(b().global_position + Vector2(40, 0), 0.0)
			check("9 동행 아기 공격 배율 0.3, 조작 부모 1.0", is_equal_approx(b().get_attack_factor(), 0.3) and is_equal_approx(p().get_attack_factor(), 1.0))
			b()._fire_at(target)
			var comp_shot: float = last_projectile_damage()
			check("9 동행 아기 기본 공격 = 공격력 × 30%% (%.2f)" % comp_shot, is_equal_approx(comp_shot, b().stats.attack_damage * 0.3))
			b().add_weapon(load("res://data/weapons/b_cry.tres"))
			var cry = b().get_node("Weapons/b_cry")
			check("9 동행 아기 무기 피해 = 공격력 × 무기 배율 × 30%", is_equal_approx(cry.damage(), b().stats.attack_damage * 1.0 * 0.3))
			gm()._swap_cooldown_left = 0.0  # 배율만 보려고 쿨타임 생략 (쿨타임 자체는 위에서 점검)
			gm().swap()
			b()._fire_at(target)
			var ctrl_shot: float = last_projectile_damage()
			check("9 조작 중 아기는 100%% (중복 배율 없음): 기본 %.2f, 무기 %.2f" % [ctrl_shot, cry.damage()], is_equal_approx(ctrl_shot, b().stats.attack_damage) and is_equal_approx(cry.damage(), b().stats.attack_damage * 1.0))
			cry.queue_free()
			target.queue_free()
			# 카드 창 열기 (Lv 5)
			for i in 4: xp().debug_level_up()
			phase = "ui"
		"ui":
			if ui().is_open:
				gm()._swap_cooldown_left = 0.0
				check("5 카드 창이 열린 동안 스왑 차단", not gm().can_swap() and not gm().swap() and gm().controlled == b())
				key(KEY_Q)
				phase = "ui_q"
				wait = 3
		"ui_q":
			wait -= 1
			if wait == 0:
				check("5 카드 창 중 Q 키도 무시", gm().controlled == b())
				pick_card("ParentCards", "단단한 품")
				ui().get_node("%ConfirmButton").pressed.emit()
				phase = "baby_death"
				wait = 3
		"baby_death":
			wait -= 1
			if wait == 0:
				check("아기 조작 중, 부모 살아 있음", gm().controlled == b() and p().hp > 0.0 and gm().get_state_name() == "PARENT_ACTIVE")
				b()._invincible_left = 0.0
				b().take_damage(10000.0)
				phase = "baby_dead"
				wait = 2
		"baby_dead":
			wait -= 1
			if wait == 0:
				check("11 부모가 살아 있어도 아기 사망 → 즉시 GAME_OVER", gm().get_state_name() == "GAME_OVER" and p().hp > 0.0)
				check("11 종료 원인 = 부모 생존 중 아기 사망", gm().end_reason == "baby_died_parent_alive")
				check("11 게임 오버 뒤 부모도 멈춤 (활동 안 함)", not p().is_active())
				check("5 게임 오버 중 스왑 차단", not gm().swap())
				gm().finish_run()
				check("11 결과에 종료 원인 기록", gm().last_result.get("end_reason") == "baby_died_parent_alive")
				key(KEY_0)  # 새 판 (개발용 키)
				phase = "restart"
				wait = 6
		"restart":
			wait -= 1
			if wait == 0:
				check("새 판: 부모 조작, 종료 원인 비움", gm().controlled == p() and gm().end_reason == "" and gm().get_state_name() == "PARENT_ACTIVE")
				current_scene.get_node("EnemySpawner").enabled = false
				var picker = current_scene.get_node("UpgradeManager")
				picker.config = picker.config.duplicate()
				picker.config.parent_choice_every = 5
				picker.config.baby_choice_every = 10
				for i in 4: xp().debug_level_up()
				phase = "ui2"
		"ui2":
			if ui().is_open:
				pick_card("ParentCards", "단단한 품")
				ui().get_node("%ConfirmButton").pressed.emit()
				phase = "to_baby"
				wait = 3
		"to_baby":
			wait -= 1
			if wait == 0:
				check("스왑 → 아기 조작", gm().swap() and gm().controlled == b())
				saved["max_hp"] = b().stats.max_hp
				saved["speed"] = b().stats.move_speed
				counting = true
				p().debug_knock_down()  # 아기를 조작 중에 부모가 쓰러짐
				phase = "transition"
				wait = 5
		"transition":
			wait -= 1
			if wait == 0:
				check("5 전환 연출 중 (슬로모션)", gm().is_transitioning and Engine.time_scale < 1.0)
				gm()._swap_cooldown_left = 0.0
				check("5 전환 연출 중 스왑 차단", not gm().can_swap() and not gm().swap())
				var hp_before: float = b().hp
				check("아기를 이미 조작 중이어도 전환 연출 중에는 피해를 받지 않음",
					not b().take_damage(1.0) and b().hp == hp_before)
				phase = "grief"
		"grief":
			if gm().get_state_name() == "BABY_ACTIVE" and ui().is_open and ui().is_inherit:
				pick_first("InheritCards")
				ui().get_node("%ConfirmButton").pressed.emit()
				phase = "after"
				wait = 120
		"after":
			wait -= 1
			if wait == 0:
				check("12 BABY_ACTIVE 전환 신호 정확히 1번 (%d)" % baby_active_signals, baby_active_signals == 1)
				check("12 이미 아기를 조작 중 → 조작권 중복 부여 없음 (controlled_changed %d번)" % controlled_signals, controlled_signals == 0 and gm().controlled == b() and b().mode == 0)
				check("12 슬픔 1번: 최대 HP ×0.8", is_equal_approx(b().stats.max_hp, saved["max_hp"] * 0.8))
				check("12 혼자 속도·슬픔 1번: 이동 속도 ×0.65×0.8", is_equal_approx(b().stats.move_speed, saved["speed"] * 0.65 * 0.8))
				check("12 유산 1번 (단단한 품), 창이 다시 열리지 않음", gm().inherited == "단단한 품" and not ui().is_open)
				var speed_before: float = b().stats.move_speed
				b().become_alone(1.5)
				check("12 혼자 남기 처리를 다시 불러도 효과 없음", is_equal_approx(b().stats.move_speed, speed_before))
				gm()._swap_cooldown_left = 0.0
				check("13 부모가 쓰러진 뒤 스왑 불가", not gm().can_swap() and not gm().swap() and gm().controlled == b())
				check("13 전환 뒤 타겟 = 아기", gm().current_target == b())
				return _finish()
	return false

func _finish() -> bool:
	Input.action_release("move_right")
	Input.action_release("move_up")
	Engine.time_scale = 1.0
	paused = false
	print("RESULT fails=", fails)
	return true

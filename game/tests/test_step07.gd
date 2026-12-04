extends SceneTree
# 실제 저장 파일 보호: _initialize 첫 줄에서 테스트 전용 저장 경로로 바꿈 (test_save_guard.gd)
const SaveGuard = preload("res://tests/test_save_guard.gd")
# 7단계 자동 점검: 보석·경험치·레벨·자동 상승·성장 선택 창·일시정지·효과·전환 후 유지

var frame := 0
var fails := 0
var mover: Node2D
var saved := {}

func _initialize() -> void:
	SaveGuard.isolate(self, "step07")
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
func xp(): return current_scene.get_node("ExperienceSystem")
func um(): return current_scene.get_node("UpgradeManager")
func ui(): return current_scene.get_node("LevelUpUI")
func cards(box: String) -> Array: return ui().get_node("%" + box).get_children().filter(func(c): return not c.is_queued_for_deletion())
func titles(box: String) -> Array: return cards(box).map(func(c): return c.get_meta("data").title)
func pick(box: String, title: String) -> void:
	for c in cards(box):
		if c.get_meta("data").title == title:
			c.button_pressed = true
func confirm() -> void: ui().get_node("%ConfirmButton").pressed.emit()
func level_to(target: int) -> void:
	while xp().level < target:
		xp().debug_level_up()

func key(code: Key) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new(); e.physical_keycode = code; e.keycode = code; e.pressed = pressed
		Input.parse_input_event(e)

func check(name: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + name)
	if not ok: fails += 1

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
			current_scene.get_node("EnemySpawner").enabled = false
			check("시작 Lv 1, 필요 경험치 5", xp().level == 1 and xp().xp_needed() == 5)
			for i in 5:
				xp().drop_gem(p().global_position + Vector2(60, 0), 1)  # 끌림 범위(90) 안
			xp().drop_gem(p().global_position + Vector2(400, 0), 1)   # 범위 밖
		40:
			check("보석 5개 흡수 → Lv 2", xp().level == 2 and xp().xp == 0)
			check("범위 밖 보석은 남아 있음", get_nodes_in_group("xp_gems").size() == 1)
			check("선택 전 부모 공격력과 최대 HP 유지", p().stats.attack_damage == 20.0 and p().stats.max_hp == 100.0)
			check("선택 전 아기 공격력 유지", b().stats.attack_damage == 10.0)
			check("원본 데이터는 그대로 (부모 공격력 20)", (load("res://data/balance/parent_stats.tres") as CharacterStats).attack_damage == 20.0)
			check("Lv 2~4 는 선택 창 없음", not ui().is_open)
			level_to(4)
		45:
			check("Lv 4 까지 창 없음", not ui().is_open and not paused)
			mover = (load("res://scenes/enemies/enemy.tscn") as PackedScene).instantiate()
			mover.global_position = Vector2(600, 0)
			current_scene.get_node("World/Enemies").add_child(mover)
			level_to(5)
		48:
			check("Lv 5: 선택 창 열림 + 일시정지", ui().is_open and paused)
			check("Lv 5: 부모 카드 3장 (두꺼운 외투·무기·단단한 품)", titles("ParentCards")[0] == "두꺼운 외투" and cards("ParentCards")[1].get_meta("data").effect == UpgradeData.Effect.WEAPON and titles("ParentCards")[2] == "단단한 품")
			check("Lv 5: 아기 칸 숨김", not ui().get_node("%BabySection").visible)
			check("고르기 전 결정 버튼 꺼짐", ui().get_node("%ConfirmButton").disabled)
			saved["mpos"] = mover.global_position
			saved["t"] = gm().parent_time
		80:
			check("일시정지 중 적 멈춤", mover.global_position == saved["mpos"])
			check("일시정지 중 시간 멈춤", gm().parent_time == saved["t"])
			pick("ParentCards", "두꺼운 외투")
			check("고르면 결정 버튼 켜짐", not ui().get_node("%ConfirmButton").disabled)
			saved["mhp"] = p().stats.max_hp
			confirm()
		83:
			check("결정 → 창 닫힘, 재개", not ui().is_open and not paused)
			check("두꺼운 외투: 최대 HP +15", is_equal_approx(p().stats.max_hp, saved["mhp"] + 15.0))
			check("부모 체력형 1단계 기록", um().get_taken_tier(0, 0) == 1)
			level_to(10)
		86:
			check("Lv 10: 부모 4장 + 아기 3장 (속도형 추가)", cards("ParentCards").size() == 4 and cards("BabyCards").size() == 3)
			check("Lv 10: 부모 체력형은 2단계 '숨 고르기'", titles("ParentCards")[0] == "숨 고르기")
			check("Lv 10: 아기 카드 (무기·튼튼한 아기)", cards("BabyCards")[0].get_meta("data").effect == UpgradeData.Effect.WEAPON and titles("BabyCards")[1] == "튼튼한 아기")
			cards("ParentCards")[1].button_pressed = true
			check("부모만 고르면 결정 아직 꺼짐", ui().get_node("%ConfirmButton").disabled)
			cards("BabyCards")[0].button_pressed = true
			saved["pw"] = um().weapons[cards("ParentCards")[1].get_meta("data").special_id]
			saved["bw"] = um().weapons[cards("BabyCards")[0].get_meta("data").special_id]
			saved["pw_lv"] = p().get_weapon_level(saved["pw"])
			saved["bw_lv"] = b().get_weapon_level(saved["bw"])
			confirm()
		89:
			check("아기 무기 카드 → 무기 레벨 +1 (%s)" % saved["bw"].title, b().get_weapon_level(saved["bw"]) == saved["bw_lv"] + 1)
			check("부모 무기 카드 → 무기 레벨 +1 (%s)" % saved["pw"].title, p().get_weapon_level(saved["pw"]) == saved["pw_lv"] + 1)
			level_to(20)  # 한 프레임에 Lv 11 → 20 (연속 레벨업: Lv 15, 20 두 창이 대기)
		92:
			saved["lv"] = xp().level
			check("연속 레벨업: 첫 창은 Lv 15 (부모만)", ui().get_node("%TitleLabel").text.contains("Lv 15") and not ui().get_node("%BabySection").visible)
			pick("ParentCards", "단단한 품")
			confirm()
		95:
			check("이어서 Lv 20 창 (부모+아기)", ui().is_open and ui().get_node("%TitleLabel").text.contains("Lv 20") and ui().get_node("%BabySection").visible)
			check("아기 공격형 칸은 무기 카드", cards("BabyCards")[0].get_meta("data").effect == UpgradeData.Effect.WEAPON)
			pick("ParentCards", "숨 고르기")
			cards("BabyCards")[0].button_pressed = true
			confirm()
		98:
			check("아기 공격형 2번 고름", um().get_taken_tier(1, 1) == 2)
			check("숨 고르기: 부모 초당 회복 0.5", is_equal_approx(p().stats.hp_regen, 0.5))
			check("연속 레벨업 도달 Lv 20", saved["lv"] == 20)
			# 남은 대기 창 모두 처리 (부모 체력형 우선, 아기 보호형)
		99, 102, 105, 108, 111, 114, 117, 120, 123, 126, 129, 132, 135, 138, 141, 144:
			if ui().is_open:
				if ui().get_node("%ParentSection").visible: cards("ParentCards")[2].button_pressed = true
				if ui().get_node("%BabySection").visible: cards("BabyCards")[1].button_pressed = true
				confirm()
		150:
			check("대기 창 모두 처리됨", not ui().is_open and not paused)
			saved["p_atk"] = p().stats.attack_damage
			saved["b_atk"] = b().stats.attack_damage
			saved["b_weapons"] = b().get_weapon_names()
			key(KEY_2)
		160:
			check("전환됨", gm().get_state_name() == "BABY_ACTIVE")
			check("전환 후 아기 성장 유지 (공격력·무기)", b().stats.attack_damage == saved["b_atk"] and b().get_weapon_names() == saved["b_weapons"])
			var lv: int = xp().level
			# 다음 '부모만 해당' 레벨까지 올리기 → 창이 뜨면 안 됨
			var target := lv + 1
			while target % 5 != 0 or target % 10 == 0: target += 1
			saved["parent_only_lv"] = target
			level_to(target)
		163:
			check("부모가 쓰러진 뒤 부모 성장 레벨(Lv %d)에는 창 없음" % saved["parent_only_lv"], not ui().is_open and not paused)
			check("아기 단계에서도 선택 전 공격력 유지", p().stats.attack_damage == saved["p_atk"] and b().stats.attack_damage == saved["b_atk"])
			var target: int = xp().level + 1
			while target % 10 != 0: target += 1
			level_to(target)
		166:
			check("아기 성장 레벨: 아기 카드만", ui().is_open and not ui().get_node("%ParentSection").visible and cards("BabyCards").size() == 3)
			confirm()  # 고르지 않고 누르면? → 결정 버튼 꺼져 있어 동작 안 해야 함
		169:
			check("결정 버튼이 꺼져 있으면 창 유지", ui().is_open)
			cards("BabyCards")[0].button_pressed = true
			confirm()
		172:
			um()._taken["1:3"] = 4  # 아기 보호형 끝까지 받은 상태로
			check("다 배운 방향은 회복 카드", um()._next_card(1, 3).title == "한숨 돌리기")
			um().apply(load("res://data/upgrades/parent_health_3.tres"))
			check("유산 카드는 특별 능력으로 저장", p().specials.has("love_hug"))
			um().apply(load("res://data/upgrades/baby_guard_4.tres"))
			saved["regen_ok"] = is_equal_approx(b().stats.hp_regen, 0.25)
			b().start_invincible(0.0)
		200:
			b()._invincible_left = 0.0
			b().take_damage(20.0)
			saved["bhp"] = b().hp
		320:
			check("쑥쑥 회복: 2초에 약 0.5 회복", saved["regen_ok"] and b().hp > saved["bhp"] + 0.4 and b().hp < saved["bhp"] + 0.6)
			b()._invincible_left = 0.0
			b().take_damage(1000.0)
		325:
			check("GAME_OVER", gm().get_state_name() == "GAME_OVER")
			var before: int = xp().level
			xp().add_xp(100000)
			check("게임 오버 후 경험치·레벨업 없음", xp().level == before and not ui().is_open)
			gm().finish_run()
			check("결과 기록에 레벨", gm().last_result.level == before)
			print("RESULT fails=", fails)
			return true
	return false

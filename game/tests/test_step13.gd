extends SceneTree
# 실제 저장 파일 보호: _initialize 첫 줄에서 테스트 전용 저장 경로로 바꿈 (test_save_guard.gd)
const SaveGuard = preload("res://tests/test_save_guard.gd")
# 유산 점검: 부모가 쓰러지면 부모가 얻은 것 중 1개를 아기가 물려받음
#  A: 무기 물려받기 (창, 후보, 일시정지, 적용, HUD, 이후 아기 무기 카드로 계속 올리기)
#  B: 부모가 얻은 것이 없으면 창 없음
#  C: 호통 물려받기 → 아기가 맞을 때 적 밀쳐냄
#  D: 능력치 / 기본 공격 물려받기
#  E: 레벨업 창과 동시에 일어나면 레벨업 창 → 유산 창 순서

var frame := 0
var fails := 0
var main: Node
var saved := {}

func _initialize() -> void:
	SaveGuard.isolate(self, "step13")
	seed(3)
	new_run()

func new_run() -> void:
	if main:
		main.queue_free()
	main = (load("res://scenes/main/main.tscn") as PackedScene).instantiate()
	# Keep this fixture's staged scenarios on their original intervals.
	var picker = main.get_node("UpgradeManager")
	picker.config = picker.config.duplicate()
	picker.config.parent_choice_every = 5
	picker.config.baby_choice_every = 10
	main.result_delay = 9999.0
	root.add_child.call_deferred(main)
	set_deferred("current_scene", main)

func gm(): return root.get_node("GameManager")
func p(): return main.get_node("World/Parent")
func b(): return main.get_node("World/Baby")
func um(): return main.get_node("UpgradeManager")
func ui(): return main.get_node("LevelUpUI")
func hud(path: String): return main.get_node("Hud").get_node(path)
func U(name: String) -> UpgradeData: return load("res://data/upgrades/%s.tres" % name)
func W(id: String) -> WeaponData: return um().weapons[id]

func cards(box_name: String) -> Array:
	return ui().get_node("%" + box_name).get_children().filter(func(c): return not c.is_queued_for_deletion())

func pick(box_name: String, title_part: String) -> bool:
	for c in cards(box_name):
		if (c.get_meta("data") as UpgradeData).title.contains(title_part):
			c.button_pressed = true
			return true
	return false

func titles(box_name: String) -> Array:
	return cards(box_name).map(func(c): return c.get_meta("data").title)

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
	match frame:
		# ---------------- A: 무기 물려받기 ----------------
		5:
			main.get_node("EnemySpawner").enabled = false
			um().apply(U("parent_health_1"))           # 능력치
			um().apply(U("parent_speed_1"))            # 능력치
			um().apply(U("parent_health_3"))           # 부모의 사랑 (후보 아님)
			um().apply(U("parent_defense_4"))          # 호통
			um().apply(um().make_weapon_card(W("p_beam"), p()))
			um().apply(um().make_weapon_card(W("p_beam"), p()))  # 빛줄기 Lv2
			um().apply(um().make_weapon_card(W("p_shot"), p()))  # 기본 공격 Lv2
			saved.baby_hp = b().stats.max_hp
			p().debug_knock_down()
		10:
			check("A 전환됨", gm().get_state_name() == "BABY_ACTIVE")
			check("A 유산 창 열림 + 게임 멈춤", ui().is_open and ui().is_inherit and paused)
			check("A 제목 '유산'", ui().get_node("%TitleLabel").text == "유산")
			check("A 레벨업 칸은 숨김", not ui().get_node("%ParentSection").visible and not ui().get_node("%BabySection").visible)
			var t := titles("InheritCards")
			print("  후보: ", t)
			check("A 후보 5개 (무기 2, 능력치 2, 호통)", t.size() == 5)
			check("A 후보에 빛줄기·보호의 빛", t.has("빛줄기") and t.has("보호의 빛"))
			check("A 후보에 고른 능력치 카드·호통", t.has(U("parent_health_1").title) and t.has(U("parent_speed_1").title) and t.has(U("parent_defense_4").title))
			check("A 부모의 사랑 카드는 후보 아님", not t.has(U("parent_health_3").title))
			check("A 부모의 사랑은 그대로 발동 (아기 보호막 20)", b().shield == 20.0)
			check("A 고르기 전엔 결정 꺼짐", ui().confirm_button.disabled)
			pick("InheritCards", "빛줄기")
		12:
			check("A 고르면 결정 켜짐", not ui().confirm_button.disabled)
			ui().confirm_button.pressed.emit()
		14:
			check("A 창 닫히고 게임 계속", not ui().is_open and not paused)
			check("A 아기 빛줄기 Lv2", b().get_weapon_level(W("p_beam")) == 2)
			check("A 다른 것은 안 받음 (HP 그대로, 호통 없음)", b().stats.max_hp == saved.baby_hp and not b().specials.has("roar_knockback"))
			check("A GameManager.inherited", gm().inherited == "빛줄기 Lv2")
		20:
			check("A HUD 상태 '유산: 빛줄기 Lv2'", hud("%MainStatus").text.contains("유산: 빛줄기 Lv2"))
			check("A HUD 무기 줄에 빛줄기 Lv2 (유산)", hud("%WeaponLines").text.contains("빛줄기 Lv2") and hud("%WeaponLines").text.contains("(유산)"))
			var beam_offered := false
			for i in 40:
				var c: UpgradeData = um()._attack_card(UpgradeData.Owner.BABY)
				if c.special_id == "p_beam":
					beam_offered = c.owner == UpgradeData.Owner.BABY and c.tier == 3
			check("A 아기 공격형 카드에 물려받은 빛줄기 Lv3 이 나올 수 있음", beam_offered)
			um().apply(um().make_weapon_card(W("p_beam"), b(), UpgradeData.Owner.BABY))
			check("A 아기가 빛줄기를 Lv3 으로 올림", b().get_weapon_level(W("p_beam")) == 3)
			gm().finish_run()
			check("A 결과에 유산 기록", gm().last_result.get("inherited") == "빛줄기 Lv2")
			root.get_node("SaveManager").reset_all()
			new_run()

		# ---------------- B: 얻은 것 없음 ----------------
		30:
			main.get_node("EnemySpawner").enabled = false
			check("B 새 판: inherited 비어 있음", gm().inherited == "")
			p().debug_knock_down()
		35:
			check("B 얻은 것 없으면 유산 창 안 열림", gm().get_state_name() == "BABY_ACTIVE" and not ui().is_open and not paused)
			new_run()

		# ---------------- C: 호통 ----------------
		45:
			main.get_node("EnemySpawner").enabled = false
			# 개발용 8번 키처럼 카드 없이 특별 능력 이름만 넣어도 후보가 되는지
			p().specials.append_array(["love_hug", "love_shout", "love_umbrella", "roar_knockback"])
			p().debug_knock_down()
		50:
			check("C 8번 키로 얻은 능력: 후보는 호통 1개", titles("InheritCards") == [U("parent_defense_4").title])
			pick("InheritCards", U("parent_defense_4").title)
		52:
			ui().confirm_button.pressed.emit()
		54:
			check("C 아기가 호통을 가짐", b().specials.has("roar_knockback"))
			var d: EnemyData = (load("res://data/enemies/cold_virus.tres") as EnemyData).duplicate()
			d.move_speed = 0.0; d.contact_damage = 0.0; d.max_hp = 9999.0
			var e: Node2D = (load("res://scenes/enemies/enemy.tscn") as PackedScene).instantiate()
			e.data = d
			e.global_position = b().global_position + Vector2(60, 0)
			main.get_node("World/Enemies").add_child(e)
			saved.enemy = e
		56:
			saved.dist = (saved.enemy.global_position - b().global_position).length()
			b()._invincible_left = 0.0
			b().take_damage(5.0)
		70:
			var dist: float = (saved.enemy.global_position - b().global_position).length()
			check("C 아기가 맞으면 호통으로 적 밀려남 (%.0f → %.0f)" % [saved.dist, dist], dist > saved.dist + 40.0)
			new_run()

		# ---------------- D: 능력치 / 기본 공격 ----------------
		80:
			main.get_node("EnemySpawner").enabled = false
			um().apply(U("parent_health_1"))
			um().apply(um().make_weapon_card(W("p_shot"), p()))
			um().apply(um().make_weapon_card(W("p_shot"), p()))  # 기본 공격 Lv3
			saved.hp = b().stats.max_hp
			p().debug_knock_down()
		85:
			var cs: Array = cards("InheritCards").map(func(c): return c.get_meta("data"))
			var shot_card: UpgradeData = cs.filter(func(c): return c.special_id == "p_shot")[0]
			check("D 기본 공격 후보 설명", shot_card.description.contains("Lv 3"))
			pick("InheritCards", U("parent_health_1").title)
		87:
			ui().confirm_button.pressed.emit()
		89:
			check("D 능력치 물려받기: 아기 최대 HP +%d" % U("parent_health_1").value, is_equal_approx(b().stats.max_hp, saved.hp + U("parent_health_1").value))
			check("D 원본 카드는 그대로 (owner 부모)", U("parent_health_1").owner == UpgradeData.Owner.PARENT)
			check("D 기본 공격은 안 받음", b().shot_level == 1)
			# 기본 공격 카드를 직접 적용해 보기
			var card := UpgradeData.new()
			card.effect = UpgradeData.Effect.WEAPON; card.special_id = "p_shot"; card.tier = 3; card.title = "보호의 빛"
			um().inherit(card)
			check("D 기본 공격 물려받기 → 아기 기본 공격 Lv3", b().shot_level == 3)
			new_run()

		# ---------------- E: 레벨업 창과 겹침 ----------------
		100:
			main.get_node("EnemySpawner").enabled = false
			um().apply(U("parent_speed_1"))
			var xp = main.get_node("ExperienceSystem")
			while xp.level < 10: xp.debug_level_up()
			# 5, 10 레벨 창이 대기 중인 상태에서 부모가 쓰러짐
		101:
			# Lv 5 창이 열려 있는 동안 부모가 쓰러짐 (Lv 10 창은 대기 중)
			check("E Lv 5 창 열림 (부모 카드 있음)", ui().is_open and ui().get_node("%ParentSection").visible)
			p().debug_knock_down()
		105:
			check("E 열린 레벨업 창은 그대로 (유산 창은 기다림)", ui().is_open and not ui().is_inherit)
			_finish_levelups()
		200:
			check("E 레벨업 다 고른 뒤 유산 창", ui().is_open and ui().is_inherit)
			check("E 후보에 부모 카드 (%s)" % [titles("InheritCards")], titles("InheritCards").has(U("parent_speed_1").title))
			pick("InheritCards", U("parent_speed_1").title)
		202:
			ui().confirm_button.pressed.emit()
		204:
			check("E 유산 다음에 기다리던 Lv 10 창 (아기 카드만)", ui().is_open and not ui().is_inherit and ui().get_node("%TitleLabel").text.contains("10") and not ui().get_node("%ParentSection").visible and ui().get_node("%BabySection").visible)
			check("E 유산 적용됨", gm().inherited == U("parent_speed_1").title)
			_finish_levelups()
		206:
			check("E 끝: 창 닫힘, 게임 계속", not ui().is_open and not paused)
			print("RESULT fails=", fails)
			return true
	if frame > 105 and frame < 200 and ui().is_open and not ui().is_inherit:
		_finish_levelups()
	return false

func _finish_levelups() -> void:
	# 보이는 칸마다 첫 카드를 고르고 결정
	for box in ["ParentCards", "BabyCards"]:
		var section := "ParentSection" if box == "ParentCards" else "BabySection"
		if ui().get_node("%" + section).visible and not cards(box).is_empty():
			cards(box)[0].button_pressed = true
	ui().confirm_button.pressed.emit()

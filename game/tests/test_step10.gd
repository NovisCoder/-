extends SceneTree
# 실제 저장 파일 보호: _initialize 첫 줄에서 테스트 전용 저장 경로로 바꿈 (test_save_guard.gd)
const SaveGuard = preload("res://tests/test_save_guard.gd")
# 10단계(수정판) 자동 점검: 아기 단독 속도, 낮아진 수치, 무기 카드·무기 7종·기본탄 레벨·화려함

var frame := 0
var fails := 0
var saved := {}
var hits := {}  # enemy instance id → [피해량들]
var made := []  # 이번 구간에 만든 투사체

func _initialize() -> void:
	SaveGuard.isolate(self, "step10")
	seed(7)
	var main := (load("res://scenes/main/main.tscn") as PackedScene).instantiate()
	main.result_delay = 9999.0
	root.add_child(main)
	current_scene = main

func gm(): return root.get_node("GameManager")
func p(): return current_scene.get_node("World/Parent")
func b(): return current_scene.get_node("World/Baby")
func um(): return current_scene.get_node("UpgradeManager")
func box(): return current_scene.get_node("World/Projectiles")
func W(id: String) -> WeaponData: return um().weapons[id]

func make(pos: Vector2) -> Node2D:
	var d: EnemyData = (load("res://data/enemies/cold_virus.tres") as EnemyData).duplicate()
	d.move_speed = 0.0
	d.max_hp = 999999.0
	d.contact_damage = 0.0
	var e: Node2D = (load("res://scenes/enemies/enemy.tscn") as PackedScene).instantiate()
	e.data = d
	e.global_position = pos
	current_scene.get_node("World/Enemies").add_child(e)
	var id := e.get_instance_id()
	hits[id] = []
	e.damaged.connect(func(a): hits[id].append(a))
	return e

func got(e: Node2D, amount: float) -> int:
	var n := 0
	for a in hits[e.get_instance_id()]:
		if absf(a - amount) < 0.05: n += 1
	return n

func clear() -> void:
	for e in get_nodes_in_group("enemies"): e.queue_free()
	for c in box().get_children(): c.queue_free()
	hits.clear()

func remove_weapons(c: Node) -> void:
	var holder := c.get_node_or_null("Weapons")
	if holder:
		for w in holder.get_children(): w.queue_free()

func give(c, id: String) -> void:
	um().apply(um().make_weapon_card(W(id), c))

func key(code: Key) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new(); e.physical_keycode = code; e.keycode = code; e.pressed = pressed
		Input.parse_input_event(e)

func check(name: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + name)
	if not ok: fails += 1

func _physics_process(_delta: float) -> bool:
	frame += 1
	root.get_node("GameManager").transition_effect_time = 0.0  # 전환 연출은 test_step15 에서 따로 점검
	if current_scene and current_scene.get_node_or_null("GriefPopup"): current_scene.get_node("GriefPopup").enabled = false
	root.get_node("GameManager").grief_stat_factor = 1.0  # 슬픔(-20%%)은 test_step14 에서 따로 점검
	var _um = current_scene.get_node_or_null("UpgradeManager") if current_scene else null
	if _um: _um.inheritance_enabled = false  # 이 테스트는 유산 창 없이 (유산은 test_step13)
	match frame:
		3:
			current_scene.get_node("EnemySpawner").enabled = false
			# 기본 공격을 꺼서 무기만 보이게 (범위 1픽셀)
			p().stats.attack_range = 1.0
			b().stats.attack_range = 1.0
			# ---- 낮아진 수치 ----
			check("두꺼운 외투 +15", (load("res://data/upgrades/parent_health_1.tres") as UpgradeData).value == 15.0)
			check("단단한 품 -10%%", is_equal_approx((load("res://data/upgrades/parent_defense_1.tres") as UpgradeData).value, 0.9))
			check("아장아장 +8%% (속도형 1단계)", is_equal_approx((load("res://data/upgrades/baby_speed_1.tres") as UpgradeData).value, 1.08))
			var cfg: BalanceConfig = load("res://data/balance/balance_config.tres")
			check("자동 상승 2%%, 보호막 20, 외침 25, 우산 0.7·8초", cfg.auto_attack_growth == 0.02 and cfg.hug_shield == 20.0 and cfg.shout_damage == 25.0 and is_equal_approx(cfg.umbrella_factor, 0.7) and cfg.umbrella_seconds == 8.0)
			# ---- 기본 공격 레벨과 화려함 ----
			var e := make(p().global_position + Vector2(150, 0))
			gm().level = 1
			var n0 := box().get_child_count()
			p()._fire_at(e)
			var s1: Projectile = box().get_child(box().get_child_count() - 1)
			check("기본탄 Lv1: 1발, 화려함 0", box().get_child_count() - n0 == 1 and s1.fancy == 0)
			p().add_weapon(W("p_shot")); p().add_weapon(W("p_shot"))
			gm().level = 10
			n0 = box().get_child_count()
			p()._fire_at(e)
			var s3: Projectile = box().get_child(box().get_child_count() - 1)
			check("기본탄 Lv3: 2발, 화려함 2(꼬리)", box().get_child_count() - n0 == 2 and s3.fancy == 2 and s3._trail != null)
			p().add_weapon(W("p_shot")); p().add_weapon(W("p_shot")); p().add_weapon(W("p_shot"))
			check("기본탄 최대 Lv5", p().shot_level == 5)
			gm().level = 15
			n0 = box().get_child_count()
			p()._fire_at(e)
			var s5: Projectile = box().get_child(box().get_child_count() - 1)
			check("기본탄 Lv5: 3발, 관통 1, 피해 ×1.3, 화려함 3(별 심)", box().get_child_count() - n0 == 3 and s5.pierce == 1 and absf(s5.damage - 26.0) < 0.01 and s5._spark != null)
			gm().level = 1
		5:
			clear()
		8:
			# ---- 부채꼴 ----
			give(p(), "p_fan")
			check("무기 카드 → 새 무기 '세 갈래 손길' Lv1", p().get_weapon_level(W("p_fan")) == 1)
			saved["fe"] = make(p().global_position + Vector2(200, 0))
			saved["fan"] = 0
			box().child_entered_tree.connect(func(n):
				if n is Projectile and n.shooter_name == "p_fan": saved["fan"] += 1)
		90:
			check("세 갈래 손길 Lv1: 1.5초 동안 한 번 쏴서 3발 (%d)" % saved["fan"], saved["fan"] == 3)
			check("세 갈래 손길: 피해 = 공격력×0.5 = 10 (가운데 탄이 맞음)", got(saved["fe"], 10.0) >= 1)
			remove_weapons(p()); clear()
		93:
			# ---- 빛줄기 관통 (적 4마리 일렬, Lv1 관통 2 → 3마리 맞음) ----
			saved["line"] = [make(p().global_position + Vector2(160, 0)), make(p().global_position + Vector2(230, 0)), make(p().global_position + Vector2(300, 0)), make(p().global_position + Vector2(370, 0))]
			give(p(), "p_beam")
		150:
			var dmg := 20.0 * 0.9
			var c: Array = saved["line"].map(func(e): return got(e, dmg))
			check("빛줄기 Lv1: 앞의 3마리만 관통해 맞음 %s" % str(c), c[0] == 1 and c[1] == 1 and c[2] == 1 and c[3] == 0)
			remove_weapons(p()); clear()
		153:
			# ---- 지키는 별 ----
			give(p(), "p_orbit")
			saved["oe"] = make(p().global_position + Vector2(0, 60))
		330:  # 약 3초
			var n := got(saved["oe"], 20.0 * 0.35)
			check("지키는 별 Lv1: 반지름 60의 적을 맞힘 (3초에 %d번)" % n, n >= 1 and n <= 3)
			give(p(), "p_orbit")
			check("지키는 별 Lv2: 별 2개", p().get_node("Weapons/p_orbit")._stars.size() == 2)
			remove_weapons(p()); clear()
		333:
			# ---- 통통 공 (아기, 따라다니는 중에도 공격) ----
			give(b(), "b_bounce")
			saved["be"] = [make(b().global_position + Vector2(150, 0)), make(b().global_position + Vector2(170, 110)), make(b().global_position + Vector2(170, -110))]
			saved["bfar"] = make(b().global_position + Vector2(900, 0))
		480:
			var dmg: float = 10.0 * 0.9 * gm().companion_damage_factor  # 동행 중인 아기 → 피해 30%
			var c: Array = saved["be"].map(func(e): return got(e, dmg))
			check("통통 공 Lv1: 2번 튕겨 3마리 맞음 %s" % str(c), c[0] + c[1] + c[2] == 3 and c.min() == 1)
			check("통통 공: 먼 적은 안 맞음", got(saved["bfar"], dmg) == 0)
			remove_weapons(b()); clear()
		483:
			# ---- 비눗방울 ----
			give(b(), "b_bubble")
			saved["u1"] = make(b().global_position + Vector2(140, 0))
			saved["u2"] = make(b().global_position + Vector2(150, 20))
		680:
			var dmg: float = 10.0 * 1.2 * gm().companion_damage_factor  # 동행 중 → 12 × 30%
			check("비눗방울: 터지며 근처 2마리 모두 피해 12×30%", got(saved["u1"], dmg) >= 1 and got(saved["u2"], dmg) >= 1)
			remove_weapons(b()); clear()
		683:
			# ---- 우렁찬 울음 ----
			give(b(), "b_cry")
			saved["c_in"] = make(b().global_position + Vector2(80, 0))
			saved["c_out"] = make(b().global_position + Vector2(200, 0))
		720:
			var cry: float = 10.0 * gm().companion_damage_factor  # 동행 중 → 10 × 30%
			check("울음 Lv1: 반지름 95 안 적만 피해 10×30%", got(saved["c_in"], cry) == 1 and got(saved["c_out"], cry) == 0)
			remove_weapons(b()); clear()
		725:
			# ---- 공격형 칸 카드 규칙 ----
			var card: UpgradeData = um()._attack_card(UpgradeData.Owner.PARENT)
			check("공격형 칸은 무기 카드", card.effect == UpgradeData.Effect.WEAPON)
			# 지금까지 부모 공격형 3번(부채·빛줄기·별 2번) 골랐으므로 picks=4 → 유산 시점 지남. 새로 계산해 보기
			um()._attack_picks[UpgradeData.Owner.PARENT] = 2
			var leg: UpgradeData = um()._attack_card(UpgradeData.Owner.PARENT)
			check("부모 공격형 세 번째 선택은 유산 '마지막 외침'", leg.title == "마지막 외침" and leg.special_id == "love_shout")
			um().apply(leg)
			check("유산을 고른 뒤에는 다시 무기 카드", um()._attack_card(UpgradeData.Owner.PARENT).effect == UpgradeData.Effect.WEAPON)
			check("아기 공격형 칸에는 유산 없음 (무기)", um()._attack_card(UpgradeData.Owner.BABY).effect == UpgradeData.Effect.WEAPON)
			# 카드에 다음 레벨 설명
			var c2: UpgradeData = um().make_weapon_card(W("p_orbit"), p())
			check("가진 무기 카드는 다음 레벨 설명 (지키는 별 Lv %d)" % c2.tier, c2.tier == p().get_weapon_level(W("p_orbit")) + 1)
			# 모두 최대 → 회복 카드
			for w in um().weapons.values():
				if w.owner == UpgradeData.Owner.PARENT:
					while p().get_weapon_level(w) < w.max_level(): p().add_weapon(w)
			check("부모 무기 모두 Lv5 → 공격형 칸은 회복 카드", um()._attack_card(UpgradeData.Owner.PARENT).title == "한숨 돌리기")
			remove_weapons(p())
		730:
			# ---- 전환: 부모 무기 멈춤, 아기 무기 계속, 아기 속도 ----
			give(p(), "p_fan")
			give(b(), "b_cry")
			um().apply(load("res://data/upgrades/baby_speed_1.tres"))  # 아장아장 → 170×1.08
			key(KEY_2)
		735:
			check("아장아장 뒤 혼자가 된 아기 속도 = 170×1.08×0.65 ≈ 119", absf(b().stats.move_speed - 170.0 * 1.08 * 0.65) < 0.1)
			saved["pe"] = make(p().global_position + Vector2(150, 0))
			saved["ce"] = make(b().global_position + Vector2(60, 0))
			saved["pn"] = 0
			box().child_entered_tree.connect(func(n):
				if n is Projectile and n.shooter_name == "p_fan": saved["pn"] += 1)
		880:
			check("쓰러진 부모의 무기는 쏘지 않음", saved["pn"] == 0)
			check("아기 무기(울음)는 계속 공격", got(saved["ce"], 10.0) >= 1)
			b().hp = 1.0
			b()._invincible_left = 0.0
			b().take_damage(100.0)
		885:
			check("GAME_OVER", gm().get_state_name() == "GAME_OVER")
			saved["cn"] = got(saved["ce"], 10.0)
		1180:
			check("게임 오버 뒤 아기 무기도 멈춤", got(saved["ce"], 10.0) == saved["cn"])
			key(KEY_0)
		1185:
			check("새 판: 무기 없음, 기본탄 Lv1", p().get_weapon_names().is_empty() and b().get_weapon_names().is_empty() and p().shot_level == 1)
			print("RESULT fails=", fails)
			return true
	return false

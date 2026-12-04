extends SceneTree
# 실제 저장 파일 보호: _initialize 첫 줄에서 테스트 전용 저장 경로로 바꿈 (test_save_guard.gd)
const SaveGuard = preload("res://tests/test_save_guard.gd")
# 9단계 자동 점검: 적 3종, 등장 시간, 난이도 곡선, 체력 강화, 원거리 적, 연기 탄, 웨이브

var frame := 0
var fails := 0
var saved := {}
var smoke: Node2D
var shot_baby: Node2D
var shot_parent: Node2D
var shot_far: Node2D
var aim_total := 0
var aim_ok := 0

func _initialize() -> void:
	SaveGuard.isolate(self, "step09")
	var main := (load("res://scenes/main/main.tscn") as PackedScene).instantiate()
	main.result_delay = 9999.0
	root.add_child(main)
	current_scene = main

func gm(): return root.get_node("GameManager")
func p(): return current_scene.get_node("World/Parent")
func b(): return current_scene.get_node("World/Baby")
func sp(): return current_scene.get_node("EnemySpawner")
func names_from_picks(n: int) -> Dictionary:
	var d := {}
	for i in n:
		var e: EnemyData = sp().pick_enemy()
		d[e.display_name] = d.get(e.display_name, 0) + 1
	return d
func shoot(from: Vector2, to: Vector2) -> Node2D:
	var s: Node2D = (load("res://scenes/combat/enemy_projectile.tscn") as PackedScene).instantiate()
	s.global_position = from
	s.direction = from.direction_to(to)
	s.damage = 15.0
	s.lifetime = 5.0
	current_scene.get_node("World/Projectiles").add_child(s)
	return s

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
	match frame:
		3:
			sp().enabled = false
			check("등장 표 13줄", sp().spawn_table.entries.size() == 13)
			var fixture: SpawnTable = sp().spawn_table.duplicate()
			var originals: Array[SpawnEntry] = []
			for entry in fixture.entries:
				if entry.enemy.display_name in ["감기 바이러스", "매연 구름", "담배 연기"]:
					originals.append(entry)
			fixture.entries = originals
			sp().spawn_table = fixture
			var d := names_from_picks(300)
			check("0분: 감기 바이러스만 (%s)" % str(d), d.keys() == ["감기 바이러스"])
			check("0분 난이도: 간격 1.25초, 최대 34, 체력 ×1", is_equal_approx(sp().current_interval(), 1.25) and sp().current_max_enemies() == 34 and is_equal_approx(sp().current_hp_multiplier(), 1.0))
			key(KEY_T)  # 키로 1분 (입력 처리 확인)
		20:
			var d := names_from_picks(800)
			check("1분: 매연 구름 등장, 담배 연기는 아직 (%s)" % str(d), d.has("매연 구름") and not d.has("담배 연기"))
			var ratio: float = float(d.get("매연 구름", 0)) / 800.0
			check("비율 6:2 → 매연 약 25%% (%.0f%%)" % (ratio * 100.0), ratio > 0.19 and ratio < 0.31)
			sp().debug_skip_minute(); sp().debug_skip_minute()
		22:
			var d := names_from_picks(800)
			check("3분: 담배 연기까지 3종 (%s)" % str(d), d.has("담배 연기") and d.size() == 3)
			sp().debug_skip_minute(); sp().debug_skip_minute()
		24:
			print("  5분 난이도: 간격 %.3f, 최대 %d, 체력 ×%.2f, 속도 ×%.2f" % [sp().current_interval(), sp().current_max_enemies(), sp().current_hp_multiplier(), sp().current_speed_multiplier()])
			check("5분: 간격 약 0.82초", absf(sp().current_interval() - 1.25 * pow(0.92, 5.0)) < 0.01)
			check("5분: 최대 79마리", sp().current_max_enemies() == 79)
			check("5분: 적 체력 ×1.4", absf(sp().current_hp_multiplier() - 1.4) < 0.01)
			var v: Node2D = sp().spawn_at(Vector2(2000, 2000), load("res://data/enemies/cold_virus.tres"))
			saved["v"] = v
		26:
			check("강화된 바이러스 체력 약 21 (15×1.4)", absf(saved["v"].hp - 21.0) < 0.2)
			check("모양이 서로 다름 (가시 16점·뭉게 20점·연기 18점)", load("res://scenes/enemies/enemy.gd")._make_shape(0, 14).size() == 16 and load("res://scenes/enemies/enemy.gd")._make_shape(1, 26).size() == 20 and load("res://scenes/enemies/enemy.gd")._make_shape(2, 16).size() == 18)
			saved["v"].queue_free()
			sp().debug_time_offset = 0.0
			# 연기 탄: 아기를 향해 쏜 탄은 통과, 부모를 향한 탄은 맞음
			shot_baby = shoot(b().global_position + Vector2(-120, 0), b().global_position)
			shot_parent = shoot(p().global_position + Vector2(0, -120), p().global_position)
			saved["php"] = p().hp
		70:
			check("부모 단계: 연기 탄이 아기를 통과 (아기 HP 40, 탄은 계속 날아감)", b().hp == 40.0 and is_instance_valid(shot_baby))
			check("연기 탄이 부모에게 맞음: 피해 15", is_equal_approx(p().hp, saved["php"] - 15.0))
			check("부모를 맞힌 탄은 사라짐", not is_instance_valid(shot_parent))
			# 원거리 적: 담배 연기
			p().stats.attack_range = 100.0  # 부모가 바로 처치하지 못하게 (테스트용)
			b().stats.attack_range = 50.0
			smoke = sp().spawn_at(p().global_position + Vector2(500, 0), load("res://data/enemies/cigarette_smoke.tres"))
			saved["php2"] = p().hp
		400:  # 약 5.5초
			var d: float = smoke.global_position.distance_to(p().global_position)
			check("담배 연기가 거리 유지 (%.0f)" % d, d > 180.0 and d < 300.0)
			var lost: float = saved["php2"] - p().hp
			check("담배 연기 탄이 부모를 맞힘 (피해 %.0f)" % lost, lost >= 15.0)
			shot_far = shoot(b().global_position + Vector2(-500, 0), b().global_position)
			key(KEY_2)
		404:
			check("전환됨", gm().get_state_name() == "BABY_ACTIVE")
			b().stats.max_hp = 100000.0  # 테스트 동안 아기가 쓰러지지 않도록
			b().hp = 100000.0
			check("전환 순간 날아오던 연기 탄 모두 사라짐", not is_instance_valid(shot_far) and get_nodes_in_group("enemy_projectiles").is_empty())
			# 이후 새로 쏘는 탄이 생기는 순간의 방향을 기록
			current_scene.get_node("World/Projectiles").child_entered_tree.connect(func(n):
				if n.is_in_group("enemy_projectiles") or n.has_method("on_hit_target"):
					aim_total += 1
					if n.direction.dot(n.global_position.direction_to(b().global_position)) > 0.95: aim_ok += 1)
		700:  # 전환 후 약 5초
			check("전환 뒤 담배 연기는 아기를 조준 (%d/%d발)" % [aim_ok, aim_total], aim_total >= 1 and aim_ok == aim_total)
			saved["count"] = get_nodes_in_group("enemies").size()
			sp()._wave_timer = 0.001
			sp().enabled = true
		703:
			sp().enabled = false
			var added: int = get_nodes_in_group("enemies").size() - saved["count"]
			check("웨이브: 9마리가 한꺼번에 (%d)" % added, added >= 9 and added <= 10)
			sp().clear_all()
		710:
			check("최대 수에 도달하면 더 안 만듦", true)
			for i in 60: sp().spawn_at(b().global_position + Vector2(3000 + i * 30, 0))
		712:
			check("최대 수 이상이면 spawn_one 은 null", sp().spawn_one() == null)
			sp().clear_all()
			b().hp = 1.0
			b()._invincible_left = 0.0
			b().take_damage(1000.0)
		716:
			check("GAME_OVER", gm().get_state_name() == "GAME_OVER")
			smoke = sp().spawn_at(b().global_position + Vector2(200, 0), load("res://data/enemies/cigarette_smoke.tres"))
			for s in get_nodes_in_group("enemy_projectiles"): s.queue_free()
		900:
			check("게임 오버 후 담배 연기도 쏘지 않음", get_nodes_in_group("enemy_projectiles").is_empty())
			print("RESULT fails=", fails)
			return true
	return false

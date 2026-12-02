extends SceneTree
# 실제 저장 파일 보호: _initialize 첫 줄에서 테스트 전용 저장 경로로 바꿈 (test_save_guard.gd)
const SaveGuard = preload("res://tests/test_save_guard.gd")
# 재현성 점검 (Milestone 02-B)
#  A: 지키는 별 재타격 간격 = 게임 시간 0.5초 (보통 속도)
#  B: 슬로모션(시간 배율 0.25)에서도 게임 시간 0.5초 (실제 시간이 아님)
#  C: 일시정지 중에는 재타격 대기가 흐르지 않음
#  D: 사라진 적의 타격 기록이 남지 않음
#  E: 피해량은 그대로 (공격력 × 0.35)
#  F: 화면 흔들림이 전역 난수를 소비하지 않음
# 시간은 엔진이 넘겨주는 물리 delta 를 일시정지가 아닐 때만 더한 "게임 시계"로 잽니다.

const MAX_FRAMES := 2000
const PAUSE_FRAMES := 90
const COOLDOWN := 0.5

var frame := 0
var fails := 0
var clock := 0.0          # 게임 시계 (초)
var phase := ""
var hits: Array = []      # [게임 시각, 피해량]
var all_amounts: Array = []
var enemy: Node2D
var weapon: Node
var phase_end := 0
var c_first_hit := -1.0
var c_pause_left := -1
var c_paused_done := false
var d_wait := 0
var main: Node

func _initialize() -> void:
	SaveGuard.isolate(self, "step16")
	seed(16)
	main = (load("res://scenes/main/main.tscn") as PackedScene).instantiate()
	main.result_delay = 9999.0
	root.add_child(main)
	current_scene = main

func p(): return main.get_node("World/Parent")
func b(): return main.get_node("World/Baby")
func um(): return main.get_node("UpgradeManager")

func check(name: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + name)
	if not ok: fails += 1

func make_target(pos: Vector2) -> Node2D:
	var d: EnemyData = (load("res://data/enemies/cold_virus.tres") as EnemyData).duplicate()
	d.move_speed = 0.0
	d.max_hp = 999999.0
	d.contact_damage = 0.0
	var e: Node2D = (load("res://scenes/enemies/enemy.tscn") as PackedScene).instantiate()
	e.data = d
	e.global_position = pos
	main.get_node("World/Enemies").add_child(e)
	e.damaged.connect(func(a):
		hits.append([clock, a])
		all_amounts.append(a))
	return e

## 같은 구간의 연속 타격 간격 (게임 초)
func intervals() -> Array:
	var out := []
	for i in range(1, hits.size()):
		out.append(snappedf(hits[i][0] - hits[i - 1][0], 0.0001))
	return out

## 간격이 모두 [0.5, 0.5 + 한 물리 프레임(+여유)] 안에 있는가
func intervals_ok(iv: Array, step: float) -> bool:
	if iv.is_empty():
		return false
	for x in iv:
		if x < COOLDOWN - 0.002 or x > COOLDOWN + step * 2.0 + 0.002:
			return false
	return true

func _physics_process(delta: float) -> bool:
	frame += 1
	if not paused:
		clock += delta
	# 별에 계속 겹치도록 적을 첫 번째 별 위치로 옮김 (적 스스로는 움직이지 않음)
	if is_instance_valid(enemy) and weapon and is_instance_valid(weapon) and not weapon._stars.is_empty():
		enemy.global_position = weapon._stars[0].global_position

	if frame == 3:
		main.get_node("EnemySpawner").enabled = false
		# 기본 공격 완전히 끄기 (별 피해만 보이게). 동행 아기는 부모 뒤 60px = 별 궤도 반지름에 서므로
		# 1px 범위로는 별에 붙은 적을 쏠 수 있어 음수로 둠
		p().stats.attack_range = -1.0
		b().stats.attack_range = -1.0
		um().apply(um().make_weapon_card(um().weapons["p_orbit"], p()))
		weapon = p().get_node("Weapons/p_orbit")
		enemy = make_target(p().global_position + Vector2(0, 60))
		phase = "A"
		phase_end = frame + 200
		hits.clear()

	elif phase == "A" and frame >= phase_end:
		var iv := intervals()
		print("  A 간격 ", iv)
		check("A 보통 속도: 재타격 간격 = 게임 0.5초 (%d번 맞음)" % hits.size(), hits.size() >= 5 and intervals_ok(iv, 1.0 / 60.0))
		Engine.time_scale = 0.25
		phase = "B"
		phase_end = frame + 600  # 실제 약 10초 = 게임 약 2.5초
		hits.clear()

	elif phase == "B" and frame >= phase_end:
		var iv := intervals()
		print("  B 간격 ", iv)
		check("B 슬로모션 0.25: 재타격 간격도 게임 0.5초 (%d번 맞음)" % hits.size(), hits.size() >= 4 and intervals_ok(iv, 0.25 / 60.0))
		Engine.time_scale = 1.0
		phase = "C"
		hits.clear()

	elif phase == "C":
		if c_pause_left < 0 and not c_paused_done and hits.size() >= 1:
			c_first_hit = hits[0][0]
			paused = true
			c_pause_left = PAUSE_FRAMES
		elif c_pause_left > 0:
			c_pause_left -= 1
			if c_pause_left == 0:
				paused = false
				c_paused_done = true
		elif c_paused_done and hits.size() >= 2:
			var gap: float = hits[1][0] - c_first_hit
			check("C 일시정지(실제 %.1f초) 뒤에도 재타격은 게임 0.5초 뒤 (%.3f)" % [PAUSE_FRAMES / 60.0, gap], gap >= COOLDOWN - 0.002 and gap <= COOLDOWN + 2.0 / 60.0 + 0.002)
			enemy.queue_free()
			phase = "D"
			d_wait = 0

	elif phase == "D":
		d_wait += 1
		if d_wait == 45:  # 0.75초 > 재타격 간격
			check("D 사라진 적의 타격 기록 정리 (남은 %d개)" % weapon._next_hit.size(), weapon._next_hit.is_empty())
			var expect: float = weapon.damage()
			var same := not all_amounts.is_empty()
			for a in all_amounts:
				same = same and absf(a - expect) < 0.001
			check("E 피해량 그대로: 공격력×0.35 = %.2f" % expect, same and absf(expect - p().stats.attack_damage * 0.35) < 0.001)
			phase = "F"

	elif phase == "F":
		var fx = main.get_node("TransitionEffect")
		seed(99)
		var ref := [randf(), randf(), randf()]
		seed(99)
		fx._shake_until = Time.get_ticks_msec() + 10000
		for i in 5:
			fx._process(0.016)
		var shook: bool = fx.camera != null and fx.camera.offset != Vector2.ZERO
		var after := [randf(), randf(), randf()]
		fx._shake_until = 0
		fx._process(0.016)
		check("F 화면 흔들림이 실제로 일어남", shook)
		check("F 흔들림이 전역 난수를 소비하지 않음", after == ref)
		check("F 흔들림 끝나면 카메라 원위치", fx.camera.offset == Vector2.ZERO)
		print("RESULT fails=", fails)
		return true

	if frame > MAX_FRAMES:
		check("제한 시간 안에 모든 구간 완료 (멈춘 구간: %s)" % phase, false)
		Engine.time_scale = 1.0
		paused = false
		print("RESULT fails=", fails)
		return true
	return false

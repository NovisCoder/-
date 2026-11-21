extends SceneTree
# 피하면서 보석을 줍는 간단한 봇으로 한 판 플레이 (최대 12분)
var frame := 0
var down_at := -1.0
var down_level := 0
var main: Node

func _initialize() -> void:
	seed(int(OS.get_environment("SEED")) if OS.get_environment("SEED") != "" else randi())
	main = (load("res://scenes/main/main.tscn") as PackedScene).instantiate()
	main.result_delay = 9999.0
	root.add_child(main)
	current_scene = main

func _physics_process(_d: float) -> bool:
	frame += 1
	var gm = root.get_node("GameManager")
	var ui = main.get_node("LevelUpUI")
	if ui.is_open:
		if ui.get_node("%ParentSection").visible:
			var c = ui.get_node("%ParentCards").get_children().filter(func(x): return not x.is_queued_for_deletion())
			c[randi() % c.size()].button_pressed = true
		if ui.is_inherit:
			var ic = ui.get_node("%InheritCards").get_children().filter(func(x): return not x.is_queued_for_deletion())
			var pickc = ic[randi() % ic.size()]
			pickc.button_pressed = true
			print("  유산: ", pickc.get_meta("data").title)
		if ui.get_node("%BabySection").visible:
			var c2 = ui.get_node("%BabyCards").get_children().filter(func(x): return not x.is_queued_for_deletion())
			c2[randi() % c2.size()].button_pressed = true
		ui.get_node("%ConfirmButton").pressed.emit()
	if down_at < 0 and gm.get_state_name() == "BABY_ACTIVE":
		down_at = gm.parent_time
		down_level = main.get_node("ExperienceSystem").level
	if gm.get_state_name() == "GAME_OVER" or frame > 60 * 720:
		var bs = main.get_node("World/Baby")
		print("  아기 HP %d, 속도 %.0f (바이러스 %.0f)" % [bs.stats.max_hp, bs.get_move_speed(), 110.0 * gm.pace])
		print("RUN parent=%.0fs (Lv%d) baby=%.0fs total=%.0fs level=%d kills=%d" % [gm.parent_time, down_level, gm.baby_time, gm.parent_time + gm.baby_time, main.get_node("ExperienceSystem").level, gm.kills])
		return true
	var me = gm.current_target
	if me == null: return false
	# 피하기: 가까운 적일수록 강하게 밀어내는 방향
	var away := Vector2.ZERO
	for e in get_nodes_in_group("enemies"):
		var off: Vector2 = me.global_position - e.global_position
		var d := off.length()
		if d < 260.0 and d > 0.1:
			away += off.normalized() * pow((260.0 - d) / 260.0, 2) * 3.0
	for s in get_nodes_in_group("enemy_projectiles"):
		var off2: Vector2 = me.global_position - s.global_position
		if off2.length() < 120.0: away += off2.normalized() * 2.0
	# 보석 쪽으로 끌림
	var best = null
	var bd := INF
	for g in get_nodes_in_group("xp_gems"):
		var d2: float = me.global_position.distance_to(g.global_position)
		if d2 < bd: bd = d2; best = g
	var want := away
	if best and bd < 500.0:
		want += me.global_position.direction_to(best.global_position) * 0.8
	for a in ["move_left", "move_right", "move_up", "move_down"]: Input.action_release(a)
	if want.length() > 0.2:
		var dir := want.normalized()
		if dir.x < -0.38: Input.action_press("move_left")
		if dir.x > 0.38: Input.action_press("move_right")
		if dir.y < -0.38: Input.action_press("move_up")
		if dir.y > 0.38: Input.action_press("move_down")
	return false

extends SceneTree

const SaveGuard = preload("res://tests/test_save_guard.gd")
var failed := 0


func _initialize() -> void:
	SaveGuard.isolate(self, "step22")
	_run.call_deferred()


func _run() -> void:
	var scene: Node = load("res://scenes/main/main.tscn").instantiate()
	scene.get_node("EnemySpawner").enabled = false
	root.add_child(scene)
	current_scene = scene
	var rescue = scene.get_node("FrodoRescue")
	var gm = root.get_node("GameManager")
	var xp = scene.get_node("ExperienceSystem")
	var popup = scene.get_node("LevelUpUI")
	for expected in range(2, 7):
		xp.add_xp(xp.xp_needed())
		if expected == 6:
			# 실제 플레이의 경쟁 상황: 레벨업 창이 한 박자 늦게 열리기 전에 프로도 물리 처리가 먼저 돎
			rescue._physics_process(0.016)
			_check(not is_instance_valid(rescue.intro), "Story waits while the Lv 6 card is still pending")
		await process_frame
		await process_frame
		_check(popup.is_open and not is_instance_valid(rescue.intro), "Growth card owns pause, Lv %d" % expected)
		(popup.get_node("%ParentCards").get_child(0) as Button).button_pressed = true
		if popup.get_node("%BabySection").visible:
			(popup.get_node("%BabyCards").get_child(0) as Button).button_pressed = true
		popup.get_node("%ConfirmButton").pressed.emit()
		await process_frame
		if expected < 6:
			_check(not is_instance_valid(rescue.intro), "No story before Lv 6")
	for retry in range(12):
		if is_instance_valid(rescue.intro):
			break
		await process_frame
	_check(is_instance_valid(rescue.intro) and paused and rescue.stage == rescue.Stage.WAITING, "Story opens after Lv 6 card confirmation")
	if not is_instance_valid(rescue.intro):
		quit(1)
		return
	await process_frame
	_check(rescue.intro._parent_picture.size.x > 200 and rescue.intro._baby_picture.size.x > 200
		and rescue.intro._caption.size.x > 400, "Story portraits and dialogue have visible layout")
	_check(not gm.parent.can_process() and not scene.get_node("EnemySpawner").can_process(),
		"Dialogue disables player and enemy simulation")
	paused = false
	await process_frame
	await process_frame
	_check(paused and not gm.parent.can_process(), "Dialogue retains pause if another callback clears it")
	for i in range(6):
		var key := InputEventKey.new()
		key.keycode = KEY_ENTER if i % 2 == 0 else KEY_SPACE
		key.pressed = true
		Input.parse_input_event(key)
		key = key.duplicate() as InputEventKey
		key.pressed = false
		Input.parse_input_event(key)
		await process_frame
		if i < 5:
			_check(paused and rescue.intro._index == i + 1, "One key press advances exactly one line")
	_check(not paused and gm.parent.can_process() and rescue.stage == rescue.Stage.TRAPPED and rescue.dog.texture != null, "Story resumes play and enables rescue beacon")
	gm.parent.global_position = rescue.rescue_point
	rescue._physics_process(0.0)
	_check(is_instance_valid(rescue.boss) and rescue.boss.data.max_hp >= 200.0, "Boss spawns at rescue site")
	_check(rescue.boss.data.display_name == "독감 바이러스"
		and ResourceLoader.exists("res://assets/art/first/influenza_boss.png"), "Rescue boss uses the influenza name and dedicated art")
	_check(paused and rescue.stage == rescue.Stage.FOUND, "Discovery stops play and turns the beacon off")
	var discovery = rescue.intro
	_check(ResourceLoader.exists("res://assets/art/first/boss_story_flu_warning.jpg")
		and ResourceLoader.exists(discovery._backdrop_path) and discovery._backdrop_path.ends_with("flu_encounter.jpg"),
		"Influenza warning and encounter artwork are both available")
	for i in range(4):
		discovery._advance()
	rescue._physics_process(0.0)
	_check(rescue._boss_panel.visible and rescue._warning.visible and absf(rescue._boss_bar.value - rescue.boss.hp) < 1.0,
		"Fight shows central warning and live boss health")
	await process_frame
	var hud := scene.get_node("Hud/Root")
	var boss_rect: Rect2 = rescue._boss_panel.get_global_rect()
	for name in ["HealthBackground", "RecordBackground", "TimeBackground", "XpBar"]:
		var widget := hud.get_node(name) as Control
		_check(not boss_rect.intersects(widget.get_global_rect()), "Boss HUD stays clear of " + name)
	var spawner = scene.get_node("EnemySpawner")
	_check(spawner.current_interval() >= 2.5 and spawner._boss_encounter,
		"Boss fight slows ordinary spawns")
	_check(rescue.boss.has_node("BossNameplate") and rescue.boss.data.radius == 42.0,
		"Boss is larger with a world nameplate")
	_check(gm.parent.find_nearest_enemy(300.0) == rescue.boss,
		"Within range, regular mobs do not steal boss targeting")
	rescue.boss.take_damage(10000.0)
	_check(not spawner._boss_encounter, "Boss defeat restores normal spawning")
	await process_frame
	rescue._physics_process(0.0)
	_check(paused and rescue.stage == rescue.Stage.REUNION, "Boss defeat opens paused reunion")
	var reunion = rescue.intro
	for i in range(reunion._beats.size()):
		reunion._advance()
	_check(paused and rescue.stage == rescue.Stage.SKILLS and rescue.intro._beats.size() == 1,
		"Skill introduction follows reunion without resuming the fight")
	var tutorial = rescue.intro
	tutorial._advance()
	rescue._physics_process(0.0)
	_check(not paused and rescue.stage == rescue.Stage.ALLY and rescue._buttons.all(func(button): return button.visible),
		"All three skills unlock on joining")
	await process_frame
	var timer_row: Control = scene.get_node("Hud/Root/TopCenter")
	_check(timer_row.get_global_rect().position.y > root.size.y * 0.75,
		"Timer row uses the bottom of the screen")
	var skill_button := rescue._buttons[0] as Button
	_check(skill_button.size.y >= 40.0
		and not timer_row.get_global_rect().intersects(skill_button.get_global_rect()),
		"Skill button is readable and separate from the bottom timer")
	rescue._toggle(0)
	_check(rescue.skill == rescue.Skill.BARK, "J enables bark")
	rescue._toggle(1)
	_check(rescue.skill == rescue.Skill.BITE, "K replaces bark")
	rescue._toggle(1)
	_check(rescue.skill == rescue.Skill.NONE, "K can be turned off")
	rescue._toggle(2)
	rescue._follow(gm.parent, 0.0)
	_check(rescue.away_remaining == 4.0 and rescue.fetch_remaining == 20.0, "L starts fetch and 20-second cooldown")
	rescue._follow(gm.parent, 4.0)
	_check(rescue.dog.visible and rescue._gifts.size() == 1 and rescue.fetch_remaining == 16.0, "Frodo returns with one gift")
	await process_frame
	rescue._physics_process(0.0)
	_check(paused and is_instance_valid(rescue.intro) and rescue.intro._chapter == "gift",
		"Delivered gift uses a paused modal")
	if is_instance_valid(rescue.intro):
		rescue.intro._advance()
	_check(not paused, "Confirming the gift resumes play")
	quit(1 if failed else 0)


func _check(condition: bool, message: String) -> void:
	print(("PASS " if condition else "FAIL ") + message)
	if not condition:
		failed += 1

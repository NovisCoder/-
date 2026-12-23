extends SceneTree

const SaveGuard = preload("res://tests/test_save_guard.gd")

var failures := 0


func _initialize() -> void:
	SaveGuard.isolate(self, "step19")
	_verify.call_deferred()


func _verify() -> void:
	var scene: Node = load("res://scenes/main/main.tscn").instantiate()
	scene.get_node("EnemySpawner").enabled = false
	scene.frodo_intro_enabled = false
	root.add_child(scene)
	current_scene = scene
	var g = root.get_node("GameManager")
	var parent = g.parent
	var baby = g.baby
	var xp = scene.get_node("ExperienceSystem")
	var popup = scene.get_node("LevelUpUI")
	var target := Node2D.new()
	scene.add_child(target)
	var projectiles := scene.get_node("World/Projectiles")
	var baseline: float = parent.stats.attack_damage
	var baby_hp: float = baby.stats.max_hp

	for expected in range(2, 7):
		xp.debug_level_up()
		await process_frame
		await process_frame
		_check(popup._parent_face.texture is AtlasTexture and popup._baby_face.texture is AtlasTexture
			and popup._parent_header.text.contains("아빠의 스킬")
			and popup._baby_header.text.contains("아기의 스킬"), "Skill headings identify both portraits")
		var baby_choices: bool = popup.get_node("%BabySection").visible
		_check(popup.is_open and popup.get_node("%ParentSection").visible
			and baby_choices == (expected in [2, 4, 6]), "Parent and baby choice cadence at Lv %d" % expected)
		_check(parent.stats.attack_damage == baseline and baby.stats.max_hp == baby_hp,
			"Unselected cards do not change stats at Lv %d" % expected)
		var parent_cards = popup.get_node("%ParentCards").get_children()
		_check(parent_cards[1].find_child("AttackBadge", true, false) != null,
			"Parent attack is marked at Lv %d" % expected)
		(parent_cards[0] as Button).button_pressed = true
		if baby_choices:
			var baby_cards = popup.get_node("%BabyCards").get_children()
			_check(baby_cards[0].find_child("AttackBadge", true, false) != null,
				"Baby attack is marked at Lv %d" % expected)
			(baby_cards[1 if expected == 2 else 2] as Button).button_pressed = true
		popup.get_node("%ConfirmButton").pressed.emit()
		if expected == 2:
			baby_hp += 14.0
			_check(baby.stats.max_hp == baby_hp, "Selected baby guard adds 14 maximum HP")
		_check(parent.stats.attack_damage == baseline, "Non-attack choice leaves attack unchanged")
		await process_frame

	parent._fire_at(target)
	var first = projectiles.get_child(projectiles.get_child_count() - 1)
	_check(first.fancy == 0 and first.damage == baseline, "Character Lv 6 does not strengthen or restyle the basic shot")
	parent.add_weapon(scene.get_node("UpgradeManager").weapons["p_shot"])
	parent._fire_at(target)
	var second = projectiles.get_child(projectiles.get_child_count() - 1)
	_check(second.fancy == 1 and second.damage > baseline, "A basic weapon upgrade changes the shot and effect")
	var upgrades = scene.get_node("UpgradeManager")
	var next: UpgradeData = upgrades.make_weapon_card(upgrades.weapons["p_shot"], parent)
	_check(next.description.contains("1발 → 2발"), "Card previews the actual extra projectile")
	var options: Array[UpgradeData] = [next]
	var no_baby: Array[UpgradeData] = []
	popup.open(7, options, no_baby)
	popup.parent_cards_box.get_child(0).button_pressed = true
	popup.confirm_button.pressed.emit()
	var previous := projectiles.get_child_count()
	parent._fire_at(target)
	_check(projectiles.get_child_count() == previous + 2, "Confirming the attack fires two shots")
	target.free()
	print("RESULT fails=", failures)
	quit(1 if failures else 0)


func _check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok:
		failures += 1

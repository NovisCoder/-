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
	rescue._on_level(5)
	_check(rescue.stage == rescue.Stage.WAITING, "No rescue before Lv 6")
	rescue._on_level(6)
	_check(rescue.stage == rescue.Stage.TRAPPED and rescue.dog.texture != null, "Rescue starts with Frodo art")
	gm.parent.global_position = rescue.rescue_point
	rescue._physics_process(0.0)
	_check(is_instance_valid(rescue.boss) and rescue.boss.data.max_hp >= 200.0, "Boss spawns at rescue site")
	rescue.boss.take_damage(10000.0)
	_check(rescue.stage == rescue.Stage.ALLY and not rescue.dog.is_in_group("enemies"), "Boss defeat recruits Frodo")
	rescue._toggle(0)
	_check(rescue.skill == rescue.Skill.NONE, "J locked before level 3")
	rescue._gain_xp(8.0)
	_check(rescue.level >= 3, "Frodo earns independent XP")
	rescue.level = 15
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
	quit(1 if failed else 0)


func _check(condition: bool, message: String) -> void:
	print(("PASS " if condition else "FAIL ") + message)
	if not condition:
		failed += 1

extends SceneTree

const SaveGuard = preload("res://tests/test_save_guard.gd")
const Art = preload("res://assets/art/game_art.gd")


func _initialize() -> void:
	SaveGuard.isolate(self, "step21")
	_verify.call_deferred()


func _verify() -> void:
	var ok := true
	var lobby: Control = load("res://scenes/ui/lobby.tscn").instantiate()
	root.add_child(lobby)
	current_scene = lobby
	await process_frame
	for is_parent in [true, false]:
		var cards: Dictionary = lobby.parent_cards if is_parent else lobby.baby_cards
		var portrait: Control = lobby.parent_portrait if is_parent else lobby.baby_portrait
		for role in cards:
			cards[role].button_pressed = true
			for variant in range(4):
				lobby._set_appearance(is_parent, variant)
				var art_key: String = portrait.key + ("0" if variant == 0 else "") + "_sprite"
				ok = _check(portrait.has_art() and Art.art_texture(art_key) != null, art_key) and ok
	lobby.queue_free()

	var arena: Node2D = load("res://scenes/main/main.tscn").instantiate()
	var spawner = arena.get_node("EnemySpawner")
	spawner.enabled = false
	root.add_child(arena)
	current_scene = arena
	await process_frame
	for name in ["Parent", "Baby"]:
		var actor = arena.get_node("World/" + name)
		var visual = actor.get_node("Visual").find_child("*Art*", false, false)
		if visual:
			actor.velocity = Vector2(140, 0)
			visual._process(1.0 / 60.0)
			ok = _check(visual._facing == -1.0, name + " art faces right when moving right") and ok
			actor.velocity = Vector2(-140, 0)
			visual._process(1.0 / 60.0)
			ok = _check(visual._facing == 1.0, name + " art faces left when moving left") and ok
		else:
			ok = _check(false, name + " has an in-game art node") and ok
	ok = _check(spawner.spawn_table.entries.size() == 13, "13 enemy entries") and ok
	for entry in spawner.spawn_table.entries:
		var key: String = entry.enemy.resource_path.get_file().get_basename()
		ok = _check(Art.art_texture(key) != null, key) and ok
	for index in range(5):
		var ground = arena.get_node("Ground")
		var location := ground.ZONE_CENTERS[index] as Vector2
		var texture: Texture2D = ground._zones[index]
		ok = _check(ground.zone_at(location) == index and texture != null
			and texture.get_size() == Vector2(3840, 2160), "Arena zone %d uses 4K art" % index) and ok
	for category in ["ui", "effects", "props"]:
		for index in range(4):
			ok = _check(Art.art_texture("%s_%d" % [category, index]) != null,
				"%s art cell %d" % [category, index]) and ok
	quit(0 if ok else 1)


func _check(passed: bool, message: String) -> bool:
	print(("PASS " if passed else "FAIL ") + message)
	return passed

extends SceneTree
## Run outside the pack: godot --headless --main-pack <exe> -s <absolute path to this script>
## Only reads the exported resources. No run is started or saved.


func _initialize() -> void:
	var failed := false
	for id in ["p_shot", "p_fan", "p_beam", "p_orbit", "b_shot", "b_bounce", "b_bubble", "b_cry"]:
		var weapon = load("res://data/weapons/%s.tres" % id)
		if weapon == null or weapon.id != id or weapon.max_level() != 5:
			print("FAIL ", id, " missing weapon or level descriptions")
			failed = true
			continue
		for key in ["count", "damage_factor", "cooldown", "power"]:
			if weapon.get(key).size() != weapon.max_level():
				print("FAIL ", id, " missing ", key)
				failed = true
	if not failed:
		print("PASS export contains all eight weapons and their five levels")
	quit(1 if failed else 0)

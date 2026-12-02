extends SceneTree

const TEXTURE_PATH := "res://assets/lobby/automation_fixture_moon.png"
const EXPECTED_SIZE := Vector2i(1024, 1024)

func _initialize() -> void:
	preload("res://tests/test_save_guard.gd").isolate(self, "step21")
	call_deferred("_check_fixture_texture")

func _check_fixture_texture() -> void:
	var resource: Resource = load(TEXTURE_PATH)
	if not (resource is Texture2D):
		print("FAIL step21: %s did not load as Texture2D" % TEXTURE_PATH)
		quit(1)
		return
	var tex := resource as Texture2D
	var size := tex.get_size()
	var actual := Vector2i(roundi(size.x), roundi(size.y))
	if actual == EXPECTED_SIZE:
		print("PASS step21: automation_fixture_moon.png is Texture2D %dx%d" % [actual.x, actual.y])
		quit(0)
	else:
		print("FAIL step21: expected %dx%d, got %dx%d" % [EXPECTED_SIZE.x, EXPECTED_SIZE.y, actual.x, actual.y])
		quit(1)

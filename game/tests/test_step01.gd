extends SceneTree
# 실제 저장 파일 보호: _initialize 첫 줄에서 테스트 전용 저장 경로로 바꿈 (test_save_guard.gd)
const SaveGuard = preload("res://tests/test_save_guard.gd")
# 1단계 회귀: 대각선 속도, 아기 추적, 카메라

var main: Node
var frame := 0

func _initialize() -> void:
	SaveGuard.isolate(self, "step01")
	main = (load("res://scenes/main/main.tscn") as PackedScene).instantiate()
	root.add_child(main)

func _physics_process(_delta: float) -> bool:
	frame += 1
	var parent = main.get_node("World/Parent")
	var baby = main.get_node("World/Baby")
	var cam = main.get_node("CameraController")
	if frame == 2:
		Input.action_press("move_right")
		Input.action_press("move_down")
	if frame == 122:
		var speed: float = parent.global_position.length() / 2.0
		# 11단계부터 게임 속도 배율이 생겨 시작 속도는 200×0.6 ≈ 120 (2초 동안 아주 조금 오름)
		print(("PASS" if absf(speed - parent.get_move_speed()) < 1.5 else "FAIL"), " 대각선 속도 = 실제 이동 속도 ", speed)
		Input.action_release("move_right")
		Input.action_release("move_down")
	if frame == 360:
		var d: float = baby.global_position.distance_to(parent.global_position)
		print(("PASS" if d <= 61.0 else "FAIL"), " 아기 추적 거리 ", d)
		print(("PASS" if cam.global_position.distance_to(parent.global_position) < 1.0 else "FAIL"), " 카메라가 부모 위치")
		print(("PASS" if baby.hp == 40.0 else "FAIL"), " 따라다니는 동안 아기 HP 40")
		return true
	return false

extends Camera2D
## 카메라는 캐릭터의 자식이 아니라 따로 존재합니다.
## GameManager.current_target 을 따라가기만 하므로,
## 나중에 부모 → 아기로 타겟이 바뀌면 자동으로 아기를 따라갑니다.


func _ready() -> void:
	# 물리 프레임에 맞춰 움직여서 화면이 덜덜 떨리지 않게 합니다.
	process_callback = Camera2D.CAMERA2D_PROCESS_PHYSICS
	position_smoothing_enabled = true
	position_smoothing_speed = 6.0
	make_current()


func _physics_process(_delta: float) -> void:
	var target := GameManager.current_target
	if is_instance_valid(target):
		global_position = target.global_position

extends Node2D
## 임시 바닥입니다. 격자무늬를 그려서 캐릭터가 움직이는 것이 잘 보이게 합니다.
## 나중에 실제 배경 그림이나 타일맵으로 바꾸면 이 노드는 지우면 됩니다.

@export var half_size: int = 2000        ## 바닥의 절반 크기 (픽셀)
@export var cell_size: int = 64          ## 격자 한 칸 크기 (픽셀)
@export var background_color := Color(0.16, 0.2, 0.18)
@export var line_color := Color(0.22, 0.27, 0.24)


func _draw() -> void:
	var area := Rect2(-half_size, -half_size, half_size * 2, half_size * 2)
	draw_rect(area, background_color)
	for i in range(-half_size, half_size + 1, cell_size):
		draw_line(Vector2(i, -half_size), Vector2(i, half_size), line_color)
		draw_line(Vector2(-half_size, i), Vector2(half_size, i), line_color)
	# 가운데 표시 (시작 위치)
	draw_circle(Vector2.ZERO, 6, Color(0.4, 0.45, 0.42))

extends Node2D
## 이동이 읽히도록 반복되는 잔디 표식을 그립니다.

@export var half_size: int = 2000        ## 바닥의 절반 크기 (픽셀)
@export var cell_size: int = 64          ## 격자 한 칸 크기 (픽셀)
@export var background_color := Color(0.16, 0.2, 0.18)
@export var line_color := Color(0.22, 0.27, 0.24)
@export var use_draft_art := true


func _draw() -> void:
	var area := Rect2(-half_size, -half_size, half_size * 2, half_size * 2)
	if use_draft_art:
		_draw_garden(area)
		return
	draw_rect(area, background_color)
	for i in range(-half_size, half_size + 1, cell_size):
		draw_line(Vector2(i, -half_size), Vector2(i, half_size), line_color)
		draw_line(Vector2(-half_size, i), Vector2(half_size, i), line_color)
	# 가운데 표시 (시작 위치)
	draw_circle(Vector2.ZERO, 6, Color(0.4, 0.45, 0.42))


func _draw_garden(area: Rect2) -> void:
	draw_rect(area, Color("#263d35"))
	var tones := [Color("#2c4639"), Color("#2b4338"), Color("#31473b")]
	# A coordinate pattern avoids drawing from the game's random stream.
	for row in range(-12, 13):
		for column in range(-12, 13):
			var pattern := posmod(column * 47 + row * 23 + column * row * 3, 31)
			var center := Vector2(column * 156 + pattern * 3, row * 156 + (pattern * 13) % 68)
			draw_circle(center, 18.0 + pattern, tones[pattern % tones.size()], true, -1.0, true)
			var grass := center + Vector2(-13, 6)
			draw_line(grass, grass + Vector2(-4, -8), Color("#50604a"), 1.4, true)
			draw_line(grass, grass + Vector2(3, -10), Color("#50604a"), 1.4, true)
			draw_circle(center + Vector2(14, -9), 1.7, Color("#65724f"), true, -1.0, true)
	draw_arc(Vector2.ZERO, 54.0, 0.0, TAU, 48, Color("#5d6e52"), 1.4, true)

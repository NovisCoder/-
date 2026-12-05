extends Node2D
## 이동이 읽히도록 반복되는 잔디 표식을 그립니다.

@export var half_size: int = 2000        ## 바닥의 절반 크기 (픽셀)
@export var cell_size: int = 64          ## 격자 한 칸 크기 (픽셀)
@export var background_color := Color(0.16, 0.2, 0.18)
@export var line_color := Color(0.22, 0.27, 0.24)
@export var use_draft_art := true


const Assets = preload("res://assets/art/game_art.gd")
const LABEL_FONT := preload("res://assets/fonts/NanumGothic-Bold.ttf")
const ZONE_KEYS := ["playground", "mall", "amusement", "theme", "cafe"]
const ZONE_NAMES := ["놀이터", "백화점", "놀이공원", "테마파크", "카페"]
const ZONE_CENTERS := [Vector2.ZERO, Vector2(1350, 0), Vector2(0, -1350), Vector2(-1350, 0), Vector2(0, 1350)]
const ZONE_SIZE := Vector2(1152, 720)

var _zones: Array[Texture2D] = []
const ZONE_ACCENTS := [Color("#ba805f"), Color("#ad776d"), Color("#bb704e"), Color("#8c7660"), Color("#9b755d")]
var _props: Array[Texture2D] = []


func _ready() -> void:
	if not use_draft_art:
		return
	for key in ZONE_KEYS:
		_zones.append(Assets.art_texture(key, ".jpg"))
	for i in range(4):
		var detail := Assets.art_texture("field_details_%d" % i)
		_props.append(detail if detail else Assets.art_texture("props_%d" % i))


func zone_at(world_position: Vector2) -> int:
	var nearest := 0
	for i in range(1, ZONE_CENTERS.size()):
		if world_position.distance_squared_to(ZONE_CENTERS[i]) < world_position.distance_squared_to(ZONE_CENTERS[nearest]):
			nearest = i
	return nearest

func _draw() -> void:
	var area := Rect2(-half_size, -half_size, half_size * 2, half_size * 2)
	if use_draft_art:
		if _zones.has(null) or _zones.size() != ZONE_KEYS.size():
			_draw_garden(area)
		else:
			_draw_zones(area)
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

func _draw_zones(area: Rect2) -> void:
	draw_rect(area, Color("#ad9077"))
	for column in range(-half_size, half_size, 112):
		for row in range(-half_size, half_size, 112):
			if posmod(column + row, 224) == 0:
				draw_rect(Rect2(Vector2(column, row), Vector2(112, 112)), Color("#b79b80"))
	for i in range(1, ZONE_CENTERS.size()):
		var destination: Vector2 = ZONE_CENTERS[i]
		draw_line(Vector2.ZERO, destination, Color("#91775e"), 216.0)
		draw_line(Vector2.ZERO, destination, Color("#dfc6a1"), 196.0)
		for step in range(4, 11):
			var point := destination.normalized() * (step * 104.0)
			var cross := destination.normalized().orthogonal()
			for side in [-1.0, 1.0]:
				draw_circle(point + cross * side * 75.0, 5.0, Color("#faf0d5"), true, -1.0, true)
	for index in ZONE_KEYS.size():
		var center: Vector2 = ZONE_CENTERS[index]
		var rect := Rect2(center - ZONE_SIZE * 0.5, ZONE_SIZE)
		draw_rect(rect.grow(23.0), Color("#e8cba5"))
		draw_rect(rect.grow(13.0), ZONE_ACCENTS[index])
		draw_texture_rect(_zones[index], rect, false)
		draw_rect(rect, Color("#fff4de"), false, 3.0)
		if not _props.is_empty() and _props[index % _props.size()] != null:
			var prop := _props[index % _props.size()]
			draw_texture_rect(prop, Rect2(rect.position + Vector2(26, 25), Vector2(99, 99)), false)
			draw_texture_rect(prop, Rect2(rect.end - Vector2(117, 112), Vector2(92, 92)), false)
		var label := Vector2(center.x - 100.0, rect.position.y + 53.0)
		draw_rect(Rect2(label + Vector2(1, -32), Vector2(198, 43)), Color("#503631"))
		draw_rect(Rect2(label + Vector2(1, -32), Vector2(198, 43)), Color("#f1c99f"), false, 2.0)
		draw_string(LABEL_FONT, label, ZONE_NAMES[index], HORIZONTAL_ALIGNMENT_CENTER, 200, 25, Color("#fff2d5"))

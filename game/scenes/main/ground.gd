extends Node2D
## 이동이 읽히도록 반복되는 잔디 표식을 그립니다.

@export var half_size: int = 2000        ## 바닥의 절반 크기 (픽셀)
@export var cell_size: int = 64          ## 격자 한 칸 크기 (픽셀)
@export var background_color := Color(0.16, 0.2, 0.18)
@export var line_color := Color(0.22, 0.27, 0.24)
@export var use_draft_art := true


const ART_DIR := "res://assets/art/first/"
const LABEL_FONT := preload("res://assets/fonts/NanumGothic-Bold.ttf")
const ZONE_KEYS := ["playground", "mall", "amusement", "theme", "cafe"]
const ZONE_NAMES := ["놀이터", "백화점", "놀이공원", "테마파크", "카페"]
const SECTOR_ANGLE := TAU / 5.0

var _zones: Array[Texture2D] = []
var _props: Array[Texture2D] = []


func _ready() -> void:
	for key in ZONE_KEYS:
		_zones.append(_texture(ART_DIR + key + ".jpg"))
	for i in range(4):
		_props.append(_texture(ART_DIR + "props_%d.png" % i))


func _texture(path: String) -> Texture2D:
	return load(path) as Texture2D if ResourceLoader.exists(path) else null


func zone_at(world_position: Vector2) -> int:
	if world_position.length_squared() <= 420.0 * 420.0:
		return 0
	return floori(fposmod(world_position.angle() + SECTOR_ANGLE * 0.5, TAU) / SECTOR_ANGLE)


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
	draw_rect(area, Color("#273833"))
	var radius := area.size.length()
	for index in ZONE_KEYS.size():
		var middle := index * SECTOR_ANGLE
		var points := PackedVector2Array([Vector2.ZERO])
		for step in range(19):
			var angle := middle + (float(step) / 18.0 - 0.5) * SECTOR_ANGLE
			points.append(Vector2.from_angle(angle) * radius)
		var center := Vector2.from_angle(middle) * 1250.0
		var uvs := PackedVector2Array()
		for point in points:
			uvs.append((point - center) / 8200.0 + Vector2(0.5, 0.5))
		draw_polygon(points, PackedColorArray([Color(0.72, 0.75, 0.71)]), uvs, _zones[index])
		var boundary := Vector2.from_angle(middle + SECTOR_ANGLE * 0.5)
		draw_line(boundary * 320.0, boundary * radius, Color(0.98, 0.85, 0.65, 0.22), 12.0, true)
		if not _props.is_empty() and _props[index % _props.size()] != null:
			var prop := _props[index % _props.size()]
			draw_texture_rect(prop, Rect2(center + Vector2(-56, 112), Vector2(112, 112)), false)
		draw_string(LABEL_FONT, center + Vector2(-98, 0), ZONE_NAMES[index],
			HORIZONTAL_ALIGNMENT_CENTER, 196, 34, Color("#fff2cf"))
	var hub := PackedVector2Array()
	var hub_uvs := PackedVector2Array()
	for i in range(96):
		var unit := Vector2.from_angle(TAU * i / 96.0)
		hub.append(unit * 420.0)
		hub_uvs.append(unit * 0.47 + Vector2(0.5, 0.5))
	draw_polygon(hub, PackedColorArray([Color(0.72, 0.75, 0.71)]), hub_uvs, _zones[0])
	draw_arc(Vector2.ZERO, 420.0, 0, TAU, 96, Color("#e3cf9c"), 6.0, true)

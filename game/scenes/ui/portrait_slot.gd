extends Control
## 초상화 자리. key("dad"/"mom"/"son"/"daughter")에 맞는 그림이 assets/lobby/ 에 있으면 그 그림을,
## 없으면 이름과 파일 이름이 적힌 빈 판(자리 표시)을 보여 줍니다. key 를 바꾸면 즉시 갱신합니다.

const Assets = preload("res://scenes/ui/lobby_assets.gd")

@export var key := "dad":
	set(value):
		key = value
		_refresh()
@export var display_name := "":
	set(value):
		display_name = value
		_refresh()
## 큰 초상화는 파일 이름까지, 카드 속 작은 자리는 이름만 적음
@export var show_file_hint := true

var _texture: Texture2D


func _ready() -> void:
	resized.connect(queue_redraw)
	_refresh()


func has_art() -> bool:
	return _texture != null


func _refresh() -> void:
	_texture = Assets.texture(Assets.PORTRAITS.get(key, ""))
	tooltip_text = "" if _texture else "초상화 자리: " + Assets.file_name(Assets.PORTRAITS.get(key, ""))
	queue_redraw()


func _draw() -> void:
	var side := minf(size.x, size.y)
	if side <= 0.0:
		return
	var rect := Rect2((size - Vector2(side, side)) * 0.5, Vector2(side, side))
	if _texture != null:
		draw_texture_rect(_texture, rect, false)
		return
	# 자리 표시: 회색 빈 판 + 이름 + (큰 자리만) 넣을 파일 이름
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.22, 0.25, 0.24, 0.85)
	box.border_color = Color(0.55, 0.6, 0.57, 1)
	box.set_border_width_all(2)
	box.set_corner_radius_all(int(side * 0.08))
	draw_style_box(box, rect)
	var font := get_theme_default_font()
	var big := int(maxf(12.0, side * 0.13))
	draw_string(font, rect.position + Vector2(0, side * 0.48), display_name, HORIZONTAL_ALIGNMENT_CENTER, side, big,
		Color(0.9, 0.92, 0.9))
	if show_file_hint:
		var small := int(maxf(10.0, side * 0.055))
		draw_string(font, rect.position + Vector2(0, side * 0.62), "초상화 자리", HORIZONTAL_ALIGNMENT_CENTER, side, small,
			Color(0.7, 0.75, 0.72))
		draw_string(font, rect.position + Vector2(0, side * 0.71), Assets.file_name(Assets.PORTRAITS.get(key, "")),
			HORIZONTAL_ALIGNMENT_CENTER, side, small, Color(0.7, 0.75, 0.72))

extends ColorRect

const SKY := Color("#142a29")
const FIREFLY := Color("#ffd88e")

@export var illustration: Texture2D


func _ready() -> void:
	resized.connect(queue_redraw)


func _draw() -> void:
	var frame := size
	if frame.x <= 0.0 or frame.y <= 0.0:
		return
	draw_rect(Rect2(Vector2.ZERO, frame), SKY)
	if illustration != null:
		var raster_size := illustration.get_size()
		var cover := maxf(frame.x / raster_size.x, frame.y / raster_size.y)
		var output_size := raster_size * cover
		draw_texture_rect(illustration, Rect2((frame - output_size) * 0.5, output_size), false)
		draw_rect(Rect2(Vector2.ZERO, frame), Color(0.035, 0.09, 0.08, 0.30))
		return
	var moon := frame * Vector2(0.81, 0.24)
	var moon_size := frame.y * 0.071
	draw_circle(moon, moon_size * 1.5, Color("#203c34"), true, -1.0, true)
	draw_circle(moon, moon_size, Color("#ecd69e"), true, -1.0, true)
	draw_circle(moon + Vector2(moon_size * 0.38, -moon_size * 0.26), moon_size * 0.86,
		Color("#203c34"), true, -1.0, true)
	_draw_hedge(frame, 0.84, Color("#203d36"), 0)
	_draw_hedge(frame, 0.96, Color("#112820"), 5)
	for i in range(26):
		var x := float(posmod(i * 71 + 21, 113)) / 112.0
		if x > 0.29 and x < 0.71:
			continue
		var y := 0.14 + float(posmod(i * 47 + 13, 97)) / 127.0
		var point := frame * Vector2(x, y)
		var radius := frame.y * (0.0021 + (i % 3) * 0.0006)
		draw_circle(point, radius * 2.8, Color(FIREFLY, 0.12), true, -1.0, true)
		draw_circle(point, radius, Color(FIREFLY, 0.82), true, -1.0, true)


func _draw_hedge(frame: Vector2, height: float, leaf: Color, phase: int) -> void:
	var baseline := frame.y * height
	draw_rect(Rect2(0, baseline, frame.x, frame.y - baseline), leaf)
	for i in range(21):
		var x := frame.x * i / 20.0
		var radius := frame.y * (0.075 + posmod(i * 5 + phase, 11) * 0.006)
		draw_circle(Vector2(x, baseline + radius * 0.22), radius, leaf, true, -1.0, true)

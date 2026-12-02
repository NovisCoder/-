extends Node2D
## Sprite rendering with the original draft shapes as fallback.

enum Kind { PARENT, BABY, ENEMY, GEM, ENEMY_SHOT }

const Assets = preload("res://assets/art/game_art.gd")

const INK := Color("#192f30")
const CREAM := Color("#fff0cb")
const SHADOW := Color(0.03, 0.09, 0.09, 0.48)

@export var kind: Kind
@export var use_draft_art := true

@onready var silhouette: Polygon2D = get_parent()
@onready var actor: Node2D = silhouette.get_parent()

var last_color := Color.TRANSPARENT
var last_active := false


func _ready() -> void:
	visible = use_draft_art
	if use_draft_art:
		silhouette.self_modulate.a = 0.0
	set_process(use_draft_art and (kind == Kind.PARENT or kind == Kind.BABY))


func _process(_delta: float) -> void:
	var active := GameManager.current_target == actor
	if active != last_active or silhouette.color != last_color:
		last_active = active
		last_color = silhouette.color
		queue_redraw()


func _draw_sprite(key: String, size: float) -> bool:
	var texture := Assets.art_texture(key)
	if texture == null:
		return false
	var source := texture.get_size()
	var drawn := source * (size / maxf(source.x, source.y))
	draw_texture_rect(texture, Rect2(drawn * -0.5, drawn), false)
	return true


func _draw() -> void:
	match kind:
		Kind.PARENT:
			var role := "dad" if GameManager.parent_type == GameManager.ParentType.DAD else "mom"
			_draw_shadow(18)
			_draw_active_ring(22)
			if not _draw_sprite("%s%d_sprite" % [role, GameManager.parent_variant], 52.0):
				_draw_parent()
		Kind.BABY:
			var role := "son" if GameManager.baby_gender == GameManager.BabyGender.SON else "daughter"
			_draw_shadow(12)
			_draw_active_ring(16)
			if not _draw_sprite("%s%d_sprite" % [role, GameManager.baby_variant], 39.0):
				_draw_baby()
		Kind.ENEMY:
			if not _draw_sprite(actor.data.resource_path.get_file().get_basename(), actor.data.radius * 2.6):
				_draw_enemy(actor.data.shape, actor.data.radius, silhouette.color)
		Kind.GEM:
			if not _draw_sprite("effects_2", 17.0):
				_draw_gem()
		Kind.ENEMY_SHOT:
			if _draw_sprite("effects_3", 17.0):
				return
			draw_circle(Vector2.ZERO, 9.0, INK, true, -1.0, true)
			draw_circle(Vector2.ZERO, 7.0, Color("#f58a69"), true, -1.0, true)
			draw_circle(Vector2(-2, -2), 3.1, CREAM, true, -1.0, true)


func _draw_parent() -> void:
	var coat := silhouette.color
	draw_circle(Vector2(0, 5), 15.0, INK, true, -1.0, true)
	draw_circle(Vector2(0, 5), 13.0, coat, true, -1.0, true)
	draw_arc(Vector2(0, 7), 9, 0.30, PI - 0.30, 16, coat.lightened(0.48), 2.0, true)
	draw_circle(Vector2(0, -8), 11.7, INK, true, -1.0, true)
	draw_circle(Vector2(0, -7), 9.0, CREAM, true, -1.0, true)
	draw_arc(Vector2(0, -8), 8.3, PI, TAU, 16, coat.darkened(0.26), 4.0, true)
	_draw_eyes(-5, 3.2)


func _draw_baby() -> void:
	draw_circle(Vector2(0, 2), 13.0, INK, true, -1.0, true)
	draw_circle(Vector2(0, 2), 11.2, silhouette.color, true, -1.0, true)
	draw_circle(Vector2(0, -2), 7.6, CREAM, true, -1.0, true)
	_draw_eyes(-1, 2.8)
	draw_line(Vector2(-4, 7), Vector2(3, 10), silhouette.color.darkened(0.25), 1.6, true)


func _draw_shadow(radius: float) -> void:
	draw_set_transform(Vector2(0, radius * 0.65), 0.0, Vector2(1, 0.40))
	draw_circle(Vector2.ZERO, radius, SHADOW, true, -1.0, true)
	draw_set_transform(Vector2.ZERO)


func _draw_active_ring(radius: float) -> void:
	if GameManager.current_target == actor:
		draw_arc(Vector2.ZERO, radius, 0.0, TAU, 40, INK, 4.0, true)
		draw_arc(Vector2.ZERO, radius, 0.0, TAU, 40, Color("#e7f7bf"), 1.9, true)


func _draw_eyes(y: float, separation: float) -> void:
	draw_circle(Vector2(-separation, y), 1.3, INK, true, -1.0, true)
	draw_circle(Vector2(separation, y), 1.3, INK, true, -1.0, true)


func _draw_enemy(shape: int, radius: float, color: Color) -> void:
	_draw_shadow(radius)
	match shape:
		EnemyData.Shape.SPIKY:
			# Keep the recognizable corona and add a readable face in the center.
			draw_colored_polygon(silhouette.polygon, INK)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * 0.9)
			draw_colored_polygon(silhouette.polygon, color)
			draw_set_transform(Vector2.ZERO)
			draw_circle(Vector2(-2, -2), radius * 0.50, color.lightened(0.32), true, -1.0, true)
			_draw_eyes(-1, radius * 0.18)
		EnemyData.Shape.BLOB:
			for offset in [Vector2(-0.48, 0.04), Vector2(0.48, 0.04), Vector2(0, -0.31)]:
				draw_circle(offset * radius, radius * 0.63, INK, true, -1.0, true)
			for offset in [Vector2(-0.48, 0.04), Vector2(0.48, 0.04), Vector2(0, -0.31)]:
				draw_circle(offset * radius, radius * 0.52, color, true, -1.0, true)
			_draw_eyes(1, radius * 0.20)
		_:
			draw_colored_polygon(silhouette.polygon, INK)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * 0.85)
			draw_colored_polygon(silhouette.polygon, color)
			draw_set_transform(Vector2.ZERO)
			draw_arc(Vector2(0, -2), radius * 0.44, PI * 0.13, PI * 1.12, 16, CREAM, 2.0, true)
			_draw_eyes(-4, radius * 0.18)


func _draw_gem() -> void:
	var points := PackedVector2Array([Vector2(0, -8), Vector2(6, 0), Vector2(0, 8), Vector2(-6, 0)])
	draw_colored_polygon(points, Color("#5aefd2"))
	draw_colored_polygon(PackedVector2Array([points[0], Vector2.ZERO, points[2], points[3]]), Color("#baffee"))
	draw_polyline(PackedVector2Array([points[0], points[1], points[2], points[3], points[0]]), INK, 1.4, true)

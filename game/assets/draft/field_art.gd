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
var _stride := 0.0
var _movement := 0.0
var _facing := 1.0
var _direction := Vector2.DOWN
var _hurt := 0.0
var _attack := 0.0


func _ready() -> void:
	visible = use_draft_art
	if use_draft_art:
		silhouette.self_modulate.a = 0.0
	set_process(use_draft_art and kind in [Kind.PARENT, Kind.BABY, Kind.ENEMY])
	if kind in [Kind.PARENT, Kind.BABY]:
		actor.attacked.connect(_on_attack)
	if kind in [Kind.PARENT, Kind.BABY, Kind.ENEMY]:
		actor.damaged.connect(_on_hit)


func _on_attack(direction: Vector2) -> void:
	_direction = direction
	_attack = 0.18
	queue_redraw()


func _on_hit(amount: float) -> void:
	if amount > 0.0:
		_hurt = 0.19
		queue_redraw()


func _process(delta: float) -> void:
	if kind == Kind.ENEMY and _hurt <= 0.0:
		return
	var reacting := _hurt > 0.0 or _attack > 0.0
	_hurt = maxf(0.0, _hurt - delta)
	_attack = maxf(0.0, _attack - delta)
	if kind in [Kind.PARENT, Kind.BABY]:
		var velocity: Vector2 = actor.velocity
		var was_moving := _movement > 0.0
		_movement = move_toward(_movement, clampf(velocity.length() / 130.0, 0.0, 1.0), delta * 10.0)
		if velocity.length_squared() > 20.0:
			_direction = velocity.normalized()
			if absf(velocity.x) > 10.0:
				_facing = signf(velocity.x)
		if _hurt < 0.12:
			_stride += delta * lerpf(10.0, 25.0, _movement)
		if was_moving or _movement > 0.0:
			queue_redraw()
	if reacting:
		queue_redraw()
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
	var tint := Color.WHITE
	var shudder := Vector2.ZERO
	if _hurt > 0.0:
		var impact := _hurt / 0.19
		shudder.x = sin(impact * 43.0) * impact * 4.0
		tint = Color(1.0 + impact * 0.65, 1.0 - impact * 0.32, 1.0 - impact * 0.32)
		draw_arc(Vector2.ZERO, size * (0.37 + (1.0 - impact) * 0.21), 0, TAU, 20,
			Color(1.0, 0.84, 0.56, impact * 0.9), 2.4, true)
	if kind in [Kind.PARENT, Kind.BABY]:
		var bob := absf(sin(_stride)) * _movement * 3.4
		var recoil := -_direction * (_attack * 26.0)
		draw_set_transform(shudder + recoil + Vector2(0.0, -bob),
			_direction.x * (_movement * 0.09 + _attack * 0.55), Vector2(_facing, 1.0))
		var base := drawn * -0.5
		var torso := 0.68
		draw_texture_rect_region(texture, Rect2(base, Vector2(drawn.x, drawn.y * torso)),
			Rect2(Vector2.ZERO, Vector2(source.x, source.y * torso)), tint)
		for leg in range(2):
			var side := float(leg) * 0.5
			var step := sin(_stride + PI * leg) * _movement
			var foot := base + Vector2(drawn.x * side, drawn.y * torso)
			draw_texture_rect_region(texture, Rect2(foot + Vector2(step * 1.4, step * 3.0),
				Vector2(drawn.x * 0.5, drawn.y * (1.0 - torso))),
				Rect2(Vector2(source.x * side, source.y * torso),
				Vector2(source.x * 0.5, source.y * (1.0 - torso))), tint)
		if _hurt > 0.0 or _attack > 0.0:
			var face := Vector2(0.0, -drawn.y * 0.31)
			var eye := drawn.x * 0.07
			var mood := -2.5 if _hurt > 0.0 else 2.5
			draw_line(face + Vector2(-eye - 3, -1), face + Vector2(-eye + 2, mood), Color("#513139"), 1.5, true)
			draw_line(face + Vector2(eye + 3, -1), face + Vector2(eye - 2, mood), Color("#513139"), 1.5, true)
	else:
		draw_set_transform(shudder)
		draw_texture_rect(texture, Rect2(drawn * -0.5, drawn), false, tint)
	draw_set_transform(Vector2.ZERO)
	return true


func _draw() -> void:
	match kind:
		Kind.PARENT:
			var role := "dad" if GameManager.parent_type == GameManager.ParentType.DAD else "mom"
			_draw_shadow(18)
			_draw_active_ring(22)
			if not _draw_sprite("%s%d_sprite" % [role, GameManager.parent_variant], 68.0):
				_draw_parent()
		Kind.BABY:
			var role := "son" if GameManager.baby_gender == GameManager.BabyGender.SON else "daughter"
			_draw_shadow(12)
			_draw_active_ring(16)
			if not _draw_sprite("%s%d_sprite" % [role, GameManager.baby_variant], 51.0):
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

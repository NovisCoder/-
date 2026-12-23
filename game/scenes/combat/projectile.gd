class_name Projectile
extends Area2D
## 부모와 아기가 쏘는 투사체입니다. 정해진 방향으로 날아가다가 적의 Hurtbox(피격 영역)에 닿으면 피해를 줍니다.
## 충돌 레이어 설정 덕분에 부모·아기에게는 절대 맞지 않습니다.
##
## 쏘는 쪽이 아래 값을 정해 주면 여러 가지 공격이 됩니다.
##  pierce : 적을 몇 마리 더 뚫고 지나가는지 (빛줄기)
##  bounce : 맞힌 뒤 가까운 다른 적에게 몇 번 튕기는지 (통통 공)
##  look   : 모양 (화살, 공, 창, 별)
##  fancy  : 화려함 단계 0~3 (1: 빛남, 2: 꼬리, 3: 크고 반짝이는 별 심)

enum Look { ARROW, ORB, LANCE, STAR }

## 날아가는 속도 (픽셀/초)
@export var speed: float = 520.0

## 쏜 쪽이 정해 주는 값들
var direction: Vector2 = Vector2.RIGHT
var damage: float = 10.0
var lifetime: float = 1.0  ## 이 시간이 지나면 저절로 사라짐 (초)
var shooter_name: String = ""
var pierce: int = 0
var bounce: int = 0
var look: Look = Look.ARROW
var size: float = 1.0
var fancy: int = 0
var color: Color = Color.WHITE

## 이미 맞힌 적 (같은 적을 두 번 맞히지 않도록)
var _hit: Dictionary = {}
## 더 이상 맞히지 않음 (사라지는 중)
var _spent: bool = false
var _trail: Line2D
var _spark: Polygon2D
var _start_lifetime: float = 1.0


func _ready() -> void:
	area_entered.connect(_on_area_entered)
	rotation = direction.angle()
	_start_lifetime = lifetime
	_build_look()


func _physics_process(delta: float) -> void:
	position += direction * speed * delta
	lifetime -= delta
	if _trail:
		_trail.add_point(global_position)
		while _trail.get_point_count() > (15 if fancy >= 3 else 10):
			_trail.remove_point(0)
	if _spark:
		_spark.rotation += 12.0 * delta
	if lifetime <= 0.0:
		queue_free()


func _on_area_entered(area: Area2D) -> void:
	if _spent:
		return
	var enemy := area.get_parent()
	if not enemy.has_method("take_damage") or _hit.has(enemy.get_instance_id()):
		return
	_hit[enemy.get_instance_id()] = true
	enemy.take_damage(damage)

	if bounce > 0:
		bounce -= 1
		var next := _nearest_unhit_enemy(320.0)
		if next:
			direction = global_position.direction_to(next.global_position)
			rotation = direction.angle()
			lifetime = _start_lifetime  # 새로 날아갈 시간
			return
	if pierce > 0:
		pierce -= 1
		return
	_spent = true
	queue_free()


func _nearest_unhit_enemy(max_distance: float) -> Node2D:
	var best: Node2D = null
	var best_d := max_distance
	for e in get_tree().get_nodes_in_group("enemies"):
		if _hit.has(e.get_instance_id()) or e.is_dying():
			continue
		var d := global_position.distance_to(e.global_position)
		if d < best_d:
			best_d = d
			best = e
	return best


# ------------------------------------------------------------------
# 모양과 화려함 (임시 그림. 나중에 이미지로 바꿀 자리)
# ------------------------------------------------------------------

func _build_look() -> void:
	var visual := $Visual as Polygon2D
	visual.polygon = _shape_points(look)
	visual.color = color
	scale = Vector2.ONE * size * (1.0 + 0.12 * fancy)

	var art := preload("res://assets/art/game_art.gd").art_texture("effects_0" if look == Look.ARROW or look == Look.LANCE else "effects_1")
	if art:
		var sprite := Sprite2D.new()
		sprite.texture = art
		sprite.scale = Vector2.ONE * (22.0 / maxf(art.get_width(), art.get_height()))
		sprite.modulate = Color(1, 1, 1, 0.8)
		add_child(sprite)

	if fancy >= 1:
		# 빛남: 같은 색의 큰 반투명 원을 "더하기" 방식으로 겹쳐 그림
		var halo := make_glow(color, 10.0)
		halo.modulate.a = 0.24
		add_child(halo)
		var rim := Polygon2D.new()
		rim.polygon = visual.polygon
		rim.scale = Vector2(1.18, 1.42)
		rim.color = color.darkened(0.52)
		add_child(rim)
		move_child(rim, visual.get_index())
	if fancy >= 2:
		# 꼬리: 지나온 자리를 선으로 이어 그림 (투사체를 따라가지 않도록 top_level)
		_trail = Line2D.new()
		_trail.top_level = true
		_trail.width = (10.0 if fancy >= 3 else 7.0) * size
		var gradient := Gradient.new()
		gradient.colors = PackedColorArray([Color(color, 0), Color(color, 0.75), Color("#fff6d7")])
		gradient.offsets = PackedFloat32Array([0, 0.72, 1])
		_trail.gradient = gradient
		var curve := Curve.new()
		curve.add_point(Vector2(0, 0))
		curve.add_point(Vector2(1, 1))
		_trail.width_curve = curve
		# 밝은 수채화 배경에서도 꼬리의 고유색을 유지한다.
		_trail.z_index = -1
		add_child(_trail)
	if fancy >= 3:
		# 반짝이는 별 심
		_spark = Polygon2D.new()
		_spark.polygon = _star(12.0, 3.0, 4)
		_spark.color = Color(1, 1, 1, 0.55)
		_spark.material = _additive()
		add_child(_spark)


## 빛 번짐: 안쪽은 진하고 바깥은 옅은 원 두 겹 ("더하기" 방식이라 겹칠수록 밝아짐)
static func make_glow(c: Color, r: float) -> Node2D:
	var glow := Node2D.new()
	glow.show_behind_parent = true
	var outer := Polygon2D.new()
	outer.polygon = _circle(r * 1.6, 20)
	outer.color = Color(c.r * 0.5, c.g * 0.5, c.b * 0.5, 1.0)
	outer.material = _additive()
	glow.add_child(outer)
	var inner := Polygon2D.new()
	inner.polygon = _circle(r, 16)
	inner.color = Color(c.r * 0.8, c.g * 0.8, c.b * 0.8, 1.0)
	inner.material = _additive()
	glow.add_child(inner)
	return glow


static func _additive() -> CanvasItemMaterial:
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return m


static func _shape_points(l: Look) -> PackedVector2Array:
	match l:
		Look.ORB:
			return _circle(7.0, 12)
		Look.LANCE:
			return PackedVector2Array([Vector2(18, 0), Vector2(6, 3), Vector2(-14, 2), Vector2(-14, -2), Vector2(6, -3)])
		Look.STAR:
			return _star(9.0, 4.0, 5)
	return PackedVector2Array([Vector2(8, 0), Vector2(2, 4), Vector2(-6, 3), Vector2(-6, -3), Vector2(2, -4)])


static func _circle(r: float, n: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		pts.append(Vector2.RIGHT.rotated(TAU * i / n) * r)
	return pts


static func _star(outer: float, inner: float, points: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in points * 2:
		var r := outer if i % 2 == 0 else inner
		pts.append(Vector2.RIGHT.rotated(TAU * i / (points * 2)) * r)
	return pts

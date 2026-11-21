extends Weapon
## [부모] 지키는 별: 캐릭터 주위를 도는 별이 닿는 적에게 피해.
## count = 별 개수, power = 도는 반지름(픽셀). 같은 적은 0.5초에 한 번만 맞음.

const HIT_COOLDOWN := 0.5
const SPIN_SPEED := 3.2  ## 초당 회전 (라디안)

var _angle: float = 0.0
var _stars: Array[Area2D] = []
## 적마다 다음에 맞을 수 있는 시각
var _next_hit: Dictionary = {}


func _ready() -> void:
	on_level_changed()


func on_level_changed() -> void:
	for s in _stars:
		s.queue_free()
	_stars.clear()
	for i in count():
		var star := Area2D.new()
		star.collision_layer = 64   # player_projectile
		star.collision_mask = 32    # enemy_hurtbox
		star.monitorable = false
		var shape := CollisionShape2D.new()
		var circle := CircleShape2D.new()
		circle.radius = 11.0
		shape.shape = circle
		star.add_child(shape)
		var look := Polygon2D.new()
		look.polygon = Projectile._star(12.0, 5.0, 5)
		look.color = data.color
		look.material = Projectile._additive()
		star.add_child(look)
		star.add_child(Projectile.make_glow(data.color, 12.0))
		add_child(star)
		_stars.append(star)


func _physics_process(delta: float) -> void:
	var active := character != null and character.can_attack()
	visible = active
	if not active:
		return
	_angle += SPIN_SPEED * delta
	var now := Time.get_ticks_msec() / 1000.0
	for i in _stars.size():
		var star := _stars[i]
		star.position = Vector2.RIGHT.rotated(_angle + TAU * i / _stars.size()) * power()
		star.rotation = -_angle * 2.0
		for area in star.get_overlapping_areas():
			var enemy := area.get_parent()
			if not enemy.has_method("take_damage"):
				continue
			var id := enemy.get_instance_id()
			if _next_hit.get(id, 0.0) > now:
				continue
			_next_hit[id] = now + HIT_COOLDOWN
			enemy.take_damage(damage())

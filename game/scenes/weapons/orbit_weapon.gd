extends Weapon
## [부모] 지키는 별: 캐릭터 주위를 도는 별이 닿는 적에게 피해.
## count = 별 개수, power = 도는 반지름(픽셀). 같은 적은 0.5초에 한 번만 맞음.

const HIT_COOLDOWN := 0.5
const SPIN_SPEED := 3.2  ## 초당 회전 (라디안)

var _angle: float = 0.0
var _stars: Array[Area2D] = []
## 적마다 다음에 맞을 수 있는 시각 (아래 _time 기준)
var _next_hit: Dictionary = {}
## 이 무기의 게임 시간 (초). 물리 delta 를 누적하므로 슬로모션이면 느리게 흐르고,
## 일시정지 중에는 멈춥니다. (예전에는 실제 시계를 써서 실행 속도에 따라 재타격 간격이 달라졌음)
var _time: float = 0.0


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
		look.polygon = Projectile._star(12.0 + level, 5.0 + level * 0.5, 5)
		look.color = data.color
		var rim := Polygon2D.new()
		rim.polygon = Projectile._star(14.0 + level, 7.0 + level * 0.5, 5)
		rim.color = Color("#a45d2e")
		star.add_child(rim)
		star.add_child(look)
		star.add_child(Projectile.make_glow(data.color, 12.0))
		add_child(star)
		_stars.append(star)


func _physics_process(delta: float) -> void:
	_time += delta
	_prune_hit_records()
	var active := character != null and character.can_attack()
	visible = active
	if not active:
		return
	_angle += SPIN_SPEED * delta
	var now := _time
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
			Audio.weapon(data.id, level)


## 재타격 대기가 끝난 기록을 지웁니다. 끝난 기록은 "기록 없음"과 똑같이 동작하므로 결과는 그대로이고,
## 이미 사라진 적의 기록이 계속 쌓이지 않습니다.
func _prune_hit_records() -> void:
	if _next_hit.is_empty():
		return
	for id in _next_hit.keys():
		if _next_hit[id] <= _time:
			_next_hit.erase(id)

extends Node2D
## 비눗방울 하나. 천천히 떠가다가 적에게 닿거나 2.5초가 지나면 터집니다.

var velocity: Vector2 = Vector2.ZERO
var rank := 1
var damage: float = 15.0
var blast_radius: float = 60.0
var color: Color = Color(0.6, 0.9, 1.0)

var _life: float = 2.5
var _wobble: float = 0.0


func _physics_process(delta: float) -> void:
	_life -= delta
	_wobble += delta * 6.0
	position += velocity * delta
	velocity *= 0.99  # 점점 느려짐 (약 280픽셀까지 감)
	queue_redraw()
	if _life <= 0.0 or _touching_enemy():
		_pop()


func _touching_enemy() -> bool:
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.global_position.distance_to(global_position) < 22.0:
			return true
	return false


func _pop() -> void:
	GameManager.damage_enemies_around(global_position, blast_radius, damage)
	RingEffect.spawn(get_tree(), global_position, blast_radius, color, rank)
	queue_free()


func _draw() -> void:
	var r := 13.0 + sin(_wobble) * 1.5
	draw_circle(Vector2.ZERO, r, Color(color, 0.22))
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 24, Color(color, 0.9), 2.0)
	draw_circle(Vector2(-r * 0.35, -r * 0.35), r * 0.22, Color(1, 1, 1, 0.8))

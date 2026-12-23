class_name RingEffect
extends Node2D
## 퍼져 나가며 사라지는 원 (임시 효과). 마지막 외침, 호통, 우렁찬 울음에 씁니다.
## 사용법: RingEffect.spawn(get_tree(), 위치, 반지름, 색깔)

const DURATION := 0.35

var radius: float = 100.0
var color: Color = Color.WHITE
var _time: float = 0.0
var rank := 1


static func spawn(tree: SceneTree, world_position: Vector2, effect_radius: float, effect_color: Color, weapon_rank := 1) -> void:
	var container := tree.get_first_node_in_group("projectile_container")
	if container == null:
		return
	var fx := RingEffect.new()
	fx.radius = effect_radius
	fx.color = effect_color
	fx.rank = weapon_rank
	fx.global_position = world_position
	container.add_child(fx)


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()
	if _time >= DURATION:
		queue_free()


func _draw() -> void:
	var k := clampf(_time / DURATION, 0.0, 1.0)
	var wave := radius * (0.3 + 0.7 * k)
	draw_arc(Vector2.ZERO, wave, 0.0, TAU, 48, Color(color, 1.0 - k), 5.0)
	if rank >= 2:
		draw_arc(Vector2.ZERO, wave * 0.78, 0.0, TAU, 48, Color("#fff4c3", 1.0 - k), 2.0)
	if rank >= 3:
		for i in rank * 2:
			var ray := Vector2.RIGHT.rotated(i * PI / rank)
			var pos := ray * wave
			var length := 9.0 * (1.0 - k)
			var ink := Color("#ffefae", 1.0 - k)
			draw_line(pos - ray * length, pos + ray * length, ink, 3.0)
			draw_line(pos - ray.orthogonal() * length * 0.6, pos + ray.orthogonal() * length * 0.6, ink, 2.0)

class_name RingEffect
extends Node2D
## 퍼져 나가며 사라지는 원 (임시 효과). 마지막 외침, 호통, 우렁찬 울음에 씁니다.
## 사용법: RingEffect.spawn(get_tree(), 위치, 반지름, 색깔)

const DURATION := 0.35

var radius: float = 100.0
var color: Color = Color.WHITE
var _time: float = 0.0


static func spawn(tree: SceneTree, world_position: Vector2, effect_radius: float, effect_color: Color) -> void:
	var container := tree.get_first_node_in_group("projectile_container")
	if container == null:
		return
	var fx := RingEffect.new()
	fx.radius = effect_radius
	fx.color = effect_color
	fx.global_position = world_position
	container.add_child(fx)


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()
	if _time >= DURATION:
		queue_free()


func _draw() -> void:
	var k := clampf(_time / DURATION, 0.0, 1.0)
	draw_arc(Vector2.ZERO, radius * (0.3 + 0.7 * k), 0.0, TAU, 48, Color(color, 1.0 - k), 5.0)

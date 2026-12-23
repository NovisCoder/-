extends Weapon
## [아기] 비눗방울: 천천히 떠가다 적에 닿거나 시간이 다 되면 "펑" 터지며 주변에 피해.
## count = 비눗방울 수, power = 터지는 반지름(픽셀)

const BUBBLE := preload("res://scenes/weapons/bubble.gd")


func _fire() -> bool:
	var target := character.find_nearest_enemy(280.0)
	if target == null:
		return false
	var container := get_tree().get_first_node_in_group("projectile_container")
	if container == null:
		return false
	var aim := character.global_position.direction_to(target.global_position)
	for i in count():
		var bubble := BUBBLE.new()
		bubble.global_position = character.global_position
		bubble.velocity = aim.rotated(deg_to_rad(25.0) * (i - (count() - 1) / 2.0)) * 170.0
		bubble.damage = damage()
		bubble.blast_radius = power()
		bubble.color = data.color
		bubble.rank = level
		container.add_child(bubble)
	return true

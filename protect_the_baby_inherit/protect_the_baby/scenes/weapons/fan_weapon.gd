extends Weapon
## [부모] 세 갈래 손길: 가장 가까운 적 쪽으로 부채꼴 모양 여러 발.
## count = 발 수, power = 부채꼴 전체 각도(도)


func _fire() -> bool:
	var target := character.find_nearest_enemy(300.0)
	if target == null:
		return false
	var aim := character.global_position.direction_to(target.global_position)
	var n := count()
	var spread := deg_to_rad(power())
	for i in n:
		var t := 0.0 if n == 1 else float(i) / (n - 1) - 0.5
		shoot(aim.rotated(t * spread), Projectile.Look.ARROW, 560.0, 340.0)
	return true

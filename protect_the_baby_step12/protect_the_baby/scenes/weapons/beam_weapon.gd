extends Weapon
## [부모] 빛줄기: 아주 빠르고 긴 창이 적 여러 마리를 뚫고 지나감.
## count = 한 번에 쏘는 창 수 (여러 개면 반대 방향에도), power = 뚫는 적 수


func _fire() -> bool:
	var target := character.find_nearest_enemy(420.0)
	if target == null:
		return false
	var aim := character.global_position.direction_to(target.global_position)
	for i in count():
		var dir := aim.rotated(PI * i)  # 2개면 앞뒤로
		shoot(dir, Projectile.Look.LANCE, 950.0, 520.0, {"pierce": int(power()), "size": 1.3})
	return true

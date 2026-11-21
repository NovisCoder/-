extends Weapon
## [아기] 통통 공: 맞히면 가까운 다른 적에게 튕겨 가는 공.
## count = 공 개수, power = 튕기는 횟수


func _fire() -> bool:
	var target := character.find_nearest_enemy(260.0)
	if target == null:
		return false
	var aim := character.global_position.direction_to(target.global_position)
	for i in count():
		var dir := aim.rotated(deg_to_rad(18.0) * (i - (count() - 1) / 2.0))
		shoot(dir, Projectile.Look.ORB, 380.0, 300.0, {"bounce": int(power()), "size": 1.4})
	return true

extends Weapon
## [아기] 우렁찬 울음: 주기마다 아기 주변의 모든 적에게 피해 (주변에 적이 있을 때만).
## power = 울음이 닿는 반지름(픽셀). count 는 쓰지 않음.


func _fire() -> bool:
	if character.find_nearest_enemy(power()) == null:
		return false
	var hit := GameManager.damage_enemies_around(character.global_position, power(), damage())
	RingEffect.spawn(get_tree(), character.global_position, power(), data.color, level)
	print("[우렁찬 울음 Lv%d] 적 %d마리에게 피해 %.0f" % [level, hit, damage()])
	return true

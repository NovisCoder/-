class_name Weapon
extends Node2D
## 모든 무기가 물려받는 기본 스크립트입니다.
## 캐릭터의 "Weapons" 노드 아래에 붙어서 캐릭터를 따라다니고, 주기마다 _fire() 를 부릅니다.
## 무기마다 다른 점은 _fire() 안에만 적으면 됩니다.

var data: WeaponData
var level: int = 1
var character: CharacterBase

var _cooldown: float = 0.5


func _physics_process(delta: float) -> void:
	if character == null or not character.can_attack():
		return
	_cooldown -= delta
	if _cooldown > 0.0:
		return
	if _fire():
		_cooldown = data.at(data.cooldown, level)
		Audio.weapon(data.id, level)  # 레벨이 오르면 더 화려한 소리 (autoload/audio.gd)


## 쏘기. 실제로 쐈으면 true (적이 없어서 못 쐈으면 false → 다음 프레임에 다시 시도)
func _fire() -> bool:
	return false


## 레벨이 오를 때 불림 (모양이 바뀌는 무기는 바꿔 씀)
func on_level_changed() -> void:
	pass


# ---- 자주 쓰는 도우미 ----

## 모든 무기의 피해는 여기서만 계산합니다. 동행 중이면 30% (CharacterBase.get_attack_factor, 한 번만 곱함)
func damage() -> float:
	return character.stats.attack_damage * data.at(data.damage_factor, level) * character.get_attack_factor()


func count() -> int:
	return data.at(data.count, level)


func power() -> float:
	return data.at(data.power, level)


## 투사체 하나를 만들어 쏩니다.
func shoot(dir: Vector2, look: Projectile.Look, spd: float, range_px: float, extra := {}) -> Projectile:
	var container := get_tree().get_first_node_in_group("projectile_container")
	if container == null or character.projectile_scene == null:
		return null
	var shot := character.projectile_scene.instantiate() as Projectile
	shot.global_position = character.global_position
	shot.direction = dir
	shot.speed = spd
	shot.damage = damage()
	shot.lifetime = range_px / spd
	shot.look = look
	shot.color = data.color
	shot.fancy = 1 + mini(level / 2, 2)  # 무기는 처음부터 빛나고, 레벨이 오를수록 더 화려
	shot.shooter_name = data.id
	for key in extra:
		shot.set(key, extra[key])
	container.add_child(shot)
	return shot

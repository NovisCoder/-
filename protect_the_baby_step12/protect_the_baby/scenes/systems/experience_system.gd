extends Node
## 경험치와 레벨을 관리합니다. (부모와 아기가 하나의 경험치·레벨을 함께 씁니다)
## - 적이 죽으면 경험치 보석을 떨어뜨림 (drop_gem)
## - 보석을 주우면 경험치가 쌓이고, 다 차면 레벨업
## - 레벨업마다 활동 중인 캐릭터의 공격력·최대 HP가 조금씩 자동으로 오름
## - 성장 선택(부모 5레벨마다, 아기 10레벨마다)은 UpgradeManager 에 넘김

## 경험치나 레벨이 바뀔 때 (HUD 용)
signal xp_changed(xp: int, xp_needed: int, level: int)
signal leveled_up(new_level: int)

@export var config: BalanceConfig
@export var gem_scene: PackedScene
@export var upgrade_manager: Node

var level: int = 1
var xp: int = 0


func _ready() -> void:
	add_to_group("experience_system")


## 지금 레벨에서 다음 레벨까지 필요한 경험치
func xp_needed() -> int:
	return config.xp_base + (level - 1) * config.xp_growth


## 적이 죽은 자리에 보석 떨어뜨리기 (enemy.gd 가 부름)
func drop_gem(world_position: Vector2, amount: int) -> void:
	var container := get_tree().get_first_node_in_group("pickup_container")
	if gem_scene == null or container == null:
		return
	var gem := gem_scene.instantiate()
	gem.value = amount
	gem.magnet_radius = config.gem_magnet_radius
	gem.global_position = world_position
	container.call_deferred("add_child", gem)  # 적이 죽는 물리 처리 도중이라 한 박자 늦게 추가


## 경험치 얻기. 여러 레벨이 한 번에 오를 수도 있습니다.
func add_xp(amount: int) -> void:
	if GameManager.state == GameManager.State.GAME_OVER:
		return
	xp += amount
	while xp >= xp_needed():
		xp -= xp_needed()
		level += 1
		_on_level_up()
	xp_changed.emit(xp, xp_needed(), level)


## 테스트용: 다음 레벨까지 필요한 경험치를 한 번에 채움 (테스트 키 7)
func debug_level_up() -> void:
	add_xp(xp_needed() - xp)


func _on_level_up() -> void:
	GameManager.level = level
	print("[레벨업] Lv %d" % level)
	_apply_auto_growth()
	leveled_up.emit(level)
	if upgrade_manager:
		upgrade_manager.request_choice(level)


## 레벨업 자동 상승: 활동 중인 캐릭터만 (부모 단계: 부모·아기 / 아기 단계: 아기만)
func _apply_auto_growth() -> void:
	for character in [GameManager.parent, GameManager.baby]:
		if not is_instance_valid(character) or not character.is_active():
			continue
		character.multiply_stat("attack_damage", 1.0 + config.auto_attack_growth)
		character.multiply_stat("max_hp", 1.0 + config.auto_hp_growth)

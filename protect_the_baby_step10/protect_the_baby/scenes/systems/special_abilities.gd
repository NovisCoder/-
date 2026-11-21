extends Node
## 성장 카드로 얻은 "특별 능력"의 실제 동작을 모아 둔 곳입니다.
## 카드를 고르면 UpgradeManager 가 캐릭터의 specials 목록에 이름만 넣어 두고,
## 여기서 그 이름을 보고 알맞은 때에 효과를 냅니다.
##
##  유산 (부모가 쓰러지는 순간 딱 한 번)
##   legacy_hug      마지막 포옹  : 아기에게 보호막
##   legacy_shout    마지막 외침  : 부모 주변 적 밀쳐내기 + 피해
##   legacy_umbrella 남겨진 우산  : 일정 시간 아기가 받는 피해 감소
##  상시
##   roar_knockback  호통        : 부모가 맞을 때 주변 적 밀쳐내기
##  (우렁찬 울음은 아기 무기로 옮겼습니다: scenes/weapons/cry_weapon.gd)
##
## 수치는 data/balance/balance_config.tres 의 "특별 능력" 묶음에서 바꿉니다.

@export var config: BalanceConfig


func _ready() -> void:
	add_to_group("special_abilities")
	GameManager.state_changed.connect(_on_state_changed)


func _on_state_changed(new_state: GameManager.State) -> void:
	match new_state:
		GameManager.State.PARENT_ACTIVE:
			# 새 판 시작: 부모가 맞을 때를 듣기 시작
			var parent: CharacterBase = GameManager.parent
			if is_instance_valid(parent) and not parent.damaged.is_connected(_on_parent_damaged):
				parent.damaged.connect(_on_parent_damaged)
		GameManager.State.BABY_ACTIVE:
			# 부모가 쓰러짐 → 유산 발동 (BABY_ACTIVE 로는 한 판에 한 번만 바뀌므로 유산도 한 번만)
			_activate_legacies()


# ------------------------------------------------------------------
# 유산
# ------------------------------------------------------------------

func _activate_legacies() -> void:
	var parent: CharacterBase = GameManager.parent
	var baby: CharacterBase = GameManager.baby
	if not is_instance_valid(parent) or not is_instance_valid(baby):
		return

	if parent.specials.has("legacy_hug"):
		baby.add_shield(config.hug_shield)
		print("[유산] 마지막 포옹: 아기에게 보호막 %.0f" % config.hug_shield)

	if parent.specials.has("legacy_shout"):
		var hit := GameManager.damage_enemies_around(parent.global_position, config.shout_radius, config.shout_damage)
		GameManager.push_enemies_around(parent.global_position, config.shout_radius, config.shout_force)
		RingEffect.spawn(get_tree(), parent.global_position, config.shout_radius, Color(0.6, 0.8, 1.0))
		print("[유산] 마지막 외침: 적 %d마리에게 피해 %.0f" % [hit, config.shout_damage])

	if parent.specials.has("legacy_umbrella"):
		baby.apply_temp_damage_reduction(config.umbrella_factor, config.umbrella_seconds)
		print("[유산] 남겨진 우산: %.0f초 동안 아기가 받는 피해 ×%.1f" % [config.umbrella_seconds, config.umbrella_factor])


# ------------------------------------------------------------------
# 호통 (부모가 맞을 때)
# ------------------------------------------------------------------

func _on_parent_damaged(_amount: float) -> void:
	var parent: CharacterBase = GameManager.parent
	if not is_instance_valid(parent) or not parent.specials.has("roar_knockback"):
		return
	GameManager.push_enemies_around(parent.global_position, config.roar_radius, config.roar_force)
	RingEffect.spawn(get_tree(), parent.global_position, config.roar_radius, Color(1.0, 0.6, 0.4))

extends CharacterBase
## 아기 캐릭터입니다.
## 부모가 살아 있는 동안에는 Q 스왑으로 조작(PLAYER)하거나 부모를 따라다닙니다(COMPANION).
## 동행 중에는 모든 피해에 면역이고, 조작 중에는 적의 유일한 공격 대상입니다.
## 부모가 쓰러지면 GameManager 가 become_alone() 을 불러 혼자 남은 아기로 만듭니다.
## 아기가 쓰러지면 부모 생존 여부와 관계없이 게임 오버입니다.

## 부모가 쓰러진 뒤 아기 이동 속도에 곱하는 값.
## 0.65 → 기본 속도 170 이 약 110 이 되어 감기 바이러스와 비슷해집니다.
## (그동안 "아장아장"으로 올린 속도도 같은 비율로 줄어들어, 성장한 만큼은 여전히 빠릅니다)
@export var alone_speed_factor: float = 0.65

## 아기가 쓰러졌을 때 한 번만 보내는 신호 (GameManager 가 듣고 게임 오버 처리)
signal died

## 이미 쓰러졌는지 기억합니다. (신호를 한 번만 보내기 위해)
var is_dead: bool = false
## 부모가 쓰러져 혼자 남았는가 (become_alone 은 한 판에 한 번만 효과를 냄)
var is_alone: bool = false


func _ready() -> void:
	super._ready()
	# 시작 모드(동행)는 GameManager.start_run 이 정합니다.
	mode = Mode.COMPANION


## 부모가 쓰러졌을 때 GameManager 가 한 번 부릅니다.
## 조작권(이미 아기를 조작 중이면 그대로) + 혼자 속도 + 전환 직후 무적.
## 두 번 불려도 효과는 한 번만 적용됩니다. (스왑으로는 불리지 않음)
func become_alone(grace_time: float = 0.0) -> void:
	if is_alone:
		return
	is_alone = true
	if mode != Mode.PLAYER:
		set_controlled()
	multiply_stat("move_speed", alone_speed_factor)  # 혼자가 된 아기는 느림
	if grace_time > 0.0:
		start_invincible(grace_time)
	print("[Baby] 혼자 남음 (무적 %.1f초)" % grace_time)


## 예전 이름. become_alone 과 같음.
func become_player(grace_time: float = 0.0) -> void:
	become_alone(grace_time)


## 이동 속도.
## 부모가 살아 있는 동안(조작·동행 모두)에는 부모와 같은 규칙(가장 빠른 적보다 조금 빠른 최저 속도)을 따르지만,
## 혼자 남은 아기는 최저 속도 규칙을 따르지 않습니다. → 감기 바이러스보다 느릴 수 있음
## (혼자 속도 ×0.65, 슬픔 ×0.8 이 그대로 느껴지도록. 속도형 카드·유산으로만 빨라짐)
func get_move_speed() -> float:
	if is_alone:
		return stats.move_speed * GameManager.pace
	return super.get_move_speed()


## 부모를 잃은 슬픔: 모든 능력치를 factor 만큼 나쁘게 합니다. (0.8 = 20% 감소)
## GameManager 가 전환 때 한 번 부릅니다.
## - 최대 HP·공격력·이동 속도·공격 범위·초당 회복·무적 시간: × factor
## - 공격 주기: ÷ factor (공격이 20% 느려짐)
## - 받는 피해: × (2 - factor) (방어가 20% 약해짐 = 받는 피해 +20%)
## 무기 피해는 공격력에 곱해지므로 무기도 함께 약해집니다.
func apply_grief(factor: float) -> void:
	if factor >= 1.0:
		return
	for stat_name in ["max_hp", "attack_damage", "move_speed", "attack_range", "hp_regen", "invincible_time"]:
		multiply_stat(stat_name, factor)
	multiply_stat("attack_interval", 1.0 / factor)
	multiply_stat("damage_taken_multiplier", 2.0 - factor)
	print("[Baby] 슬픔: 모든 능력치 %d%% 감소" % roundi((1.0 - factor) * 100.0))


## HP가 0이 되면 CharacterBase 가 이 함수를 부릅니다.
func _on_hp_depleted() -> void:
	if is_dead:
		return
	is_dead = true
	mode = Mode.DEAD  # 이동·조작·피격이 모두 멈춤
	velocity = Vector2.ZERO
	set_hurtbox_enabled(false)
	_play_fallen_look()
	print("[Baby] 쓰러짐")
	died.emit()

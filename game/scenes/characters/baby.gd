extends CharacterBase
## 아기 캐릭터입니다.
## 부모 단계에서는 FOLLOW 모드로 부모를 따라다니고, 피해를 받지 않습니다.
## 부모가 쓰러지면 GameManager 가 become_player() 를 불러 조작권을 넘겨줍니다.

## 부모와 이 거리 안에 있으면 멈춥니다. (픽셀)
@export var follow_distance: float = 60.0
## 부모와 이 거리보다 멀어지면 빨리 따라갑니다. (픽셀)
@export var catch_up_distance: float = 220.0
## 멀어졌을 때 속도 배율 (아기는 부모보다 느려서, 이게 없으면 계속 뒤처집니다)
@export var catch_up_multiplier: float = 1.6
## 부모가 쓰러진 뒤 아기 이동 속도에 곱하는 값.
## 0.65 → 기본 속도 170 이 약 110 이 되어 감기 바이러스와 비슷해집니다.
## (그동안 "아장아장"으로 올린 속도도 같은 비율로 줄어들어, 성장한 만큼은 여전히 빠릅니다)
@export var alone_speed_factor: float = 0.65

## 아기가 쓰러졌을 때 한 번만 보내는 신호 (GameManager 가 듣고 게임 오버 처리)
signal died

## 따라갈 대상 (보통 부모)
var follow_target: Node2D = null
## 이미 쓰러졌는지 기억합니다. (신호를 한 번만 보내기 위해)
var is_dead: bool = false


func _ready() -> void:
	super._ready()
	mode = Mode.FOLLOW
	# 보호 1겹: 부모 단계에서는 피격 영역 자체를 꺼 둡니다. (적과 겹쳐도 감지조차 안 됨)
	set_hurtbox_enabled(false)


## main.gd 가 게임 시작 때 부릅니다.
func start_following(target: Node2D) -> void:
	follow_target = target
	mode = Mode.FOLLOW


## 부모가 쓰러졌을 때 GameManager 가 부릅니다.
## 따라가기를 멈추고 플레이어 조작으로 바뀝니다. (스탯·HP는 그대로 유지)
## grace_time: 넘겨받은 직후 무적 시간 (전환 유예)
func become_player(grace_time: float = 0.0) -> void:
	follow_target = null
	mode = Mode.PLAYER
	set_hurtbox_enabled(true)  # 이제부터 적에게 맞을 수 있음
	multiply_stat("move_speed", alone_speed_factor)  # 혼자가 된 아기는 느림
	if grace_time > 0.0:
		start_invincible(grace_time)
	print("[Baby] 조작권을 넘겨받음 (무적 %.1f초)" % grace_time)


## 이동 속도.
## 부모를 따라다닐 때는 부모와 같은 규칙(가장 빠른 적보다 조금 빠른 최저 속도)을 따르지만,
## 혼자 남은 아기는 최저 속도 규칙을 따르지 않습니다. → 감기 바이러스보다 느릴 수 있음
## (혼자 속도 ×0.65, 슬픔 ×0.8 이 그대로 느껴지도록. 속도형 카드·유산으로만 빨라짐)
func get_move_speed() -> float:
	if mode == Mode.PLAYER:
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


## 피해를 받을 수 있는가? (보호 2겹)
## 피격 영역이 꺼져 있는 것(1겹)과 별개로, 피해 함수 입구에서도 한 번 더 막습니다.
## 1) 플레이어 조작 중이어야 하고 (CharacterBase 규칙)
## 2) 게임이 "아기 단계"여야 합니다. (부모가 살아 있으면 절대 피해 없음)
func can_take_damage() -> bool:
	return super.can_take_damage() and GameManager.is_baby_active()


## 부모를 따라가는 간단한 AI
func _move_by_follow(_delta: float) -> void:
	if not is_instance_valid(follow_target):
		velocity = Vector2.ZERO
		return

	var to_target := follow_target.global_position - global_position
	var distance := to_target.length()

	if distance <= follow_distance:
		# 충분히 가까우면 멈춤
		velocity = Vector2.ZERO
		return

	var speed := get_move_speed()
	if distance > catch_up_distance:
		speed *= catch_up_multiplier

	# 멈추는 거리 근처에서는 천천히 다가가서 덜덜 떨리지 않게 함
	var slow_zone := 40.0
	var closeness: float = clampf((distance - follow_distance) / slow_zone, 0.2, 1.0)
	velocity = to_target.normalized() * speed * closeness

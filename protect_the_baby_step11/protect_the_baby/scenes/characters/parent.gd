extends CharacterBase
## 부모 캐릭터입니다.
## HP가 0이 되면 "쓰러짐(DOWNED)" 상태가 되어 그 자리에 남고,
## downed 신호를 딱 한 번 보냅니다. 그 뒤 처리는 GameManager가 맡습니다.

## 부모가 쓰러졌을 때 한 번만 보내는 신호
signal downed

## 이미 쓰러졌는지 기억합니다. (같은 순간 여러 번 맞아도 신호는 한 번만)
var is_downed: bool = false


func _ready() -> void:
	super._ready() # CharacterBase 의 _ready (스탯 복사본 만들기, HP 채우기)를 먼저 실행
	mode = Mode.PLAYER


## HP가 0이 되면 CharacterBase 가 이 함수를 부릅니다.
func _on_hp_depleted() -> void:
	if is_downed:
		return
	is_downed = true
	mode = Mode.DOWNED  # 이 순간부터 조작·이동·피격이 모두 멈춤
	velocity = Vector2.ZERO
	set_hurtbox_enabled(false)
	_play_fallen_look()
	print("[Parent] 쓰러짐")
	downed.emit()


## 테스트용: HP와 상관없이 바로 쓰러뜨립니다. (테스트 키 2번)
func debug_knock_down() -> void:
	if is_downed:
		return
	hp = 0.0
	hp_changed.emit(hp, stats.max_hp)
	_on_hp_depleted()

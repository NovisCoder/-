extends Node
## 게임 전체 상태와 "현재 타겟"을 결정하는 유일한 관리자입니다.
## 프로젝트 설정의 자동 로드(Autoload)에 등록되어 있어서,
## 어느 스크립트에서든 GameManager.이름 으로 바로 쓸 수 있습니다.
##
## 규칙: 상태(state)와 현재 타겟(current_target)은 이 파일에서만 바꿉니다.
## 적, 카메라, UI는 이 값을 "읽기만" 합니다.

## 타이틀에서 고르는 부모 종류와 아기 성별 (외형만 다름)
enum ParentType { DAD, MOM }
enum BabyGender { SON, DAUGHTER }

## 게임의 세 가지 상태
enum State {
	PARENT_ACTIVE, ## 부모를 조작하는 단계 (적은 부모만 노림)
	BABY_ACTIVE,   ## 부모가 쓰러진 뒤 아기를 조작하는 단계
	GAME_OVER,     ## 아기까지 쓰러진 상태
}

## 상태가 바뀌면 알립니다. (HUD, 연출 등이 이 신호를 듣습니다)
signal state_changed(new_state: State)
## 현재 타겟이 바뀌면 알립니다. (카메라 등이 이 신호를 듣습니다)
signal target_changed(new_target: Node2D)
## 부모가 쓰러진 순간 알립니다. (전환 연출이 이 신호로 시작)
signal parent_fallen
## 조작 중인 캐릭터가 바뀌면 알립니다. (Q 스왑, 부모가 쓰러져 아기로 넘어갈 때)
## 스왑은 이 신호만 보내고 state_changed 는 보내지 않습니다. (부모의 사랑·슬픔·유산이 다시 발동하지 않도록)
signal controlled_changed(new_controlled: Node2D)

## 지금 게임 단계 (부모 생존 / 아기 혼자 / 게임 오버). 스왑으로는 바뀌지 않습니다.
var state: State = State.PARENT_ACTIVE
## 지금 플레이어가 조작하는 캐릭터. 이 캐릭터만 입력으로 움직이고 피해를 받습니다.
var controlled: Node2D = null
## 지금 적이 노려야 하고 카메라가 따라가야 하는 캐릭터 = 항상 controlled
var current_target: Node2D = null

## 스왑 쿨타임 (게임 시간 초). 일시정지 중에는 흐르지 않습니다.
var swap_cooldown: float = 2.0
var _swap_cooldown_left: float = 0.0
## 동행 중(조작하지 않는) 캐릭터의 모든 공격 피해 배율 (기본 공격과 모든 무기에 한 번만 곱함)
var companion_damage_factor: float = 0.3
## 게임 오버 원인. "baby_died_parent_alive" (부모가 살아 있을 때 아기 사망) / "baby_died_alone" (부모가 쓰러진 뒤)
var end_reason: String = ""
## 이번 판의 부모와 아기 (main.gd가 start_run으로 등록)
var parent: Node2D = null
var baby: Node2D = null

## 타이틀에서 고른 값. 판이 바뀌어도 유지됩니다. ("다시 하기"는 같은 선택으로 시작)
var parent_type: ParentType = ParentType.DAD
var baby_gender: BabyGender = BabyGender.SON
var play_opening_next_run := false
var parent_variant := 0
var baby_variant := 0

## 이번 판 기록 (설계서 4장 "이번 판 기록은 GameManager가 갖습니다")
var kills: int = 0           ## 처치한 적 수
var level: int = 1           ## 도달한 레벨 (ExperienceSystem 이 알려 줌)
var parent_time: float = 0.0 ## 부모가 버틴 시간 (초)
var baby_time: float = 0.0   ## 아기가 혼자 버틴 시간 (초)
## 아기가 물려받은 유산 이름 (없으면 빈 글자). UpgradeManager 가 정해 줌
var inherited: String = ""

## 골드: 생존 시간 30초마다 지급. 아기가 혼자 버틴 시간은 두 배 (메시지 B: 아기의 힘을 더 크게 보상)
var gold_per_30s_parent: int = 5
var gold_per_30s_baby: int = 10

## 지난 판 결과. 결과 화면이 이 값을 읽습니다.
var last_result: Dictionary = {}

## 지금 게임 속도 배율. 적과 플레이어 이동 속도에 곱합니다. (생성기가 매 프레임 계산해 알려 줌)
var pace: float = 1.0
var enemy_pace := 0.6
## 플레이어 최저 이동 속도 = 지금 가장 빠른 적 속도 × 여유 배율. 속도 카드를 안 골라도 적보다 빠르게.
var min_player_speed: float = 0.0

## 전환 직후 아기 무적 시간 (초). 설계서 3장 "전환 직후 유예"
var transition_grace_time: float = 1.5
## 부모가 쓰러지면 아기의 모든 능력치에 곱하는 값. 0.8 = 20% 감소 ("슬픔")
## 화면 알림의 "20%" 도 이 값으로 계산됩니다.
var grief_stat_factor: float = 0.8
## 전환 연출: 부모가 쓰러진 뒤 아기로 넘어가기 전까지 슬로모션으로 보여 주는 시간 (실제 초)
## 0 이면 연출 없이 바로 전환 (테스트용)
var transition_effect_time: float = 1.2
## 슬로모션 속도 (0.25 = 4배 느리게)
var transition_time_scale: float = 0.25
## 지금 전환 연출 중인가
var is_transitioning: bool = false
## 판 번호. 연출 도중 새 판이 시작되면 이전 판의 연출을 무시하는 데 씀
var _run_id: int = 0
var _run_open := false
## 전환 순간 이 거리(픽셀) 안의 적을 아기에게서 밀어냅니다.
var transition_push_radius: float = 220.0
## 밀어내는 힘 (클수록 멀리 밀림)
var transition_push_force: float = 700.0


## 한 판을 시작할 때 main.gd가 부릅니다.
## 자동 로드는 판이 바뀌어도 남아 있으므로, 여기서 매번 처음 상태로 되돌립니다.
func start_run(new_parent: Node2D, new_baby: Node2D) -> void:
	_run_open = true
	parent = new_parent
	baby = new_baby
	state = State.PARENT_ACTIVE
	# 처음에는 부모를 조작하고, 아기는 부모를 따라다니는 동행 캐릭터
	controlled = parent
	current_target = parent
	parent.set_controlled()
	baby.set_companion(parent)
	_swap_cooldown_left = 0.0
	end_reason = ""
	kills = 0
	level = 1
	pace = 1.0
	min_player_speed = 0.0
	parent_time = 0.0
	baby_time = 0.0
	inherited = ""
	_run_id += 1
	is_transitioning = false
	Engine.time_scale = 1.0  # 연출 도중 다시 시작해도 속도가 원래대로

	# 부모가 쓰러지면 _on_parent_downed, 아기가 쓰러지면 _on_baby_died 가 불리도록 연결
	parent.connect("downed", _on_parent_downed)
	baby.connect("died", _on_baby_died)

	state_changed.emit(state)
	target_changed.emit(current_target)
	controlled_changed.emit(controlled)
	print("[GameManager] 새 판 시작: 상태 = PARENT_ACTIVE, 조작 = 부모")


## 스왑 쿨타임은 물리 프레임 delta(고정 간격 × 시간 배율 = 게임 시간)로 줄입니다.
## 일시정지 중에는 멈추고, 실제 시계나 화면 프레임 간격에 영향받지 않습니다.
func _physics_process(delta: float) -> void:
	if _swap_cooldown_left > 0.0:
		_swap_cooldown_left = maxf(_swap_cooldown_left - delta, 0.0)


## 생존 시간 재기. 부모 단계 시간과 아기 단계 시간을 따로 셉니다.
func _process(delta: float) -> void:
	if not is_instance_valid(parent):
		return  # 타이틀·결과 화면에서는 재지 않음
	if state == State.PARENT_ACTIVE:
		parent_time += delta
	elif state == State.BABY_ACTIVE:
		baby_time += delta


# ------------------------------------------------------------------
# 실시간 스왑 (Q)
# ------------------------------------------------------------------

## Q 키. 일시정지 중에는 이 노드가 입력을 받지 않으며, can_swap() 도 한 번 더 막습니다.
func _input(event: InputEvent) -> void:
	if event.is_action_pressed("swap") and not event.is_echo():
		if swap():
			get_viewport().set_input_as_handled()


## 남은 스왑 쿨타임 (초, 화면 표시용)
func get_swap_cooldown_left() -> float:
	return _swap_cooldown_left


## 지금 스왑할 수 있는가?
## 부모 생존 단계, 두 캐릭터 모두 활동 중, 일시정지(카드 창·슬픔 알림 포함)·전환 연출·게임 오버가 아니고,
## 쿨타임이 끝났을 때만.
func can_swap() -> bool:
	if state != State.PARENT_ACTIVE or is_transitioning:
		return false
	if not is_inside_tree() or get_tree().paused:
		return false
	if _swap_cooldown_left > 0.0:
		return false
	if not is_instance_valid(parent) or not is_instance_valid(baby):
		return false
	return parent.is_active() and baby.is_active()


## 조작 대상을 부모 ↔ 아기로 바꿉니다. 위치·HP·무기 쿨타임·무적 시간은 그대로 두고,
## 추가 무적도 주지 않습니다. 성공하면 true.
func swap() -> bool:
	if not can_swap():
		return false
	var next: Node2D = baby if controlled == parent else parent
	var previous: Node2D = controlled
	next.set_controlled()
	previous.set_companion(next)
	controlled = next
	current_target = next
	_swap_cooldown_left = swap_cooldown
	Audio.play("swap")
	controlled_changed.emit(controlled)
	print("[GameManager] 스왑: 조작 = %s" % controlled.name)
	return true


## 이번 판을 정리하고 결과를 남깁니다. 결과 화면으로 가기 직전에 main.gd 가 부릅니다.
## 부모·아기 노드는 곧 사라지므로 참조를 비워 둡니다. (사라진 노드를 건드리는 오류 방지)
func finish_run() -> void:
	if not _run_open:
		return
	_run_open = false
	Engine.time_scale = 1.0
	last_result = {
		"parent_time": parent_time,
		"baby_time": baby_time,
		"total_time": parent_time + baby_time,
		"kills": kills,
		"level": level,
		"gold": get_gold(),
		"inherited": inherited,
		"end_reason": end_reason,
	}
	# 골드·최고 기록 저장. 새 기록인지도 결과에 함께 담음 (결과 화면에서 "새 기록!" 표시)
	last_result.merge(SaveManager.record_run(last_result))
	parent = null
	baby = null
	controlled = null
	current_target = null
	print("[GameManager] 판 종료: %s" % str(last_result))


func abandon_run() -> void:
	_run_open = false
	_run_id += 1
	Engine.time_scale = 1.0
	is_transitioning = false
	parent = null
	baby = null
	controlled = null
	current_target = null


## 다른 스크립트에서 "지금 부모 단계인가?"를 쉽게 묻기 위한 함수
func is_parent_active() -> bool:
	return state == State.PARENT_ACTIVE


## 다른 스크립트에서 "지금 아기 단계인가?"를 쉽게 묻기 위한 함수
func is_baby_active() -> bool:
	return state == State.BABY_ACTIVE


## 이번 판에 지금까지 번 골드
func get_gold() -> int:
	return int(parent_time / 30.0) * gold_per_30s_parent + int(baby_time / 30.0) * gold_per_30s_baby


## 적이 죽을 때 enemy.gd 가 부릅니다.
func add_kill() -> void:
	kills += 1


## 상태 이름을 글자로 (화면 표시용)
func get_state_name() -> String:
	return State.keys()[state]


# ------------------------------------------------------------------
# 부모 → 아기 전환
# ------------------------------------------------------------------

## 부모의 downed 신호를 받으면 불립니다.
func _on_parent_downed() -> void:
	# 부모 단계일 때만 전환을 받아들입니다. (두 번 오더라도 한 번만 처리)
	if state != State.PARENT_ACTIVE or is_transitioning or not end_reason.is_empty():
		return
	is_transitioning = true
	parent_fallen.emit()
	if transition_effect_time <= 0.0:
		# 피해는 보통 물리 처리 도중에 일어납니다.
		# 그 한가운데서 상태를 바꾸면 오류가 날 수 있어서, 이번 프레임 처리가 끝난 직후로 미룹니다.
		call_deferred("_switch_to_baby")
		return
	# 전환 연출 중에는 아기를 이미 조작 중이어도 피해를 받지 않습니다.
	Engine.time_scale = transition_time_scale
	var my_run := _run_id
	# 타이머는 슬로모션·일시정지와 상관없이 실제 시간으로 잼 (마지막 true = 시간 배율 무시)
	await get_tree().create_timer(transition_effect_time, true, false, true).timeout
	if my_run != _run_id:
		return  # 그 사이 새 판이 시작됨
	Engine.time_scale = 1.0
	call_deferred("_switch_to_baby")


## 실제 전환. 순서가 중요합니다. (설계서 4장 "전환 순서")
func _switch_to_baby() -> void:
	if state != State.PARENT_ACTIVE or not end_reason.is_empty():
		return
	if not is_instance_valid(baby):
		push_error("[GameManager] 아기가 없어서 전환할 수 없습니다.")
		return

	# 1) 상태와 타겟 변경 → 이 순간부터 아기 혼자 (이후 스왑 불가)
	is_transitioning = false
	state = State.BABY_ACTIVE
	var control_moved := controlled != baby
	controlled = baby
	current_target = baby
	# 2) 혼자 남은 아기: 조작권(이미 아기를 조작 중이면 다시 주지 않음) + 혼자 속도 + 전환 직후 무적
	baby.become_alone(transition_grace_time)
	# 2-1) 슬픔: 아기의 모든 능력치 감소 (유산은 이 뒤에 받으므로 줄어들지 않음)
	baby.apply_grief(grief_stat_factor)
	# 3) 전환 유예: 아기 주변 적 밀어내기, 날아오던 적 탄 제거
	_push_enemies_away_from(baby.global_position)
	for bullet in get_tree().get_nodes_in_group("enemy_projectiles"):
		bullet.queue_free()
	# 4) 다른 시스템들에 알림 (카메라와 적은 current_target 을 읽으므로 자동으로 아기 쪽으로)
	#    state_changed(BABY_ACTIVE) 는 한 판에 한 번뿐 → 부모의 사랑·슬픔·유산도 한 번씩만 발동
	state_changed.emit(state)
	target_changed.emit(current_target)
	if control_moved:
		controlled_changed.emit(controlled)
	print("[GameManager] 전환 완료: 상태 = BABY_ACTIVE, 조작 = 아기")


## 전환 순간 아기 주변 적 밀어내기
func _push_enemies_away_from(center: Vector2) -> void:
	push_enemies_around(center, transition_push_radius, transition_push_force)


## center 에서 radius 안의 적들을 바깥쪽으로 밀어냅니다. 가까울수록 더 세게.
## (전환, 부모의 사랑 "마지막 외침", "호통" 이 함께 씁니다)
func push_enemies_around(center: Vector2, radius: float, force: float) -> void:
	for enemy in get_tree().get_nodes_in_group("enemies"):
		var offset: Vector2 = enemy.global_position - center
		var distance := offset.length()
		if distance > radius:
			continue
		var direction := offset.normalized() if distance > 1.0 else Vector2.RIGHT.rotated(randf() * TAU)
		var strength := lerpf(1.0, 0.5, distance / radius)
		enemy.apply_knockback(direction * force * strength)


## center 에서 radius 안의 적들에게 피해를 줍니다. 맞은 적 수를 돌려줍니다.
## (부모의 사랑 "마지막 외침", "우렁찬 울음" 이 씁니다)
func damage_enemies_around(center: Vector2, radius: float, amount: float) -> int:
	var hit := 0
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if enemy.is_dying():
			continue
		if enemy.global_position.distance_to(center) <= radius:
			enemy.take_damage(amount)
			hit += 1
	return hit


# ------------------------------------------------------------------
# 게임 오버 (부모 HP 0 그리고 아기 HP 0)
# ------------------------------------------------------------------

## 아기의 died 신호를 받으면 불립니다.
## 아기가 쓰러지면 부모가 살아 있어도 즉시 게임 오버입니다. (아기는 조작 중일 때만 피해를 받음)
func _on_baby_died() -> void:
	if state == State.GAME_OVER or end_reason != "":
		return
	end_reason = "baby_died_alone" if state == State.BABY_ACTIVE else "baby_died_parent_alive"
	call_deferred("_enter_game_over")


func _enter_game_over() -> void:
	if state == State.GAME_OVER:
		return
	state = State.GAME_OVER
	is_transitioning = false  # 전환 연출 도중이었다면 이후 전환은 무시됨 (_switch_to_baby 가 상태를 확인)
	Engine.time_scale = 1.0
	# 타겟은 비웁니다. (나중에 적들이 이 값을 보고 멈춤. 카메라는 마지막 위치에 머묾)
	current_target = null
	state_changed.emit(state)
	target_changed.emit(current_target)
	print("[GameManager] 게임 오버: 부모와 아기 모두 쓰러짐")

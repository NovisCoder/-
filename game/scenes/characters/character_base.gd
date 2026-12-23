class_name CharacterBase
extends CharacterBody2D
## 부모와 아기가 함께 쓰는 기본 캐릭터 스크립트입니다.
## parent.gd 와 baby.gd 는 이 스크립트를 "물려받아(extends)" 필요한 부분만 바꿉니다.
##
## 캐릭터가 지금 무엇을 하는지는 mode 값 하나로 정합니다.
## 입력(키보드)은 mode 가 PLAYER 인 캐릭터만 읽습니다.
## 그래서 부모와 아기가 동시에 키보드로 움직이는 일이 생기지 않습니다.
## mode 는 GameManager 만 바꿉니다 (set_controlled / set_companion, 쓰러짐은 각자).
##
## 동행 규칙 (실시간 스왑)
## - PLAYER(조작 중): 입력으로 이동, 적의 유일한 공격 대상, 피해를 받음, 공격 피해 100%
## - COMPANION(동행 중): 조작 캐릭터의 이동 방향 뒤쪽을 따라감, 모든 피해에 면역,
##   공격은 하지만 피해가 GameManager.companion_damage_factor(30%)

enum Mode {
	PLAYER,    ## 플레이어가 조작 중
	COMPANION, ## 조작 캐릭터를 따라다니는 동행 (부모·아기 공용)
	DOWNED,    ## (부모 전용) 쓰러짐
	DEAD,      ## (아기 전용) 쓰러짐 - 게임 오버 단계에서 사용
}

## 동행 이동: 조작 캐릭터와 이 거리를 두고 이동 방향 뒤쪽에 섭니다. (픽셀)
@export var follow_distance: float = 60.0
## 조작 캐릭터와 이보다 멀어지면 빨리 따라갑니다. (픽셀)
@export var catch_up_distance: float = 220.0
## 멀어졌을 때 속도 배율
@export var catch_up_multiplier: float = 1.6
## 따라갈 조작 캐릭터 (동행 중일 때만)
var follow_target: Node2D = null
## 조작 캐릭터가 마지막으로 움직인 방향 (멈춰 있어도 그 뒤쪽에 서기 위해 기억)
var _leader_dir: Vector2 = Vector2.ZERO

## HP가 바뀔 때마다 알립니다. (나중에 HP 바가 이 신호를 듣습니다)
signal hp_changed(current_hp: float, max_hp: float)
## 실제로 피해를 받았을 때 알립니다. (특별 능력 "호통" 등이 이 신호를 듣습니다)
signal damaged(amount: float)
signal attacked(direction: Vector2)

## 이 캐릭터의 기본 수치 (.tres 파일). 씬에서 연결되어 있습니다.
@export var base_stats: CharacterStats
## 자동 공격 때 쏘는 투사체 씬
@export var projectile_scene: PackedScene
## 투사체 색깔 (부모와 아기를 구분하기 쉽게)
@export var projectile_color: Color = Color.WHITE

## 공격 범위 원 표시 켜짐/꺼짐 (테스트 키 6). 모든 캐릭터가 함께 씀.
static var show_attack_range: bool = false

## 게임 중에 실제로 쓰는 수치. base_stats 의 "복사본"입니다.
## 원본(.tres)을 직접 바꾸면 다음 판까지 바뀐 값이 남는 버그가 생기므로 복사본을 씁니다.
var stats: CharacterStats
## 지금 모드
var mode: Mode = Mode.PLAYER
## 지금 HP
var hp: float = 0.0

## 남은 무적 시간 (초). 0보다 크면 피해를 받지 않습니다.
var _invincible_left: float = 0.0
## 맞았을 때 깜빡임 효과
var _flash_tween: Tween
## 다음 공격까지 남은 시간 (초)
var _attack_cooldown: float = 0.3

## 보호막. 피해를 HP보다 먼저 대신 받아 줍니다. (부모의 사랑 "마지막 포옹")
var shield: float = 0.0
## 일정 시간 동안 받는 피해를 줄이는 배율 (부모의 사랑 "남겨진 우산"). 1.0 = 줄이지 않음
var _temp_damage_factor: float = 1.0
var _temp_damage_left: float = 0.0


func _ready() -> void:
	add_to_group("characters")
	if base_stats == null:
		push_error("%s: base_stats(.tres)가 연결되지 않았습니다." % name)
		stats = CharacterStats.new()
	else:
		stats = base_stats.duplicate()
	hp = stats.max_hp


func _process(_delta: float) -> void:
	# 공격 범위 원을 다시 그림 (표시가 꺼져 있으면 빈 그림)
	queue_redraw()


func _draw() -> void:
	if show_attack_range and can_attack():
		draw_arc(Vector2.ZERO, stats.attack_range, 0.0, TAU, 64, Color(projectile_color, 0.45), 2.0)
	# 우산(피해 감소) 중이면 연한 하늘색 원
	if _temp_damage_left > 0.0:
		draw_circle(Vector2.ZERO, 30.0, Color(0.55, 0.8, 1.0, 0.22))
	# 보호막이 있으면 하늘색 테두리 (남은 양만큼 굵게)
	if shield > 0.0:
		draw_arc(Vector2.ZERO, 22.0, 0.0, TAU, 32, Color(0.5, 0.9, 1.0, 0.95), 2.0 + minf(shield / 10.0, 4.0))


func _physics_process(delta: float) -> void:
	if _invincible_left > 0.0:
		_invincible_left -= delta
	if _temp_damage_left > 0.0:
		_temp_damage_left -= delta
		if _temp_damage_left <= 0.0:
			_temp_damage_factor = 1.0

	if not is_active():
		# DOWNED, DEAD, 게임 오버 뒤 살아 있는 캐릭터: 움직이지 않음
		velocity = Vector2.ZERO
	elif mode == Mode.PLAYER:
		_move_by_input()
	else:
		_move_by_follow(delta)
	move_and_slide()
	_check_contact_damage()
	_update_auto_attack(delta)
	_update_regen(delta)


# ------------------------------------------------------------------
# 자동 공격
# ------------------------------------------------------------------

## 지금 공격할 수 있는 상태인가?
## 조작 중(PLAYER)이거나 동행 중(COMPANION)이면 공격합니다. (동행 중 피해는 get_attack_factor 로 줄어듦)
## 쓰러진 부모(DOWNED), 쓰러진 아기(DEAD), 게임 오버 뒤에는 공격하지 않습니다.
func can_attack() -> bool:
	return is_active()


## 모든 공격(기본 공격·모든 무기)에 곱하는 배율. 피해를 계산하는 두 곳
## (_fire_at, Weapon.damage)에서만 한 번 곱합니다. 조작 중 1.0, 동행 중 30%.
func get_attack_factor() -> float:
	return GameManager.companion_damage_factor if mode == Mode.COMPANION else 1.0


## 공격 주기마다 범위 안 가장 가까운 적에게 투사체를 쏩니다.
func _update_auto_attack(delta: float) -> void:
	if not can_attack():
		return
	_attack_cooldown -= delta
	if _attack_cooldown > 0.0:
		return
	var enemy := find_nearest_enemy(stats.attack_range)
	if enemy == null:
		return  # 범위 안에 적이 없으면 기다림 (적이 들어오면 바로 쏨)
	_fire_at(enemy)
	_attack_cooldown = stats.attack_interval


## 범위 안에서 가장 가까운 적을 찾습니다. 없으면 null.
func find_nearest_enemy(max_distance: float) -> Node2D:
	var boss := get_tree().get_first_node_in_group("active_rescue_boss") as Enemy
	if is_instance_valid(boss) and not boss.is_dying() and global_position.distance_to(boss.global_position) <= max_distance:
		return boss
	var nearest: Node2D = null
	var nearest_distance := max_distance
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if enemy.is_dying():
			continue
		var distance := global_position.distance_to(enemy.global_position)
		if distance <= nearest_distance:
			nearest_distance = distance
			nearest = enemy
	return nearest


## 기본 공격: 적 쪽으로 투사체를 쏩니다. 여러 발이면 부채꼴.
## 기본 공격도 무기처럼 레벨(shot_level 1~5)이 있습니다. (무기 카드 "보호의 빛"/"딸랑이")
##  Lv2 피해 +15%  Lv3 +1발  Lv4 피해 +30%  Lv5 +1발, 적 1마리 관통
## 연출은 캐릭터 레벨 대신 선택으로 높인 기본 공격 레벨을 따릅니다.
func _fire_at(enemy: Node2D) -> void:
	attacked.emit(global_position.direction_to(enemy.global_position))
	if projectile_scene == null:
		push_error("%s: projectile_scene 이 연결되지 않았습니다." % name)
		return
	var container := get_tree().get_first_node_in_group("projectile_container")
	if container == null:
		push_error("투사체를 넣을 곳(projectile_container 그룹)이 없습니다.")
		return
	# 다중 발사도 한 번의 공격이므로 투사체 반복문 밖에서 재생합니다.
	Audio.weapon("b_shot" if self == GameManager.baby else "p_shot", shot_level)
	var aim := global_position.direction_to(enemy.global_position)
	var count := shot_count_at(shot_level)
	var damage_factor := shot_factor_at(shot_level)
	var fancy := clampi(shot_level - 1, 0, 3)
	var spread := deg_to_rad(12.0)  # 투사체 사이 각도
	for i in count:
		var offset := (i - (count - 1) / 2.0) * spread
		var shot := projectile_scene.instantiate() as Projectile
		shot.global_position = global_position
		shot.direction = aim.rotated(offset)
		shot.damage = stats.attack_damage * damage_factor * get_attack_factor()
		shot.lifetime = stats.attack_range / shot.speed * 1.4
		shot.shooter_name = name
		shot.color = projectile_color
		shot.fancy = fancy
		shot.pierce = 1 if shot_level >= 5 else 0
		container.add_child(shot)


# ------------------------------------------------------------------
# 성장 (레벨업, 성장 카드)
# ------------------------------------------------------------------

## 성장 카드로 얻은 특별 능력 이름들 (예: "love_hug"). 실제 동작은 special_abilities.gd
var specials: Array[String] = []
## 기본 공격 레벨 (1~5)
var shot_level: int = 1


func shot_count_at(rank: int) -> int:
	return maxi(stats.projectile_count, 1) + int(rank >= 3) + int(rank >= 5)


func shot_factor_at(rank: int) -> float:
	return [1.0, 1.15, 1.15, 1.3, 1.3][clampi(rank, 1, 5) - 1]
## 가진 무기들이 붙는 노드
var _weapons: Node2D


## 무기 얻기 / 이미 있으면 레벨 올리기. (UpgradeManager 가 부름)
## 기본 공격(weapon_script 가 비어 있는 무기)은 shot_level 을 올립니다.
func add_weapon(data: WeaponData) -> void:
	if data.weapon_script == null:
		shot_level = mini(shot_level + 1, data.max_level())
		print("[%s] 기본 공격 '%s' Lv %d" % [name, data.title, shot_level])
		return
	if _weapons == null:
		_weapons = Node2D.new()
		_weapons.name = "Weapons"
		add_child(_weapons)
	for w in _weapons.get_children():
		if w.data == data:
			w.level = mini(w.level + 1, data.max_level())
			w.on_level_changed()
			print("[%s] 무기 '%s' Lv %d" % [name, data.title, w.level])
			return
	var weapon: Weapon = data.weapon_script.new()
	weapon.name = data.id
	weapon.data = data
	weapon.level = 1
	weapon.character = self
	_weapons.add_child(weapon)
	print("[%s] 새 무기 '%s' Lv 1" % [name, data.title])


## 무기 레벨 (없으면 0). 기본 공격은 shot_level.
func get_weapon_level(data: WeaponData) -> int:
	if data.weapon_script == null:
		return shot_level
	if _weapons:
		for w in _weapons.get_children():
			if w.data == data:
				return w.level
	return 0


## 가진 무기 목록 (화면 표시용): ["세 갈래 손길 Lv2", ...]
func get_weapon_names() -> Array[String]:
	var names: Array[String] = []
	if _weapons:
		for w in _weapons.get_children():
			names.append("%s Lv%d" % [w.data.id, w.level])
	return names


## 살아서 활동 중인가? (쓰러진 부모, 쓰러진 아기, 게임 오버 뒤에는 false)
## 게임 오버 뒤에는 살아 있는 부모도 움직이거나 공격하거나 보석을 줍지 않습니다.
func is_active() -> bool:
	if mode != Mode.PLAYER and mode != Mode.COMPANION:
		return false
	return GameManager.state != GameManager.State.GAME_OVER


## 조작 중인 캐릭터가 됩니다. (GameManager 만 부름)
## 위치·HP·무기 쿨타임·무적 시간은 그대로 두고, 추가 무적도 주지 않습니다.
func set_controlled() -> void:
	mode = Mode.PLAYER
	follow_target = null
	velocity = Vector2.ZERO
	_keep_hurtbox_on()


## 동행 캐릭터가 됩니다. leader(조작 캐릭터)를 따라다니고 모든 피해에 면역입니다. (GameManager 만 부름)
func set_companion(leader: Node2D) -> void:
	mode = Mode.COMPANION
	follow_target = leader
	_leader_dir = Vector2.ZERO
	_keep_hurtbox_on()


## 조작·동행 중에는 피격 영역을 항상 켜 둡니다. 면역 여부는 can_take_damage() 하나가 정합니다.
## 스왑 때마다 켜고 끄면(set_deferred) 겹침 목록이 다음 물리 프레임에야 갱신되어,
## 스왑 직후 첫 프레임에 새 조작 캐릭터가 맞지 않는 틈이 생기기 때문입니다.
## (실제로 켜는 것은 판 시작 때 한 번. 이미 켜져 있으면 아무것도 하지 않음)
func _keep_hurtbox_on() -> void:
	var shape := get_node_or_null("Hurtbox/CollisionShape2D") as CollisionShape2D
	if shape and shape.disabled:
		set_hurtbox_enabled(true)


## 예전 이름 (부모를 따라가기 시작). set_companion 과 같음.
func start_following(target: Node2D) -> void:
	set_companion(target)


## 수치에 더하기. 최대 HP가 늘면 지금 HP도 같은 만큼 늘려 줍니다.
func add_stat(stat_name: String, amount: float) -> void:
	var before = stats.get(stat_name)
	if before == null:
		push_error("%s: '%s' 라는 수치가 없습니다." % [name, stat_name])
		return
	stats.set(stat_name, before + amount)
	_after_stat_change(stat_name, before)


## 수치에 곱하기. (예: 공격력 ×1.3)
func multiply_stat(stat_name: String, factor: float) -> void:
	var before = stats.get(stat_name)
	if before == null:
		push_error("%s: '%s' 라는 수치가 없습니다." % [name, stat_name])
		return
	stats.set(stat_name, before * factor)
	_after_stat_change(stat_name, before)


func _after_stat_change(stat_name: String, before) -> void:
	if stat_name == "max_hp":
		hp = minf(hp + (stats.max_hp - before), stats.max_hp)
		hp_changed.emit(hp, stats.max_hp)
	print("[%s] %s: %s → %s" % [name, stat_name, str(snappedf(before, 0.01)), str(snappedf(stats.get(stat_name), 0.01))])


## 최대 HP의 일정 비율만큼 회복 (0.3 = 30%)
func heal_fraction(fraction: float) -> void:
	if not is_active():
		return
	hp = minf(hp + stats.max_hp * fraction, stats.max_hp)
	hp_changed.emit(hp, stats.max_hp)


## 초당 HP 회복 (성장 능력 "숨 고르기", "쑥쑥 회복")
func _update_regen(delta: float) -> void:
	if stats.hp_regen <= 0.0 or not is_active() or hp >= stats.max_hp:
		return
	hp = minf(hp + stats.hp_regen * delta, stats.max_hp)
	hp_changed.emit(hp, stats.max_hp)


## 내 Hurtbox(피격 영역)에 적의 Hitbox 나 적의 탄이 겹쳐 있으면 피해를 받습니다.
## 계속 붙어 있으면 무적 시간이 끝날 때마다 다시 맞습니다.
func _check_contact_damage() -> void:
	var hurtbox := get_node_or_null("Hurtbox") as Area2D
	if hurtbox == null or not can_take_damage() or _invincible_left > 0.0:
		return
	for area in hurtbox.get_overlapping_areas():
		# 적의 탄은 영역 자체가, 적 몸은 영역의 부모(적 노드)가 피해 값을 알려 줌
		var attacker: Node = area if area.has_method("get_contact_damage") else area.get_parent()
		if attacker.has_method("get_contact_damage"):
			if take_damage(attacker.get_contact_damage()) and attacker.has_method("on_hit_target"):
				attacker.on_hit_target()  # 맞힌 탄은 사라짐
			return  # 한 번에 하나의 피해만


## 피격 영역 켜기/끄기. 물리 처리 도중 바꾸면 오류가 날 수 있어 set_deferred 로 바꿉니다.
func set_hurtbox_enabled(enabled: bool) -> void:
	var shape := get_node_or_null("Hurtbox/CollisionShape2D") as CollisionShape2D
	if shape:
		shape.set_deferred("disabled", not enabled)


## 키보드 입력으로 8방향 이동
func _move_by_input() -> void:
	# get_vector 는 대각선일 때도 길이를 1로 맞춰 줍니다. (대각선이 더 빨라지지 않음)
	var direction := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	velocity = direction * get_move_speed()


## 실제 이동 속도 = 내 이동 속도 수치 × 게임 속도 배율.
## 단, 아무리 느려도 "지금 가장 빠른 적보다 조금 빠른 속도(GameManager.min_player_speed)" 아래로는 안 내려감.
func get_move_speed() -> float:
	return maxf(stats.move_speed * GameManager.pace, GameManager.min_player_speed)


## 동행 이동 (부모·아기 공용): 조작 캐릭터의 이동 방향 "뒤쪽" follow_distance 지점으로 갑니다.
## 조작 캐릭터가 멈춰 있으면 마지막 이동 방향의 뒤쪽에 서고, 아직 한 번도 움직이지 않았으면
## 지금 서 있는 쪽을 유지합니다. 스왑해도 순간이동하지 않고 지금 자리에서 걸어갑니다.
## 캐릭터 몸은 적·다른 캐릭터와 충돌하지 않으므로(충돌 마스크 = 벽만) 적을 막거나 끼이지 않습니다.
func _move_by_follow(delta: float) -> void:
	if not is_instance_valid(follow_target):
		velocity = Vector2.ZERO
		return
	var leader_pos := follow_target.global_position
	var leader_vel := Vector2.ZERO
	if follow_target is CharacterBody2D:
		leader_vel = (follow_target as CharacterBody2D).velocity
	if leader_vel.length() > 1.0:
		_leader_dir = leader_vel.normalized()
	var behind: Vector2
	if _leader_dir == Vector2.ZERO:
		var away := global_position - leader_pos
		behind = away.normalized() if away.length() > 1.0 else Vector2.DOWN
	else:
		behind = -_leader_dir
	var to_goal := leader_pos + behind * follow_distance - global_position
	var dist := to_goal.length()
	if dist <= 1.0:
		velocity = Vector2.ZERO
		return
	var speed := get_move_speed()
	if global_position.distance_to(leader_pos) > catch_up_distance:
		speed *= catch_up_multiplier
	# 목표 근처에서는 천천히 다가가서 덜덜 떨리지 않게, 한 프레임에 지나치지 않게
	var closeness := clampf(dist / 40.0, 0.2, 1.0)
	velocity = to_goal / dist * minf(speed * closeness, dist / maxf(delta, 0.0001))


# ------------------------------------------------------------------
# HP와 피해
# ------------------------------------------------------------------

## 지금 피해를 받을 수 있는 상태인가? 피해 판정은 이 한 곳에서만 합니다.
## 조작 중(PLAYER)인 캐릭터만 피해를 받습니다. 동행 캐릭터, 쓰러진 캐릭터, 게임 오버 뒤에는 면역.
## (피격 영역(Hurtbox)은 조작·동행 중 항상 켜 두므로, 스왑 직후 첫 물리 프레임부터 새 조작 캐릭터가
##  겹쳐 있는 적·탄에 바로 맞고, 동행 캐릭터에 닿은 탄은 소모되지 않고 그대로 지나갑니다)
func can_take_damage() -> bool:
	return mode == Mode.PLAYER and GameManager.state != GameManager.State.GAME_OVER and not GameManager.is_transitioning


## 피해를 받는 유일한 입구입니다. 적, 투사체, 테스트 키 모두 이 함수만 부릅니다.
## amount 는 "부모 기준" 피해이고, 캐릭터의 받는 피해 배율이 곱해집니다.
## 실제로 피해가 들어가면 true, 막히면 false 를 돌려줍니다.
func take_damage(amount: float) -> bool:
	if not can_take_damage():
		return false
	if _invincible_left > 0.0:
		return false

	var final_damage := amount * stats.damage_taken_multiplier * _temp_damage_factor
	_invincible_left = stats.invincible_time

	# 보호막이 먼저 받아 줌
	if shield > 0.0:
		var absorbed := minf(shield, final_damage)
		shield -= absorbed
		final_damage -= absorbed
		print("[%s] 보호막이 %.0f 막음 (남은 보호막 %.0f)" % [name, absorbed, shield])

	hp = maxf(hp - final_damage, 0.0)
	hp_changed.emit(hp, stats.max_hp)
	_flash()
	Audio.play("baby_hurt" if self == GameManager.baby else "parent_hurt", 0.0, 0.06)
	damaged.emit(final_damage)
	print("[%s] 피해 %.0f → HP %.0f / %.0f" % [name, final_damage, hp, stats.max_hp])

	if hp <= 0.0:
		_on_hp_depleted()
	return true


## HP가 0이 되었을 때 할 일. parent.gd 와 baby.gd 가 각자 바꿔서 씁니다.
func _on_hp_depleted() -> void:
	pass


## 몸 색깔 바꾸기 (타이틀에서 고른 외형을 입힐 때 사용. 나중에 그림 교체 자리)
func set_body_color(color: Color) -> void:
	var visual := get_node_or_null("Visual") as Polygon2D
	if visual:
		visual.color = color


## 보호막 더하기
func add_shield(amount: float) -> void:
	shield += amount


## 정해진 시간 동안 받는 피해에 factor 를 곱합니다. (0.5 = 절반)
func apply_temp_damage_reduction(factor: float, seconds: float) -> void:
	_temp_damage_factor = factor
	_temp_damage_left = seconds


## 남은 피해 감소 시간 (화면 표시용)
func get_temp_damage_left() -> float:
	return maxf(_temp_damage_left, 0.0)


## 정해진 시간 동안 무적으로 만듭니다. (전환 직후 아기 보호 등에 사용)
func start_invincible(seconds: float) -> void:
	_invincible_left = maxf(_invincible_left, seconds)


## 남은 무적 시간 (화면 표시용)
func get_invincible_left() -> float:
	return maxf(_invincible_left, 0.0)


## 쓰러진 모습 (임시): 납작해지고 어두워짐.
## 나중에 쓰러짐 애니메이션으로 바꿀 자리입니다.
func _play_fallen_look() -> void:
	z_index = -1  # 다른 캐릭터가 위로 지나가도 그 캐릭터가 보이도록
	var tween := create_tween().set_parallel(true)
	tween.tween_property(self, "modulate", Color(0.55, 0.55, 0.6), 0.4)
	var visual := get_node_or_null("Visual") as Node2D
	if visual:
		tween.tween_property(visual, "scale", Vector2(1.25, 0.45), 0.4)


## 맞았을 때 잠깐 빨갛게 깜빡이기
func _flash() -> void:
	var visual := get_node_or_null("Visual") as CanvasItem
	if visual == null:
		return
	if _flash_tween:
		_flash_tween.kill()
	visual.modulate = Color(1, 0.35, 0.35)
	_flash_tween = create_tween()
	_flash_tween.tween_property(visual, "modulate", Color.WHITE, 0.2)

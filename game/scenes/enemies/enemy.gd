class_name Enemy
extends CharacterBody2D
## 모든 적이 함께 쓰는 스크립트입니다. 어떤 적인지는 data(EnemyData)로 정해집니다.
##
## 가장 중요한 규칙: 적은 "누구를 쫓을지" 스스로 정하지 않습니다.
## 매 프레임 GameManager.current_target 을 읽어서 그쪽으로 갈 뿐입니다. (_get_target)
## 그래서 부모가 쓰러져 타겟이 아기로 바뀌면, 모든 적(나중에 생긴 적 포함)이 자동으로 아기를 쫓고,
## 원거리 적도 자동으로 아기를 조준합니다. 이 타겟 읽기 부분은 적 종류가 늘어나도 바꾸지 않습니다.

## 피해를 받을 때마다 알립니다. (나중에 피해 숫자 표시 등에 사용)
signal damaged(amount: float)
## 죽을 때 한 번 알립니다.
signal died(enemy: Enemy)

## 이 적의 수치 데이터 (.tres)
@export var data: EnemyData
## 원거리 적이 쏘는 탄 씬
@export var projectile_scene: PackedScene

## 생성기가 시간에 따라 정해 주는 체력 배율 (씬에 넣기 전에 설정)
var hp_multiplier: float = 1.0
## 이 적만 따로 빠르게/느리게 (보통 1.0). 시간에 따른 속도는 GameManager.pace 가 맡음
var speed_multiplier: float = 1.0

## 지금 체력
var hp: float = 0.0
## 밀려나는 힘. 시간이 지나면 0으로 줄어듭니다.
var _knockback: Vector2 = Vector2.ZERO
## 죽는 중인지 (같은 순간 두 발 맞아도 한 번만 죽도록)
var _dying: bool = false
var _flash_tween: Tween
## 원거리 적: 다음 발사까지 남은 시간
var _fire_cooldown: float = 0.0


func _ready() -> void:
	add_to_group("enemies")
	if data == null:
		push_error("Enemy: data(EnemyData)가 연결되지 않았습니다.")
		data = EnemyData.new()
	hp = data.max_hp * hp_multiplier
	_fire_cooldown = data.fire_interval * randf_range(0.5, 1.0)  # 처음 발사 시점을 조금씩 다르게
	_apply_look()


## 쫓을 대상. 반드시 GameManager 가 정한 값만 씁니다. (적 종류별로 바꾸지 마세요)
func _get_target() -> Node2D:
	var target := GameManager.current_target
	return target if is_instance_valid(target) else null


func _physics_process(delta: float) -> void:
	var target := _get_target()
	var move := Vector2.ZERO
	if target:
		var to_target := target.global_position - global_position
		var speed := data.move_speed * speed_multiplier * GameManager.enemy_pace
		if data.attack_type == EnemyData.AttackType.RANGED:
			move = _ranged_move(to_target, speed)
			_ranged_fire(target, delta)
		else:
			move = to_target.normalized() * speed
	# 타겟이 없으면(게임 오버) 그 자리에 멈춤

	velocity = move + _knockback
	_knockback = _knockback.move_toward(Vector2.ZERO, 1400.0 * delta)
	move_and_slide()


## 원거리 적 이동: 적당한 거리를 유지 (너무 멀면 다가가고, 너무 가까우면 물러남)
func _ranged_move(to_target: Vector2, speed: float) -> Vector2:
	var distance := to_target.length()
	if distance > data.keep_distance + 30.0:
		return to_target.normalized() * speed
	if distance < data.keep_distance - 60.0:
		return -to_target.normalized() * speed * 0.7
	return Vector2.ZERO


## 원거리 적 발사: 사거리 안이면 주기마다 타겟 쪽으로 탄을 쏨
func _ranged_fire(target: Node2D, delta: float) -> void:
	_fire_cooldown -= delta
	if _fire_cooldown > 0.0:
		return
	if global_position.distance_to(target.global_position) > data.fire_range:
		return
	_fire_cooldown = data.fire_interval
	if projectile_scene == null:
		return
	var container := get_tree().get_first_node_in_group("projectile_container")
	if container == null:
		return
	var shot := projectile_scene.instantiate()
	shot.global_position = global_position
	shot.direction = global_position.direction_to(target.global_position)
	shot.speed = data.projectile_speed
	shot.damage = data.projectile_damage
	shot.lifetime = data.fire_range / data.projectile_speed * 1.5
	container.add_child(shot)


## 캐릭터의 Hurtbox 가 이 적과 겹쳤을 때 물어보는 함수
func get_contact_damage() -> float:
	return data.contact_damage


## 밀려나게 하기 (전환 순간 등에 사용)
func apply_knockback(force: Vector2) -> void:
	_knockback = force


## 죽는 중인가? (캐릭터가 이미 죽어 가는 적을 다시 노리지 않도록)
func is_dying() -> bool:
	return _dying


## 투사체·범위 공격에 맞았을 때 불립니다.
func take_damage(amount: float) -> void:
	if _dying:
		return
	hp = maxf(hp - amount, 0.0)
	Audio.enemy_hit(is_in_group("active_rescue_boss"))
	damaged.emit(amount)
	_flash()
	if hp <= 0.0:
		_die()


func _die() -> void:
	_dying = true
	remove_from_group("enemies")  # 생성기의 적 수 계산과 공격 대상에서 바로 빠짐
	GameManager.add_kill()
	Audio.play("enemy_pop", 0.0, 0.1)
	died.emit(self)
	var experience := get_tree().get_first_node_in_group("experience_system")
	if experience:
		experience.drop_gem(global_position, data.xp_reward)
	# 충돌을 끄고 작아지며 사라짐 (임시 사망 연출)
	$BodyShape.set_deferred("disabled", true)
	$Hitbox/CollisionShape2D.set_deferred("disabled", true)
	$Hurtbox/CollisionShape2D.set_deferred("disabled", true)
	set_physics_process(false)
	var tween := create_tween()
	tween.tween_property(self, "scale", Vector2(0.1, 0.1), 0.15)
	tween.tween_callback(queue_free)


func _flash() -> void:
	var visual := $Visual as Polygon2D
	if _flash_tween:
		_flash_tween.kill()
	visual.modulate = Color(3, 3, 3)  # 하얗게 번쩍
	_flash_tween = create_tween()
	_flash_tween.tween_property(visual, "modulate", Color.WHITE, 0.12)


## 데이터에 맞춰 모양·색깔·충돌 범위를 정합니다. (임시 그림. 나중에 이미지로 바꿀 자리)
func _apply_look() -> void:
	var visual := $Visual as Polygon2D
	visual.color = data.color
	visual.polygon = _make_shape(data.shape, data.radius)

	# 충돌 모양은 적마다 크기가 다를 수 있으므로 새로 만들어 끼웁니다.
	var body_circle := CircleShape2D.new()
	body_circle.radius = data.radius
	$BodyShape.shape = body_circle

	var hit_circle := CircleShape2D.new()
	hit_circle.radius = data.radius
	$Hitbox/CollisionShape2D.shape = hit_circle
	$Hurtbox/CollisionShape2D.shape = hit_circle


## 임시 모양 만들기: 가시(바이러스), 뭉게(매연), 연기 꼬리(담배 연기)
static func _make_shape(shape: EnemyData.Shape, r: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	match shape:
		EnemyData.Shape.SPIKY:
			for i in 16:
				var rr := r if i % 2 == 0 else r * 0.68
				points.append(Vector2.RIGHT.rotated(TAU * i / 16.0) * rr)
		EnemyData.Shape.BLOB:
			for i in 20:
				var rr := r * (0.88 + 0.12 * sin(i * 2.3))
				points.append(Vector2.RIGHT.rotated(TAU * i / 20.0) * rr)
		EnemyData.Shape.WISP:
			for i in 18:
				var a := TAU * i / 18.0
				var rr := r * (0.8 + 0.25 * sin(a * 3.0))
				points.append(Vector2(cos(a) * rr, sin(a) * rr * 1.25 - r * 0.15))
	return points

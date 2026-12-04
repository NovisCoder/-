extends Node
## 적을 자동으로 만들어 내는 생성기입니다.
## 무엇을, 얼마나 자주, 얼마나 강하게 만들지는 모두 spawn_table(data/waves/spawn_table.tres)이 정합니다.
## - 등장 목록: 시간이 되면(unlock_time) 그 적이 나오기 시작, weight 비율로 섞여 나옴
## - 시간이 지날수록: 생성 간격이 짧아지고, 동시에 있을 수 있는 적이 많아지고, 적 체력·속도가 오름
## - 일정 시간마다 웨이브: 적이 원을 그리며 한꺼번에 몰려옴

## 만들어 낼 적 씬 (모든 적이 같은 씬을 쓰고 데이터만 다름)
@export var enemy_scene: PackedScene
## 적 등장 표와 난이도
@export var spawn_table: SpawnTable
## 테스트 키 4 로 소환할 기본 적
@export var enemy_data: EnemyData
## 게임 시작 후 첫 적이 나오기까지 기다리는 시간 (초)
@export var first_spawn_delay: float = 2.0
## 타겟에서 얼마나 떨어진 곳에 만들지 (픽셀). 화면 밖이 되도록 화면 대각선 절반보다 크게.
@export var spawn_distance: float = 760.0
## 만든 적을 넣을 노드
@export var enemies_container: Node2D

## 자동 생성 켜짐/꺼짐 (테스트 키 5)
var enabled: bool = true
## 테스트용: 실제보다 시간이 이만큼 더 흐른 것처럼 (테스트 키 T)
var debug_time_offset: float = 0.0

var _timer: float = 0.0
var _wave_timer: float = 0.0
var _waves_done: int = 0
var _boss_encounter := false


func _ready() -> void:
	_timer = first_spawn_delay
	_update_pace()
	_wave_timer = spawn_table.wave_interval if spawn_table else 60.0


# ------------------------------------------------------------------
# 지금 난이도 (시간에 따라 계산)
# ------------------------------------------------------------------

## 한 판이 시작된 뒤 흐른 시간 (초). 부모 단계 + 아기 단계.
func get_run_time() -> float:
	return GameManager.parent_time + GameManager.baby_time + debug_time_offset


func get_minutes() -> float:
	return get_run_time() / 60.0


func set_boss_encounter(active: bool) -> void:
	_boss_encounter = active
	_timer = current_interval()
	if not active:
		_wave_timer = maxf(_wave_timer, 12.0)


func current_interval() -> float:
	var t := spawn_table
	var interval := maxf(t.min_interval, t.base_interval * pow(t.interval_decay_per_minute, get_minutes()))
	return maxf(2.5, interval * 2.8) if _boss_encounter else interval


func current_max_enemies() -> int:
	var t := spawn_table
	return mini(t.max_enemies_cap, t.base_max_enemies + int(t.max_enemies_per_minute * get_minutes()))


func current_hp_multiplier() -> float:
	return 1.0 + spawn_table.hp_growth_per_minute * get_minutes()


## 지금 게임 속도 배율 (적·플레이어 공통)
func current_pace() -> float:
	var t := spawn_table
	return minf(t.pace_start + t.pace_per_minute * get_minutes(), t.pace_max)


## 하위 호환용 이름 (예전 테스트·화면 표시)
func current_speed_multiplier() -> float:
	return current_pace()


## 등장 표에 있는 적 중 가장 빠른 기본 속도
func fastest_enemy_speed() -> float:
	var best := 0.0
	for entry in spawn_table.entries:
		if entry.enemy:
			best = maxf(best, entry.enemy.move_speed)
	return best


## GameManager 에 지금 속도 배율과 플레이어 최저 속도를 알려 줌
func _update_pace() -> void:
	if spawn_table == null:
		return
	GameManager.pace = current_pace()
	GameManager.enemy_pace = minf(1.06, spawn_table.pace_start + 0.052 * get_minutes())
	GameManager.min_player_speed = fastest_enemy_speed() * GameManager.pace * spawn_table.player_min_margin


# ------------------------------------------------------------------
# 생성
# ------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_update_pace()  # 생성이 꺼져 있어도 속도는 계속 시간에 맞춤
	if not enabled or spawn_table == null or GameManager.state == GameManager.State.GAME_OVER:
		return
	_timer -= delta
	if _timer <= 0.0:
		_timer = current_interval()
		spawn_one()
	if _boss_encounter:
		return
	_wave_timer -= delta
	if _wave_timer <= 0.0:
		_wave_timer = spawn_table.wave_interval
		spawn_wave()


## 지금 나올 수 있는 적 중에서 비율(weight)대로 하나 고르기
func pick_enemy() -> EnemyData:
	var run_time := get_run_time()
	var total := 0.0
	for entry in spawn_table.entries:
		if entry.unlock_time <= run_time:
			total += entry.weight
	var roll := randf() * total
	for entry in spawn_table.entries:
		if entry.unlock_time <= run_time:
			roll -= entry.weight
			if roll <= 0.0:
				return entry.enemy
	return enemy_data


## 적 1마리를 타겟 주변 화면 밖에 만듭니다.
func spawn_one() -> Enemy:
	var target := GameManager.current_target
	if not is_instance_valid(target):
		return null
	if get_tree().get_nodes_in_group("enemies").size() >= current_max_enemies():
		return null
	var angle := randf() * TAU
	var spawn_position := target.global_position + Vector2.RIGHT.rotated(angle) * spawn_distance
	return spawn_at(spawn_position, pick_enemy())


## 웨이브: 타겟을 원으로 둘러싸며 한꺼번에 나옴 (최대 수를 넘지 않는 만큼만)
func spawn_wave() -> void:
	var target := GameManager.current_target
	if not is_instance_valid(target):
		return
	var count := spawn_table.wave_base_count + spawn_table.wave_count_growth * _waves_done
	var room := spawn_table.max_enemies_cap - get_tree().get_nodes_in_group("enemies").size()
	count = mini(count, room)
	_waves_done += 1
	for i in count:
		var angle := TAU * i / maxf(count, 1)
		spawn_at(target.global_position + Vector2.RIGHT.rotated(angle) * spawn_table.wave_radius, pick_enemy())
	print("[웨이브 %d] 적 %d마리" % [_waves_done, count])


## 정해진 위치에 적 1마리를 만듭니다. data 를 안 주면 기본 적.
func spawn_at(world_position: Vector2, data: EnemyData = null) -> Enemy:
	if enemy_scene == null or enemies_container == null:
		push_error("EnemySpawner: enemy_scene 또는 enemies_container 가 연결되지 않았습니다.")
		return null
	var enemy := enemy_scene.instantiate() as Enemy
	enemy.data = data if data else enemy_data  # 씬에 넣기 전에 정해야 _ready 에서 반영됨
	if spawn_table:
		enemy.hp_multiplier = current_hp_multiplier()
	enemy.global_position = world_position
	enemies_container.add_child(enemy)
	return enemy


## 타겟 주변 가까운 원 위에 여러 마리를 한 번에 만듭니다. (테스트 키 4)
func spawn_ring(count: int, distance: float = 300.0) -> void:
	var target := GameManager.current_target
	if not is_instance_valid(target):
		return
	for i in count:
		var angle := TAU * i / count
		spawn_at(target.global_position + Vector2.RIGHT.rotated(angle) * distance)


## 모든 적 없애기 (테스트 키 9)
func clear_all() -> void:
	for enemy in get_tree().get_nodes_in_group("enemies"):
		enemy.queue_free()


## 테스트용: 시간을 1분 앞당김 (테스트 키 T). 난이도·등장 적이 1분 뒤 상태가 됩니다.
func debug_skip_minute() -> void:
	debug_time_offset += 60.0
	print("[테스트] 시간 +1분 → 난이도 %.0f분 기준" % get_minutes())

extends Node2D
## 경험치 보석입니다. 적이 죽은 자리에 떨어집니다.
## 활동 중인 캐릭터(조작 중인 부모·아기, 따라다니는 아기)가 가까이 오면 끌려가서 흡수됩니다.

## 이 보석의 경험치
var value: int = 1
## 끌려오기 시작하는 거리 (ExperienceSystem 이 정해 줌)
var magnet_radius: float = 90.0

var _speed: float = 0.0
var _experience_system: Node


func _ready() -> void:
	add_to_group("xp_gems")
	_experience_system = get_tree().get_first_node_in_group("experience_system")


func _physics_process(delta: float) -> void:
	var collector := _nearest_collector()
	if collector == null:
		return
	var distance := global_position.distance_to(collector.global_position)
	if distance < 16.0:
		if _experience_system:
			_experience_system.add_xp(value)
		Audio.play("gem_pickup", 0.0, 0.12)
		queue_free()
		return
	if distance < magnet_radius:
		_speed = minf(_speed + 1200.0 * delta, 700.0)
		global_position = global_position.move_toward(collector.global_position, _speed * delta)


## 가장 가까운 "주울 수 있는" 캐릭터
func _nearest_collector() -> Node2D:
	var best: Node2D = null
	var best_distance := INF
	for character in [GameManager.parent, GameManager.baby]:
		if not is_instance_valid(character) or not character.is_active():
			continue
		var d := global_position.distance_to(character.global_position)
		if d < best_distance:
			best_distance = d
			best = character
	return best

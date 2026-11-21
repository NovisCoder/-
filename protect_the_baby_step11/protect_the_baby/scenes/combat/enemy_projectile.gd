extends Area2D
## 적(담배 연기)이 쏘는 연기 탄입니다.
## 부모·아기의 Hurtbox(피격 영역)가 이 탄을 감지해서 get_contact_damage() 로 피해를 물어봅니다.
## 피해가 실제로 들어가면 on_hit_target() 이 불려서 사라집니다.
## - 부모 단계에는 아기의 피격 영역이 꺼져 있으므로, 탄은 아기를 그냥 통과합니다.
## - 부모가 쓰러지는 순간 날아오던 탄은 GameManager 가 모두 지웁니다. ("enemy_projectiles" 그룹)

var direction: Vector2 = Vector2.RIGHT
var speed: float = 230.0
var damage: float = 15.0
var lifetime: float = 2.0


func _ready() -> void:
	add_to_group("enemy_projectiles")
	rotation = direction.angle()


func _physics_process(delta: float) -> void:
	position += direction * speed * delta
	lifetime -= delta
	if lifetime <= 0.0:
		queue_free()


func get_contact_damage() -> float:
	return damage


func on_hit_target() -> void:
	queue_free()

class_name CharacterStats
extends Resource
## 캐릭터 한 명의 기본 수치를 담는 "데이터 틀"입니다.
## 실제 값은 data/balance/ 폴더의 .tres 파일에 들어 있고,
## Godot 에디터에서 .tres 파일을 클릭하면 오른쪽 인스펙터에서 숫자를 바로 고칠 수 있습니다.

@export var max_hp: float = 100.0              ## 최대 HP
@export var damage_taken_multiplier: float = 1.0 ## 받는 피해 배율 (부모 1.0, 아기 1.5)
@export var invincible_time: float = 0.5       ## 맞은 뒤 무적 시간 (초)
@export var move_speed: float = 200.0          ## 이동 속도 (픽셀/초)
@export var attack_damage: float = 20.0        ## 기본 공격력
@export var attack_interval: float = 1.0       ## 공격 주기 (초)
@export var attack_range: float = 180.0        ## 공격 범위 (픽셀)
@export var projectile_count: int = 1          ## 한 번에 쏘는 투사체 수
@export var hp_regen: float = 0.0              ## 초당 HP 회복량

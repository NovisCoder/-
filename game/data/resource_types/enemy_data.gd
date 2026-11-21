class_name EnemyData
extends Resource
## 적 한 종류의 수치를 담는 "데이터 틀"입니다.
## 새 적을 만들 때는 코드를 고치지 않고, data/enemies/ 폴더에 .tres 파일만 하나 더 만든 뒤
## data/waves/spawn_table.tres 의 등장 목록에 한 줄 추가하면 됩니다.

## 공격 방식
enum AttackType {
	CONTACT, ## 닿으면 피해 (감기 바이러스, 매연 구름)
	RANGED,  ## 거리를 두고 탄을 쏨 + 닿아도 피해 (담배 연기)
}
## 임시 그림 모양
enum Shape { SPIKY, BLOB, WISP }

@export var display_name: String = "적"     ## 이름
@export var max_hp: float = 15.0            ## 체력
@export var move_speed: float = 110.0       ## 이동 속도 (픽셀/초)
@export var contact_damage: float = 20.0    ## 닿았을 때 피해 (부모 기준, 아기는 1.5배)
@export var xp_reward: int = 1              ## 경험치
@export var radius: float = 14.0            ## 크기 (픽셀)
@export var color: Color = Color(0.45, 0.85, 0.4) ## 임시 그림 색깔
@export var shape: Shape = Shape.SPIKY      ## 임시 그림 모양

@export_group("원거리 공격 (RANGED 일 때만)")
@export var attack_type: AttackType = AttackType.CONTACT
@export var projectile_damage: float = 15.0 ## 탄 피해 (부모 기준)
@export var fire_interval: float = 2.5      ## 몇 초마다 쏘는지
@export var fire_range: float = 380.0       ## 이 거리 안이면 쏨
@export var keep_distance: float = 260.0    ## 타겟과 이 거리를 유지하려고 함
@export var projectile_speed: float = 230.0 ## 탄 속도

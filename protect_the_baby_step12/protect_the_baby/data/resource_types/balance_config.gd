class_name BalanceConfig
extends Resource
## 게임 전체 밸런스 값입니다. data/balance/balance_config.tres 에서 숫자를 바꾸세요.

@export_group("경험치와 레벨")
## 레벨 1 → 2 에 필요한 경험치
@export var xp_base: int = 5
## 레벨이 하나 오를 때마다 필요한 경험치가 이만큼 늘어남
@export var xp_growth: int = 3
## 경험치 보석이 끌려오기 시작하는 거리 (픽셀)
@export var gem_magnet_radius: float = 90.0

@export_group("성장 선택")
## 부모가 성장을 고르는 레벨 간격
@export var parent_choice_every: int = 5
## 아기가 성장을 고르는 레벨 간격
@export var baby_choice_every: int = 10

@export_group("레벨업 자동 상승")
## 레벨업마다 공격력이 오르는 비율 (0.02 = 2%)
@export var auto_attack_growth: float = 0.02
## 레벨업마다 최대 HP가 오르는 비율 (0.02 = 2%)
@export var auto_hp_growth: float = 0.02

@export_group("특별 능력")
## 부모의 사랑 "마지막 포옹": 아기에게 주는 보호막 양
@export var hug_shield: float = 20.0
## 부모의 사랑 "마지막 외침": 부모 주변 반지름, 밀쳐내는 힘, 피해
@export var shout_radius: float = 260.0
@export var shout_force: float = 900.0
@export var shout_damage: float = 25.0
## 부모의 사랑 "남겨진 우산": 아기가 받는 피해 배율(0.7 = 30% 감소)과 지속 시간(초)
@export var umbrella_factor: float = 0.7
@export var umbrella_seconds: float = 8.0
## "호통": 부모가 맞을 때 밀쳐내는 반지름과 힘
@export var roar_radius: float = 130.0
@export var roar_force: float = 550.0

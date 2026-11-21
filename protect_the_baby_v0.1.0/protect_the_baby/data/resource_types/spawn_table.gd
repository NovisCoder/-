class_name SpawnTable
extends Resource
## 적 등장 표와 시간에 따른 난이도입니다. data/waves/spawn_table.tres 에서 숫자를 바꾸세요.
## "분"은 한 판이 시작된 뒤 흐른 시간(부모 단계 + 아기 단계)입니다.

## 등장하는 적 목록
@export var entries: Array[SpawnEntry] = []

@export_group("생성 간격")
## 처음 생성 간격 (초)
@export var base_interval: float = 1.0
## 1분마다 간격에 곱하는 값 (0.85 = 1분마다 15% 더 자주)
@export var interval_decay_per_minute: float = 0.85
## 가장 짧은 생성 간격 (초)
@export var min_interval: float = 0.2

@export_group("동시에 있을 수 있는 적 수")
@export var base_max_enemies: int = 40
@export var max_enemies_per_minute: int = 15
@export var max_enemies_cap: int = 200

@export_group("적 강화")
## 1분마다 적 체력이 오르는 비율 (0.12 = 12%)
@export var hp_growth_per_minute: float = 0.12

@export_group("게임 속도 (적과 플레이어 모두의 이동 속도 배율)")
## 시작할 때 배율 (0.6 = 원래 속도의 60%)
@export var pace_start: float = 0.6
## 1분마다 늘어나는 배율 (0.08 → 5분에 1.0, 10분에 1.4)
@export var pace_per_minute: float = 0.08
## 가장 빠른 배율
@export var pace_max: float = 1.4
## 플레이어는 항상 "지금 가장 빠른 적" 보다 이 배율 이상 빠름 (1.03 = 3% 더 빠름)
@export var player_min_margin: float = 1.03

@export_group("웨이브 (한꺼번에 몰려옴)")
## 몇 초마다 웨이브가 오는지
@export var wave_interval: float = 60.0
## 웨이브 한 번에 나오는 적 수 (처음)
@export var wave_base_count: int = 12
## 웨이브가 올 때마다 늘어나는 수
@export var wave_count_growth: int = 4
## 웨이브가 둘러싸는 거리 (픽셀)
@export var wave_radius: float = 520.0

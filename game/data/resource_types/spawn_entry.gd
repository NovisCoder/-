class_name SpawnEntry
extends Resource
## 적 등장 표의 한 줄: "어떤 적이 / 몇 초부터 / 얼마나 자주" 나오는지

@export var enemy: EnemyData
## 게임 시작 후 이 시간(초)부터 나오기 시작
@export var unlock_time: float = 0.0
## 나오는 비율. 다른 적보다 클수록 자주 나옴 (예: 6 과 2 이면 3:1)
@export var weight: float = 1.0

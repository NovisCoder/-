extends Node
## 골드와 최고 기록을 저장하고 불러옵니다. (자동 로드: 어디서나 SaveManager.이름 으로 사용)
## 저장 파일은 컴퓨터의 Godot 사용자 폴더에 save.cfg 로 저장됩니다.
##   Windows 예: C:\Users\<이름>\AppData\Roaming\Godot\app_userdata\아기를 지켜라\save.cfg
## 기록을 처음부터 다시 하고 싶으면 이 파일을 지우면 됩니다.

## 저장 파일 위치 (테스트할 때는 다른 파일로 바꿔서 실제 기록을 건드리지 않음)
var save_path: String = "user://save.cfg"

var total_gold: int = 0        ## 지금까지 모은 골드 (나중에 상점에서 사용)
var best_time: float = 0.0     ## 최고 총 생존 시간 (초)
var best_baby_time: float = 0.0 ## 아기가 혼자 가장 오래 버틴 시간 (초)
var best_level: int = 0        ## 가장 높이 오른 레벨
var history: Array[Dictionary] = []
var runs: int = 0              ## 플레이한 판 수


func _ready() -> void:
	load_data()


func load_data() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(save_path) != OK:
		_reset_values()  # 파일이 없으면 (처음 실행) 모두 0
		return
	total_gold = cfg.get_value("record", "total_gold", 0)
	best_time = cfg.get_value("record", "best_time", 0.0)
	best_baby_time = cfg.get_value("record", "best_baby_time", 0.0)
	best_level = cfg.get_value("record", "best_level", 0)
	runs = cfg.get_value("record", "runs", 0)
	history.clear()
	var saved_history = cfg.get_value("record", "history", [])
	if saved_history is Array:
		for entry in saved_history:
			if entry is Dictionary and entry.has_all(["attempt", "score", "total_time", "level"]):
				history.append(entry)


func save_data() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("record", "total_gold", total_gold)
	cfg.set_value("record", "best_time", best_time)
	cfg.set_value("record", "best_baby_time", best_baby_time)
	cfg.set_value("record", "best_level", best_level)
	cfg.set_value("record", "runs", runs)
	cfg.set_value("record", "history", history)
	var err := cfg.save(save_path)
	if err != OK:
		push_error("기록을 저장하지 못했습니다 (오류 %d)" % err)


## 한 판이 끝나면 GameManager.finish_run 이 부릅니다.
## 골드를 더하고 최고 기록을 갱신한 뒤 저장합니다. 무엇이 새 기록인지 돌려줍니다.
func record_run(result: Dictionary) -> Dictionary:
	var new_best_time: bool = result.total_time > best_time
	var new_best_baby: bool = result.baby_time > best_baby_time
	var new_best_level: bool = result.level > best_level
	var previous_score := 0
	for entry in history:
		previous_score = maxi(previous_score, int(entry.score))
	runs += 1
	var score := score_for_run(result)
	history.append({"attempt": runs, "score": score, "total_time": result.total_time, "level": result.level})
	total_gold += result.gold
	best_time = maxf(best_time, result.total_time)
	best_baby_time = maxf(best_baby_time, result.baby_time)
	best_level = maxi(best_level, result.level)
	save_data()
	return {"new_best_time": new_best_time, "new_best_baby": new_best_baby,
		"new_best_level": new_best_level, "new_best_score": score > previous_score,
		"score": score, "attempt": runs}


static func score_for_run(result: Dictionary) -> int:
	return floori(result.total_time) + 10 * int(result.kills) + 100 * int(result.level)


func ranked_runs(metric: String = "score") -> Array[Dictionary]:
	var ordered := history.duplicate()
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		for field in [metric, "score", "total_time", "level"]:
			if a[field] != b[field]:
				return a[field] > b[field]
		return a.attempt < b.attempt)
	return ordered


func reset_records() -> void:
	var gold := total_gold
	_reset_values()
	total_gold = gold
	save_data()


## 모든 기록 지우기 (테스트용)
func reset_all() -> void:
	_reset_values()
	save_data()


func _reset_values() -> void:
	total_gold = 0
	best_time = 0.0
	best_baby_time = 0.0
	best_level = 0
	runs = 0
	history.clear()

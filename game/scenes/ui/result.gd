extends Control
## 이번 모험의 결과와 개인 기록을 보여 줍니다.

const PORTRAITS := preload("res://scenes/ui/lobby_assets.gd")

@onready var retry_button: Button = %RetryButton
@onready var rank_button: Button = %RankButton
@onready var title_button: Button = %TitleButton


func _ready() -> void:
	var result := GameManager.last_result
	var parent_time: float = result.get("parent_time", 0.0)
	var baby_time: float = result.get("baby_time", 0.0)
	var total_time: float = result.get("total_time", 0.0)
	var kills: int = result.get("kills", 0)
	var level: int = result.get("level", 1)

	var is_mom := GameManager.parent_type == GameManager.ParentType.MOM
	var is_daughter := GameManager.baby_gender == GameManager.BabyGender.DAUGHTER
	var parent_word := "엄마" if is_mom else "아빠"
	%ParentPortrait.texture = _portrait("mom" if is_mom else "dad", GameManager.parent_variant)
	%BabyPortrait.texture = _portrait("daughter" if is_daughter else "son", GameManager.baby_variant)
	%ParentLine.text = "%s가 %s 동안 아기를 지켰어요." % [parent_word, format_time(parent_time)]
	if result.get("end_reason", "") == "baby_died_parent_alive":
		%BabyLine.text = "%s 곁에서 싸우던 아기가 쓰러졌어요." % parent_word
	else:
		%BabyLine.text = "아기는 혼자서 %s를 버텼어요!" % format_time(baby_time)
	var inherited: String = result.get("inherited", "")
	if not inherited.is_empty():
		%BabyLine.text += "   (유산: %s)" % inherited

	%TotalLine.text = format_time(total_time)
	%LevelValue.text = "Lv %d" % level
	%KillsValue.text = "%d마리" % kills
	%GoldLine.text = "획득 골드 +%d   ·   보유 %d" % [result.get("gold", 0), SaveManager.total_gold]
	_fill_score(result, total_time, level)
	var best_text := "최고 기록 %s   ·   아기 최고 %s" % [format_time(SaveManager.best_time), format_time(SaveManager.best_baby_time)]
	if result.get("new_best_time", false):
		best_text = "새 최고 기록!   " + best_text
	elif result.get("new_best_baby", false):
		best_text = "아기 새 기록!   " + best_text
	%BestLine.text = best_text
	_bind_buttons()


func _fill_score(result: Dictionary, total_time: float, level: int) -> void:
	var score: int = result.get("score", 0)
	%ScoreValue.text = "%d점" % score
	var highlights: Array[String] = []
	if result.get("new_best_score", false):
		highlights.append("새 최고 점수")
	if result.get("new_best_level", false):
		highlights.append("새 최고 레벨")
	%Badges.text = "   ·   ".join(highlights)
	%Badges.visible = not highlights.is_empty()
	var attempts := SaveManager.history
	if result.has("attempt") and attempts.size() >= 2:
		var previous := attempts[attempts.size() - 2]
		%ScoreComparison.text = "지난 판 대비 %+d점" % (score - int(previous.score))
		%TimeDelta.text = "지난 판 대비 %+.1f초" % (total_time - float(previous.total_time))
		%LevelDelta.text = "지난 판 대비 %+d" % (level - int(previous.level))
	else:
		%ScoreComparison.text = "첫 점수 기록" if result.has("attempt") else ""
		%TimeDelta.hide()
		%LevelDelta.hide()


func _bind_buttons() -> void:
	retry_button.pressed.connect(_on_retry_pressed)
	title_button.pressed.connect(_on_title_pressed)
	var records := preload("res://scenes/ui/pause_menu.gd").new()
	add_child(records)
	rank_button.pressed.connect(func():
		for button in [retry_button, rank_button, title_button]:
			button.focus_mode = Control.FOCUS_NONE
		records.show_records())
	records.closed.connect(func():
		for button in [retry_button, rank_button, title_button]:
			button.focus_mode = Control.FOCUS_ALL
		rank_button.grab_focus())
	retry_button.grab_focus()


func _portrait(role: String, variant: int) -> Texture2D:
	return PORTRAITS.texture(PORTRAITS.portrait_path(PORTRAITS.appearance_key(role, variant)))


static func format_time(seconds: float) -> String:
	var total := int(seconds)
	var minutes := total / 60
	var secs := total % 60
	if minutes > 0:
		return "%d분 %d초" % [minutes, secs]
	return "%d초" % secs


func _on_retry_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/main/main.tscn")


func _on_title_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/title.tscn")

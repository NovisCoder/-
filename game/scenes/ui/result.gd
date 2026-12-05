extends Control
## 결과 화면입니다. GameManager.last_result 를 읽어 보여 줍니다.
## 부모가 버틴 시간과 아기가 혼자 버틴 시간을 따로 보여 주는 것이 핵심입니다.
## (메시지 A: 부모가 지켜 준 시간 / 메시지 B: 아기가 스스로 버틴 시간)
## 골드와 최고 기록은 10단계에서 추가합니다.

@onready var parent_line: Label = %ParentLine
@onready var baby_line: Label = %BabyLine
@onready var total_line: Label = %TotalLine
@onready var gold_line: Label = %GoldLine
@onready var best_line: Label = %BestLine
@onready var retry_button: Button = %RetryButton
@onready var title_button: Button = %TitleButton


func _ready() -> void:
	var artwork := TextureRect.new()
	artwork.texture = preload("res://assets/art/game_art.gd").art_texture("storybook_ui_1")
	artwork.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	artwork.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	artwork.mouse_filter = Control.MOUSE_FILTER_IGNORE
	artwork.custom_minimum_size = Vector2(58, 58)
	artwork.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var page := $Center/VBox
	page.add_child(artwork)
	page.move_child(artwork, 0)
	var result := GameManager.last_result
	var parent_time: float = result.get("parent_time", 0.0)
	var baby_time: float = result.get("baby_time", 0.0)
	var total_time: float = result.get("total_time", 0.0)
	var kills: int = result.get("kills", 0)
	var level: int = result.get("level", 1)

	var parent_word := "엄마" if GameManager.parent_type == GameManager.ParentType.MOM else "아빠"
	parent_line.text = "%s가 %s 동안 아기를 지켰어요." % [parent_word, format_time(parent_time)]
	# 종료 원인: 부모가 살아 있을 때 아기가 쓰러짐 / 부모가 쓰러진 뒤 아기가 쓰러짐
	if result.get("end_reason", "") == "baby_died_parent_alive":
		baby_line.text = "%s 곁에서 싸우던 아기가 쓰러졌어요." % parent_word
	else:
		baby_line.text = "아기는 혼자서 %s를 버텼어요!" % format_time(baby_time)
	var inherited: String = result.get("inherited", "")
	if inherited != "":
		baby_line.text += "   (유산: %s)" % inherited
	total_line.text = "총 생존 시간 %s   ·   처치한 적 %d   ·   레벨 %d" % [format_time(total_time), kills, level]
	gold_line.text = "골드 +%d   (모은 골드 %d)" % [result.get("gold", 0), SaveManager.total_gold]
	var score: int = result.get("score", 0)
	var attempts := SaveManager.history
	var score_line := Label.new()
	score_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	score_line.add_theme_font_size_override("font_size", 24)
	score_line.add_theme_color_override("font_color", Color("#422d34"))
	score_line.text = "%s점%s" % [score, " · 새 최고 점수!" if result.get("new_best_score", false) else ""]
	if result.has("attempt") and attempts.size() >= 2:
		var previous := attempts[attempts.size() - 2]
		score_line.text += "   ·   지난 판 대비 %+.1f초 / 레벨 %+d" % [total_time - float(previous.total_time), level - int(previous.level)]
	page.add_child(score_line)
	page.move_child(score_line, total_line.get_index() + 1)
	var best_text := "최고 기록 %s   ·   아기 최고 %s" % [format_time(SaveManager.best_time), format_time(SaveManager.best_baby_time)]
	if result.get("new_best_time", false):
		best_text = "새 최고 기록!   " + best_text
	elif result.get("new_best_baby", false):
		best_text = "아기 새 기록!   " + best_text
	best_line.text = best_text + ("   ·   새 최고 레벨!" if result.get("new_best_level", false) else "")

	retry_button.pressed.connect(_on_retry_pressed)
	title_button.pressed.connect(_on_title_pressed)
	var records := preload("res://scenes/ui/pause_menu.gd").new()
	add_child(records)
	var rank_button := Button.new()
	rank_button.text = "내 순위 보기"
	rank_button.custom_minimum_size = Vector2(160, 58)
	rank_button.add_theme_font_size_override("font_size", 22)
	rank_button.pressed.connect(func():
		for button in [retry_button, rank_button, title_button]:
			button.focus_mode = Control.FOCUS_NONE
		records.show_records())
	records.closed.connect(func():
		for button in [retry_button, rank_button, title_button]:
			button.focus_mode = Control.FOCUS_ALL
		rank_button.grab_focus())
	title_button.get_parent().add_child(rank_button)
	rank_button.get_parent().move_child(rank_button, 1)
	retry_button.grab_focus()


## 초를 "1분 23초" 처럼 바꿉니다.
static func format_time(seconds: float) -> String:
	var total := int(seconds)
	var minutes := total / 60
	var secs := total % 60
	if minutes > 0:
		return "%d분 %d초" % [minutes, secs]
	return "%d초" % secs


func _on_retry_pressed() -> void:
	# 같은 선택(부모·아기)으로 바로 새 판
	get_tree().change_scene_to_file("res://scenes/main/main.tscn")


func _on_title_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/title.tscn")

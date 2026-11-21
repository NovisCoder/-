extends Control
## 결과 화면입니다. GameManager.last_result 를 읽어 보여 줍니다.
## 부모가 버틴 시간과 아기가 혼자 버틴 시간을 따로 보여 주는 것이 핵심입니다.
## (메시지 A: 부모가 지켜 준 시간 / 메시지 B: 아기가 스스로 버틴 시간)
## 골드와 최고 기록은 10단계에서 추가합니다.

@onready var parent_line: Label = %ParentLine
@onready var baby_line: Label = %BabyLine
@onready var total_line: Label = %TotalLine
@onready var retry_button: Button = %RetryButton
@onready var title_button: Button = %TitleButton


func _ready() -> void:
	var result := GameManager.last_result
	var parent_time: float = result.get("parent_time", 0.0)
	var baby_time: float = result.get("baby_time", 0.0)
	var total_time: float = result.get("total_time", 0.0)
	var kills: int = result.get("kills", 0)
	var level: int = result.get("level", 1)

	var parent_word := "엄마" if GameManager.parent_type == GameManager.ParentType.MOM else "아빠"
	parent_line.text = "%s가 %s 동안 아기를 지켰어요." % [parent_word, format_time(parent_time)]
	baby_line.text = "아기는 혼자서 %s를 버텼어요!" % format_time(baby_time)
	total_line.text = "총 생존 시간 %s   ·   처치한 적 %d   ·   레벨 %d" % [format_time(total_time), kills, level]

	retry_button.pressed.connect(_on_retry_pressed)
	title_button.pressed.connect(_on_title_pressed)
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

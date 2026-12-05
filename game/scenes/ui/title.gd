extends Control
## 타이틀 화면입니다. '시작하기'를 누르면 부모·아기를 고르는 선택 로비(lobby.tscn)로 갑니다.
## 부모·아기 선택값은 로비에서 GameManager 에 저장되어, 메인 게임 씬이 외형을 입힐 때 씁니다.
## (성장 방향은 여기서 고르지 않고, 플레이 중 레벨업 때 고릅니다)

const LOBBY_SCENE := "res://scenes/ui/lobby.tscn"

@onready var start_button: Button = %StartButton


func _ready() -> void:
	if SaveManager.runs == 0:
		%RecordLabel.text = "아직 기록이 없어요. 첫 판을 시작해 보세요!"
	else:
		%RecordLabel.text = "최고 기록 %s   ·   아기 최고 %s   ·   골드 %d" % [
			_format_time(SaveManager.best_time), _format_time(SaveManager.best_baby_time), SaveManager.total_gold]

	start_button.pressed.connect(_on_start_pressed)
	# 시작 버튼에 미리 초점을 둬서 Enter 나 Space 만 눌러도 시작되게 함
	start_button.grab_focus()


static func _format_time(seconds: float) -> String:
	var total := int(seconds)
	if total >= 60:
		return "%d분 %d초" % [total / 60, total % 60]
	return "%d초" % total


func _on_start_pressed() -> void:
	var story := preload("res://scenes/ui/opening_story.gd").new()
	story.name = "OpeningStory"
	story.completed.connect(func(): get_tree().change_scene_to_file(LOBBY_SCENE), CONNECT_ONE_SHOT)
	add_child(story)
	story.begin(self, true)

extends Node2D
## 메인 게임 씬의 시작과 끝을 담당합니다.
## 시작: 부모와 아기를 GameManager 에 등록하고, 타이틀에서 고른 외형을 입히고, 아기가 부모를 따라가게 합니다.
## 끝: 게임 오버가 되면 잠시 기다렸다가 결과 화면으로 이동합니다.

## 게임 오버 후 결과 화면으로 넘어가기까지 기다리는 시간 (초)
@export var result_delay: float = 2.5
@export var frodo_intro_enabled := true

## 타이틀에서 고른 값에 따른 임시 색깔 (나중에 그림으로 바꿀 자리)
const PARENT_COLORS := {
	GameManager.ParentType.DAD: Color(0.35, 0.55, 0.95),  # 아빠: 파랑
	GameManager.ParentType.MOM: Color(0.85, 0.45, 0.75),  # 엄마: 분홍보라
}
const BABY_COLORS := {
	GameManager.BabyGender.SON: Color(1.0, 0.82, 0.35),      # 아들: 노랑
	GameManager.BabyGender.DAUGHTER: Color(1.0, 0.68, 0.55), # 딸: 살구
}

@onready var parent: CharacterBase = $World/Parent
@onready var baby: CharacterBase = $World/Baby


func _ready() -> void:
	parent.set_body_color(PARENT_COLORS[GameManager.parent_type])
	baby.set_body_color(BABY_COLORS[GameManager.baby_gender])

	GameManager.state_changed.connect(_on_state_changed)
	# 부모를 조작, 아기는 동행으로 시작 (start_run 이 조작·동행 모드를 정함)
	GameManager.start_run(parent, baby)
	var rescue := preload("res://scenes/systems/frodo_rescue.gd").new()
	rescue.name = "FrodoRescue"
	rescue.intro_enabled = frodo_intro_enabled
	add_child(rescue)
	var encounters := preload("res://scenes/systems/family_bosses.gd").new()
	encounters.name = "FamilyBosses"
	add_child(encounters)
	var pause_menu := preload("res://scenes/ui/pause_menu.gd").new()
	pause_menu.name = "PauseMenu"
	add_child(pause_menu)
	pause_menu.attach(self)
	pause_menu.resumed.connect(func(): $UpgradeManager.call_deferred("_open_next"))
	if GameManager.play_opening_next_run:
		GameManager.play_opening_next_run = false
		var opening := preload("res://scenes/ui/opening_story.gd").new()
		opening.name = "OpeningStory"
		add_child(opening)
		opening.begin(self, false, true)


func _on_state_changed(new_state: GameManager.State) -> void:
	if new_state != GameManager.State.GAME_OVER:
		return
	# 이 씬 안에 타이머를 만들어 둡니다.
	# (기다리는 사이에 0 키로 새 판을 시작하면 이 씬과 함께 타이머도 사라져서 안전합니다)
	var timer := Timer.new()
	timer.one_shot = true
	timer.wait_time = result_delay
	timer.timeout.connect(_go_to_result)
	add_child(timer)
	timer.start()


func _go_to_result() -> void:
	GameManager.finish_run()
	get_tree().change_scene_to_file("res://scenes/ui/result.tscn")

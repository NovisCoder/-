extends Control
## 타이틀 화면입니다. 부모(아빠/엄마)와 아기 성별(아들/딸)을 고르고 게임을 시작합니다.
## 고른 값은 GameManager 에 저장되어, 메인 게임 씬이 외형을 입힐 때 씁니다.
## (성장 방향은 여기서 고르지 않고, 플레이 중 레벨업 때 고릅니다)

@onready var dad_button: Button = %DadButton
@onready var mom_button: Button = %MomButton
@onready var son_button: Button = %SonButton
@onready var daughter_button: Button = %DaughterButton
@onready var start_button: Button = %StartButton


func _ready() -> void:
	# 지난번에 고른 값으로 버튼을 눌러 둠
	dad_button.button_pressed = GameManager.parent_type == GameManager.ParentType.DAD
	mom_button.button_pressed = GameManager.parent_type == GameManager.ParentType.MOM
	son_button.button_pressed = GameManager.baby_gender == GameManager.BabyGender.SON
	daughter_button.button_pressed = GameManager.baby_gender == GameManager.BabyGender.DAUGHTER

	start_button.pressed.connect(_on_start_pressed)
	# 시작 버튼에 미리 초점을 둬서 Enter 나 Space 만 눌러도 시작되게 함
	start_button.grab_focus()


func _on_start_pressed() -> void:
	GameManager.parent_type = GameManager.ParentType.MOM if mom_button.button_pressed else GameManager.ParentType.DAD
	GameManager.baby_gender = GameManager.BabyGender.DAUGHTER if daughter_button.button_pressed else GameManager.BabyGender.SON
	get_tree().change_scene_to_file("res://scenes/main/main.tscn")

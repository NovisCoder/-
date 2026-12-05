extends Button


func _ready() -> void:
	text = "기록 초기화"
	pressed.connect(_ask)


func _ask() -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "기록을 초기화할까요?"
	dialog.dialog_text = "시도별 기록과 최고 기록을 지웁니다. 모은 골드는 보관됩니다."
	dialog.ok_button_text = "기록 초기화"
	dialog.cancel_button_text = "취소"
	dialog.confirmed.connect(_reset)
	dialog.canceled.connect(func(): grab_focus())
	dialog.close_requested.connect(func(): grab_focus())
	dialog.visibility_changed.connect(func():
		if not dialog.visible:
			dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered()
	dialog.get_cancel_button().grab_focus()


func _reset() -> void:
	SaveManager.reset_records()
	GameManager.last_result.clear()
	get_tree().change_scene_to_file("res://scenes/ui/title.tscn")

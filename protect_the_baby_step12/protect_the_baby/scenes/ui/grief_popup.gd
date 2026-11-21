extends CanvasLayer
## 부모가 쓰러지는 순간 화면 가운데에 크게 뜨는 알림입니다.
##   "부모의 죽음은 아기에게 가장 큰 슬픔입니다"
##   "아기의 모든 능력치는 20% 감소했습니다"
## 보이는 동안 게임이 멈춥니다. 시간이 지나거나 클릭/스페이스/엔터를 누르면 닫히고,
## 그다음에 유산 창이 열립니다. (UpgradeManager 가 closed 신호를 기다림)
## 이 노드는 일시정지 중에도 움직이도록 처리 모드가 "항상(Always)"입니다.

## 닫혔을 때 알림
signal closed

## 알림 켜기/끄기 (테스트용)
@export var enabled: bool = true
## 보여 주는 시간 (초). 나타나기·사라지기 시간은 따로
@export var show_seconds: float = 3.0
## 이 시간이 지나야 클릭으로 넘길 수 있음 (실수로 바로 넘기지 않도록)
@export var skip_after: float = 0.8

var is_showing: bool = false

@onready var root_control: Control = %Root
@onready var sub_label: Label = %SubLabel

var _tween: Tween
var _shown_time: float = 0.0
var _paused_by_me: bool = false


func _ready() -> void:
	visible = false
	GameManager.state_changed.connect(_on_state_changed)


func _on_state_changed(new_state: GameManager.State) -> void:
	if new_state == GameManager.State.BABY_ACTIVE and enabled:
		show_popup()


func show_popup() -> void:
	# 감소율은 GameManager.grief_stat_factor 에서 계산 (0.8 → 20%)
	var percent := roundi((1.0 - GameManager.grief_stat_factor) * 100.0)
	sub_label.text = "아기의 모든 능력치는 %d%% 감소했습니다" % percent
	is_showing = true
	_shown_time = 0.0
	visible = true
	# 이미 다른 창 때문에 멈춰 있었다면, 닫을 때 풀지 않음
	_paused_by_me = not get_tree().paused
	get_tree().paused = true

	root_control.modulate = Color(1, 1, 1, 0)
	_tween = create_tween()
	_tween.tween_property(root_control, "modulate:a", 1.0, 0.5)
	_tween.tween_interval(show_seconds)
	_tween.tween_property(root_control, "modulate:a", 0.0, 0.4)
	_tween.tween_callback(close)


func _process(delta: float) -> void:
	if is_showing:
		_shown_time += delta


func _input(event: InputEvent) -> void:
	if not is_showing or _shown_time < skip_after:
		return
	var click: bool = event is InputEventMouseButton and event.pressed
	if click or event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		close()


func close() -> void:
	if not is_showing:
		return
	is_showing = false
	visible = false
	if _tween and _tween.is_valid():
		_tween.kill()
	if _paused_by_me:
		get_tree().paused = false
	closed.emit()

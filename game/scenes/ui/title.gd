extends Control
## 타이틀 화면입니다. '시작하기'를 누르면 오프닝을 본 뒤 부모·아기를 고르는 선택 로비(lobby.tscn)로 갑니다.
## '점수 보기'는 지금까지의 판 기록 순위를 보여 주고, 그 화면에서 기록을 초기화할 수 있습니다.
## (성장 방향은 여기서 고르지 않고, 플레이 중 레벨업 때 고릅니다)

const LOBBY_SCENE := "res://scenes/ui/lobby.tscn"
## 힉스필드로 만든 타이틀 로고 이미지를 이 경로에 두면 글자 제목 대신 표시합니다.
const LOGO_PATH := "res://assets/art/first/title_logo.png"
const KEY_FONT := preload("res://assets/fonts/NanumGothic-Bold.ttf")
const TEXT_FONT := preload("res://assets/fonts/NanumGothic-Regular.ttf")
## 조작 안내: [키 이름들, 설명]. 키가 없으면 설명만 표시합니다.
const KEY_GUIDE := [
	[["W", "A", "S", "D"], "이동"],
	[["Q"], "교대"],
	[["Esc"], "쉬기"],
	[[], "공격은 자동"],
]

@onready var start_button: Button = %StartButton
@onready var records_button: Button = %RecordsButton

var records: CanvasLayer


func _ready() -> void:
	_show_logo_if_ready()
	_refresh_record_line()
	_build_key_guide()

	records = preload("res://scenes/ui/pause_menu.gd").new()
	records.name = "Records"
	records.allow_reset = true
	add_child(records)
	records.closed.connect(_on_records_closed)

	start_button.pressed.connect(_on_start_pressed)
	records_button.pressed.connect(_on_records_pressed)
	# 시작 버튼에 미리 초점을 둬서 Enter 나 Space 만 눌러도 시작되게 함
	start_button.grab_focus()


func _show_logo_if_ready() -> void:
	if not ResourceLoader.exists(LOGO_PATH):
		return
	%TitleLogo.texture = load(LOGO_PATH)
	%TitleLogo.show()
	# 제목 글자는 접근성·테스트용으로 남기고 화면에서만 숨김
	%TitleLabel.hide()
	# 로고에 우산 장식과 "Protect the Baby" 리본이 들어 있으므로 따로 둔 영문 줄·방패 엠블럼은 숨김
	$Center/VBox/Tagline.hide()
	$Center/VBox/Emblem.hide()


func _refresh_record_line() -> void:
	if SaveManager.runs == 0:
		%RecordLabel.text = "아직 기록이 없어요. 첫 판을 시작해 보세요!"
	else:
		%RecordLabel.text = "최고 기록 %s   ·   아기 최고 %s   ·   골드 %d" % [
			_format_time(SaveManager.best_time), _format_time(SaveManager.best_baby_time), SaveManager.total_gold]


func _build_key_guide() -> void:
	var rows: HBoxContainer = %Rows
	for i in KEY_GUIDE.size():
		if i > 0:
			rows.add_child(_guide_text("·", 0.55))
		for key_name in KEY_GUIDE[i][0]:
			rows.add_child(_keycap(key_name))
		rows.add_child(_guide_text(KEY_GUIDE[i][1], 0.95))


func _keycap(key_name: String) -> PanelContainer:
	var cap := PanelContainer.new()
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1.0, 0.96, 0.88, 0.92)
	style.border_color = Color(0.55, 0.38, 0.3, 0.9)
	style.set_border_width_all(1)
	style.border_width_bottom = 3
	style.set_corner_radius_all(6)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 2
	style.content_margin_bottom = 2
	cap.add_theme_stylebox_override("panel", style)
	var label := Label.new()
	label.text = key_name
	label.add_theme_font_override("font", KEY_FONT)
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", Color("#4a3028"))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.custom_minimum_size.x = 12
	cap.add_child(label)
	return cap


func _guide_text(value: String, alpha: float) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_override("font", TEXT_FONT)
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.88, alpha))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


static func _format_time(seconds: float) -> String:
	var total := int(seconds)
	if total >= 60:
		return "%d분 %d초" % [total / 60, total % 60]
	return "%d초" % total


func _set_menu_focusable(enabled: bool) -> void:
	for button in [start_button, records_button, %DisplaySettingsButton]:
		button.focus_mode = Control.FOCUS_ALL if enabled else Control.FOCUS_NONE


func _on_records_pressed() -> void:
	_set_menu_focusable(false)
	records.show_records()


func _on_records_closed() -> void:
	_set_menu_focusable(true)
	_refresh_record_line()
	records_button.grab_focus()


func _on_start_pressed() -> void:
	var story := preload("res://scenes/ui/opening_story.gd").new()
	story.name = "OpeningStory"
	story.completed.connect(func(): get_tree().change_scene_to_file(LOBBY_SCENE), CONNECT_ONE_SHOT)
	add_child(story)
	story.begin(self, true)

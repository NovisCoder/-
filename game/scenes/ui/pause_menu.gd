extends CanvasLayer

signal closed
signal resumed

const FONT := preload("res://assets/fonts/NanumGothic-Bold.ttf")
const THEME := preload("res://assets/ui_theme.tres")
const ART := preload("res://assets/art/game_art.gd")
const PORTRAITS := preload("res://scenes/ui/lobby_assets.gd")
const FRODO := preload("res://scenes/systems/frodo_rescue.gd")
const TITLE := "res://scenes/ui/title.tscn"
const RESET_RECORDS := preload("res://scenes/ui/reset_records.gd")
const INK := Color("#422d34")
const MUTED := Color("#68493f")
const SKILL_ART := ["watercolor_heart", "watercolor_star", "watercolor_shield", "watercolor_paw", "storybook_ui_2"]
const METRICS := ["score", "total_time", "level", "attempt"]

var _arena: Node
var _overlay: ColorRect
var _page: VBoxContainer
var _view := ""
var _sort := 0
var _paused_here := false
## 타이틀에서 연 점수 화면에만 기록 초기화 버튼을 보여 줌
var allow_reset := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 25
	_overlay = ColorRect.new()
	_overlay.color = Color(0.21, 0.12, 0.19, 0.58)
	_overlay.theme = THEME
	add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.hide()


func attach(arena: Node) -> void:
	_arena = arena


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not key or not key.pressed or key.echo or (key.keycode != KEY_ESCAPE and key.physical_keycode != KEY_ESCAPE):
		return
	if _overlay.visible:
		if _arena and _view != "menu":
			_show_menu()
		else:
			_close()
	elif _arena and not get_tree().paused and not GameManager.is_transitioning and GameManager.state != GameManager.State.GAME_OVER:
		_paused_here = true
		get_tree().paused = true
		_show_menu()
	else:
		return
	get_viewport().set_input_as_handled()


func _show_menu() -> void:
	_setup_page("menu", "잠깐 쉬어 가요", Vector2(460, 0))
	_action(_page, "계속하기", _close).grab_focus()
	_action(_page, "스킬 보기", _show_skills)
	_action(_page, "점수 보기", show_records)
	_action(_page, "집에 가기", _confirm_home)


func _confirm_home() -> void:
	_setup_page("home", "집에 갈까요?", Vector2(492, 0))
	_page.add_child(_label("이번 판의 점수와 진행 기록은 저장되지 않아요.", 18))
	_action(_page, "계속 플레이", _show_menu).grab_focus()
	_action(_page, "집에 가기", _go_home)


func is_pausing_game() -> bool:
	return _paused_here


func _go_home() -> void:
	GameManager.abandon_run()
	_paused_here = false
	get_tree().paused = false
	_close()
	get_tree().change_scene_to_file(TITLE)


func _close() -> void:
	_overlay.hide()
	if _paused_here:
		_paused_here = false
		get_tree().paused = false
		resumed.emit()
	closed.emit()


func _setup_page(view: String, title: String, minimum: Vector2) -> void:
	for old in _overlay.get_children():
		_overlay.remove_child(old)
		old.queue_free()
	_view = view
	_overlay.show()
	var center := CenterContainer.new()
	_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var paper := PanelContainer.new()
	paper.custom_minimum_size = minimum
	center.add_child(paper)
	var style := THEME.get_stylebox("panel", "PanelContainer").duplicate() as StyleBoxFlat
	style.bg_color = Color(1.0, 0.96, 0.89, 0.96)
	style.content_margin_left = 26
	style.content_margin_right = 26
	style.content_margin_top = 20
	style.content_margin_bottom = 22
	paper.add_theme_stylebox_override("panel", style)
	_page = VBoxContainer.new()
	_page.add_theme_constant_override("separation", 12)
	paper.add_child(_page)
	var heading := _label(title, 32, INK, true)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_page.add_child(heading)


func _action(container: Container, title: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size.y = 42
	button.add_theme_font_size_override("font_size", 18)
	button.pressed.connect(callback)
	container.add_child(button)
	return button


func _label(value: String, font_size: int, color: Color = INK, bold := false) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", font_size)
	if bold:
		label.add_theme_font_override("font", FONT)
	return label


func _texture(image: Texture2D, extent: Vector2) -> TextureRect:
	var picture := TextureRect.new()
	picture.texture = image
	picture.custom_minimum_size = extent
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return picture


func _show_skills() -> void:
	_setup_page("skills", "이번 모험의 스킬", Vector2(1024, 0))
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 16)
	_page.add_child(columns)
	var upgrades = _arena.get_node("UpgradeManager")
	var parent: CharacterBase = GameManager.parent
	var baby: CharacterBase = GameManager.baby
	var parent_key := "mom" if GameManager.parent_type == GameManager.ParentType.MOM else "dad"
	var baby_key := "daughter" if GameManager.baby_gender == GameManager.BabyGender.DAUGHTER else "son"
	_skill_column(columns, "부모", _portrait(parent_key, GameManager.parent_variant),
		upgrades.learned_skills(UpgradeData.Owner.PARENT, parent), "")
	_skill_column(columns, "아기", _portrait(baby_key, GameManager.baby_variant),
		upgrades.learned_skills(UpgradeData.Owner.BABY, baby), "")
	var dog := _arena.get_node("FrodoRescue") as FRODO
	var skills: Array[Dictionary] = []
	if dog.stage == FRODO.Stage.ALLY:
		skills = [
			{"title": "J · 짖어! 프로도", "detail": "가까운 적을 짧게 밀어내요. " + ("켜짐" if dog.skill == FRODO.Skill.BARK else "꺼짐"), "branch": 3, "tier": 0},
			{"title": "K · 물어! 프로도", "detail": "적 하나를 아기 공격력으로 물어요. " + ("켜짐" if dog.skill == FRODO.Skill.BITE else "꺼짐"), "branch": 1, "tier": 0},
			{"title": "L · 가져와! 프로도", "detail": "선물을 찾아와요. 재사용 %.0f초. " % maxf(8.0, dog.FETCH_COOLDOWN - dog.gear_fetch_reduction) + ("대기 %d초" % ceili(dog.fetch_remaining) if dog.fetch_remaining > 0.0 else "사용 가능"), "branch": 0, "tier": 0},
		]
	for item in dog.gear:
		skills.append({"title": item.title, "detail": item.detail, "branch": 3, "tier": 0})
	_skill_column(columns, "강아지", ART.art_texture("watercolor_paw"), skills, "프로도가 합류하면 스킬이 표시돼요.")
	_action(_page, "돌아가기", _show_menu).grab_focus()


func _portrait(role: String, variant: int) -> Texture2D:
	return PORTRAITS.texture(PORTRAITS.portrait_path(PORTRAITS.appearance_key(role, variant)))


func _skill_column(columns: HBoxContainer, title: String, portrait: Texture2D, skills: Array[Dictionary], empty: String) -> void:
	var frame := PanelContainer.new()
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var skin := StyleBoxFlat.new()
	skin.bg_color = Color(0.94, 0.84, 0.75, 0.34)
	skin.border_color = Color(0.66, 0.44, 0.38, 0.40)
	skin.set_border_width_all(1)
	skin.set_corner_radius_all(12)
	skin.content_margin_left = 11
	skin.content_margin_right = 11
	skin.content_margin_top = 8
	skin.content_margin_bottom = 7
	frame.add_theme_stylebox_override("panel", skin)
	columns.add_child(frame)
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.custom_minimum_size.x = 272
	stack.add_theme_constant_override("separation", 8)
	frame.add_child(stack)
	var header := HBoxContainer.new()
	header.add_child(_texture(portrait, Vector2(62, 62)))
	var heading := _label(title, 25, INK, true)
	heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(heading)
	stack.add_child(header)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 330
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.focus_mode = Control.FOCUS_ALL
	stack.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)
	if skills.is_empty():
		var message := _label(empty, 16, MUTED)
		message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(message)
	for item in skills:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 9)
		list.add_child(row)
		row.add_child(_texture(ART.art_texture(SKILL_ART[item.branch]), Vector2(30, 32)))
		var text := VBoxContainer.new()
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(text)
		var name := str(item.title)
		if item.tier > 0:
			name += " · %d" % item.tier
		var skill_title := _label(name, 17, INK, true)
		skill_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.add_child(skill_title)
		var detail := _label(item.detail, 15, MUTED)
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.add_child(detail)


func show_records() -> void:
	_setup_page("records", "나의 모험 기록", Vector2(800, 0))
	var ranked := SaveManager.ranked_runs()
	var top_score: int = ranked[0].score if not ranked.is_empty() else 0
	var best := _label("최고 점수 %d   ·   최장 생존 %s   ·   최고 Lv %d" % [
		top_score, _duration(SaveManager.best_time), SaveManager.best_level], 19, INK, true)
	best.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_page.add_child(best)
	var bar := HBoxContainer.new()
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_theme_constant_override("separation", 8)
	_page.add_child(bar)
	var sort_buttons := ["점수순", "생존순", "레벨순", "최근 시도"]
	for i in sort_buttons.size():
		var button := _action(bar, sort_buttons[i], _select_sort.bind(i))
		button.toggle_mode = true
		button.button_pressed = i == _sort
	var ordered := SaveManager.ranked_runs(METRICS[_sort])
	_record_line(_page, ["순위" if _sort < 3 else "순서", "시도", "점수", "생존 시간", "도달 레벨"], true)
	var scrolling := ScrollContainer.new()
	scrolling.custom_minimum_size.y = 260
	scrolling.focus_mode = Control.FOCUS_ALL
	scrolling.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_page.add_child(scrolling)
	var entries := VBoxContainer.new()
	entries.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scrolling.add_child(entries)
	for i in ordered.size():
		var entry := ordered[i]
		_record_line(entries, [str(i + 1), "%d회" % entry.attempt, str(entry.score),
			_duration(entry.total_time), "Lv %d" % entry.level], i == 0)
	if ordered.is_empty():
		entries.add_child(_label("끝난 판이 생기면 여기에 표시돼요.", 17, MUTED))
	if SaveManager.runs > ordered.size():
		_page.add_child(_label("이전 버전의 기록은 최고 기록에만 포함됩니다.", 15, MUTED))
	_page.add_child(_label("점수 = 생존 1초당 1점 + 처치당 10점 + 도달 레벨당 100점", 15, MUTED))
	if _arena:
		_action(_page, "돌아가기", _show_menu).grab_focus()
		return
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	_page.add_child(buttons)
	var close := _action(buttons, "닫기", _close)
	close.custom_minimum_size.x = 180
	if allow_reset:
		var reset := Button.new()
		reset.name = "ResetRecords"
		reset.set_script(RESET_RECORDS)
		reset.custom_minimum_size = Vector2(180, 42)
		reset.add_theme_font_size_override("font_size", 18)
		buttons.add_child(reset)
	close.grab_focus()


func _select_sort(index: int) -> void:
	_sort = index
	show_records()


func _record_line(list: VBoxContainer, values: Array[String], bold: bool) -> void:
	var row := HBoxContainer.new()
	list.add_child(row)
	for value in values:
		var cell := _label(value, 17, INK if bold else MUTED, bold)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.custom_minimum_size = Vector2(125, 32)
		row.add_child(cell)


static func _duration(seconds: float) -> String:
	var whole := floori(seconds)
	return "%02d:%02d" % [whole / 60, whole % 60]

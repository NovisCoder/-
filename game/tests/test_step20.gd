extends SceneTree
# 20단계 점검: 코지 선택 로비 (타이틀 → 로비 → 메인)
# - FHD·QHD·4K 에서 로비 요소가 화면 안에 겹치지 않고 들어오는지
# - 카드를 바꾸면 큰 초상화·이름이 즉시 바뀌고 GameManager 에 값이 넘어가는지
# - 키보드만으로 고르기(방향키·Enter)·Esc 뒤로·출발이 되는지, 화면 설정 창이 열리는지
const SaveGuard = preload("res://tests/test_save_guard.gd")

var fails := 0


func _initialize() -> void:
	SaveGuard.isolate(self, "step20")
	# 중간에 멈추면 끝없이 기다리지 않도록 안전 시간 (실시간 60초)
	create_timer(60.0, true, false, true).timeout.connect(func() -> void:
		check("시간 초과 (테스트가 끝나지 않음)", false)
		print("RESULT fails=", fails)
		quit(1))
	_run.call_deferred()


func check(name: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + name)
	if not ok:
		fails += 1


func key(code: Key) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.pressed = pressed
		Input.parse_input_event(e)


func frames(n: int) -> void:
	for i in n:
		await process_frame


func gm(): return root.get_node("GameManager")


func _run() -> void:
	await frames(8)  # 헤드리스에서는 처음 몇 프레임의 입력이 버려짐
	gm().parent_type = 0
	gm().baby_gender = 0
	change_scene_to_file("res://scenes/ui/title.tscn")
	await frames(3)
	check("타이틀 시작 버튼에 초점", current_scene.name == "Title" and current_scene.get_node("%StartButton").has_focus())
	key(KEY_ENTER)
	await frames(4)
	check("Enter → 로비 이전 오프닝", current_scene.name == "Title" and current_scene.has_node("OpeningStory"))
	current_scene.get_node("OpeningStory")._show_prompt()
	await frames(4)
	check("오프닝 이후 → 선택 로비", current_scene.name == "Lobby")
	var lobby: Control = current_scene

	# ---- 배치: FHD·QHD·4K ----
	var names := ["%ParentPortrait", "%BabyPortrait", "%ParentCard0", "%ParentCard1", "%BabyCard0", "%BabyCard1",
		"%BackButton", "%BeginButton", "%DisplaySettingsButton", "%GuideLabel", "ParentPanel", "BabyPanel"]
	for output in [Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(3840, 2160)]:
		root.size = output
		await frames(3)
		var bounds := lobby.get_viewport_rect()
		var inside := true
		for n in names:
			var c: Control = lobby.find_child(n.trim_prefix("%"), true, false) if not n.begins_with("%") else lobby.get_node(n)
			inside = inside and bounds.encloses(c.get_global_rect())
		var parent_panel: Control = lobby.find_child("ParentPanel", true, false)
		var baby_panel: Control = lobby.find_child("BabyPanel", true, false)
		var bar_top := (lobby.get_node("%BeginButton") as Control).get_global_rect().position.y
		var guide_rect := (lobby.get_node("%GuideLabel") as Control).get_global_rect()
		var apart := not parent_panel.get_global_rect().intersects(baby_panel.get_global_rect()) \
			and parent_panel.get_global_rect().end.y <= bar_top and baby_panel.get_global_rect().end.y <= bar_top \
			and not guide_rect.intersects((lobby.get_node("%BeginButton") as Control).get_global_rect())
		var one_line := true
		for card_name in ["%ParentCard0", "%ParentCard1", "%BabyCard0", "%BabyCard1"]:
			one_line = one_line and lobby.get_node(card_name).blurb_label.get_line_count() == 1
		check("로비 배치 %d×%d: 화면 안, 겹침 없음, 소개 한 줄" % [output.x, output.y], root.size == output and inside and apart and one_line)
	root.size = Vector2i(1280, 720)
	await frames(2)

	# ---- 기본 선택과 초점 ----
	check("출발 버튼에 초점", lobby.get_node("%BeginButton").has_focus())
	check("기본 선택: 아빠·아들 카드", lobby.get_node("%ParentCard0").button_pressed and lobby.get_node("%BabyCard0").button_pressed)
	check("동화풍 로비 전용 배경", lobby.get_node("Background").texture == load("res://assets/art/first/storybook_frame.jpg"))
	check("기본 초상화 텍스처 적용", lobby.get_node("%ParentPortrait").has_art() and lobby.get_node("%BabyPortrait").has_art())
	check("큰 초상화: 아빠·아들", lobby.get_node("%ParentPortrait").key == "dad" and lobby.get_node("%BabyPortrait").key == "son")

	# ---- 마우스·코드로 바꾸면 즉시 갱신 ----
	lobby.get_node("%ParentCard1").button_pressed = true
	check("엄마 선택 → 초상화·이름 즉시 갱신", lobby.get_node("%ParentPortrait").has_art() and lobby.get_node("%ParentPortrait").key == "mom" and lobby.get_node("%ParentName").text == "엄마")
	check("엄마 선택 → GameManager.parent_type = MOM", gm().parent_type == gm().ParentType.MOM)
	check("버튼 그룹: 아빠 카드 꺼짐", not lobby.get_node("%ParentCard0").button_pressed)

	# ---- 키보드만으로 고르기: 아기 딸 카드로 초점 이동 후 Enter ----
	var target: Button = lobby.get_node("%BabyCard1")
	var moved := false
	for i in 8:  # 위·오른쪽 방향키로 딸 카드까지 이동 (배치에 따라 경로가 달라도 됨)
		if target.has_focus():
			moved = true
			break
		var focused: Control = lobby.get_viewport().gui_get_focus_owner()
		key(KEY_UP if focused == lobby.get_node("%BeginButton") or focused == lobby.get_node("%DisplaySettingsButton") else KEY_RIGHT)
		await frames(2)
	moved = moved or target.has_focus()
	check("방향키로 딸 카드까지 초점 이동", moved)
	key(KEY_ENTER)
	await frames(2)
	check("Enter → 딸 선택, 초상화 즉시 갱신", target.button_pressed and lobby.get_node("%BabyPortrait").has_art() and lobby.get_node("%BabyPortrait").key == "daughter" and lobby.get_node("%BabyName").text == "딸")
	check("딸 선택 → GameManager.baby_gender = DAUGHTER", gm().baby_gender == gm().BabyGender.DAUGHTER)

	# ---- 화면 설정 창 ----
	var dialog = lobby.get_node("DisplaySettings")
	dialog.settings_path = "user://test_display_step20.cfg"
	lobby.get_node("%DisplaySettingsButton").pressed.emit()
	await frames(2)
	check("화면 설정 창 열림", dialog.visible)
	dialog.hide()
	await frames(2)
	check("화면 설정 닫으면 버튼으로 초점 복귀", lobby.get_node("%DisplaySettingsButton").has_focus())

	# ---- Esc → 타이틀, 다시 시작하면 선택 유지 ----
	key(KEY_ESCAPE)
	await frames(4)
	check("Esc → 타이틀", current_scene.name == "Title")
	current_scene.get_node("%StartButton").pressed.emit()
	current_scene.get_node("OpeningStory")._show_prompt()
	await frames(4)
	lobby = current_scene
	check("다시 연 로비: 엄마·딸 선택 유지", current_scene.name == "Lobby" and lobby.get_node("%ParentCard1").button_pressed
		and lobby.get_node("%BabyCard1").button_pressed and lobby.get_node("%ParentPortrait").key == "mom")

	# ---- 출발 → 메인, 선택이 게임에 적용 ----
	lobby.get_node("%BeginButton").pressed.emit()
	await frames(6)
	check("출발 → 메인 게임", current_scene.name == "Main")
	if current_scene.name == "Main":
		check("엄마·딸 색 적용", current_scene.get_node("World/Parent/Visual").color.is_equal_approx(Color(0.85, 0.45, 0.75))
			and current_scene.get_node("World/Baby/Visual").color.is_equal_approx(Color(1.0, 0.68, 0.55)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_display_step20.cfg"))
	print("RESULT fails=", fails)
	quit(1 if fails else 0)

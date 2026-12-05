extends CanvasLayer
## Pause-owned, six-beat story panel. Reuses the player's selected portraits.

signal finished

const Assets = preload("res://scenes/ui/lobby_assets.gd")
const PANEL_FONT := preload("res://assets/fonts/NanumGothic-Bold.ttf")
const BACKDROP := "res://assets/art/first/frodo_story.jpg"

var _beats: Array[Dictionary]
var _index := 0
var _open := false
var _gameplay: Node
var _previous_mode: Node.ProcessMode
var _speaker: Label
var _caption: RichTextLabel
var _next: Button
var _parent_picture: TextureRect
var _baby_picture: TextureRect
var _guest: TextureRect
var _clap_hands: Array[Panel] = []
var _clap_phase := 0.0
var _clapping := false
var _pointing := Line2D.new()
var _pointing_outline := Line2D.new()
var _chapter := "intro"
var _bark := AudioStreamPlayer.new()
var _coo := AudioStreamPlayer.new()


func begin(bark_clip: AudioStream, gameplay: Node, chapter := "intro", gift: Dictionary = {}) -> void:
	_chapter = chapter
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 12
	_bark.stream = bark_clip
	add_child(_bark)
	_coo.stream = _make_coo()
	_coo.volume_db = -12.0
	add_child(_coo)
	var parent_word := "아빠" if GameManager.parent_type == GameManager.ParentType.DAD else "엄마"
	_beats = [
		{"speaker": "어딘가에서", "text": "…멍!  멍!", "voice": 0, "sound": true},
		{"speaker": "아기", "text": "으… 아부?  [color=#9b5449]아기가 고개를 갸웃하고 이쪽저쪽을 살펴봐요.[/color]", "voice": 2},
		{"speaker": parent_word, "text": "왜 그래, 아가야? 어디서 무슨 소리가 들려?", "voice": 1},
		{"speaker": "어딘가에서", "text": "멍!  멍멍…  [color=#9b5449]이번에는 부모에게도 작은 짖음이 들려요.[/color]", "voice": 0, "sound": true},
		{"speaker": parent_word, "text": "강아지가 도움이 필요한가 봐. 아가야, 같이 가서 구해 줄까?", "voice": 1},
		{"speaker": "아기", "text": "아우! 아아!  [color=#9b5449]아기가 활짝 웃으며 짖는 소리가 들린 쪽을 가리켜요.[/color]", "voice": 2},
	]
	match _chapter:
		"found":
			_beats = [
				{"speaker": "아기", "text": "아! 저어! [color=#9b5449]아기가 손가락으로 저 앞을 가리켜요.[/color]", "voice": 2},
				{"speaker": parent_word, "text": "저기 있구나! 어서 가서 우리 강아지를 구해주자, 아가야!", "voice": 1},
				{"speaker": "수족구 바이러스", "text": "히히… 여기까지 찾아왔다고? [color=#9b5449]보스가 음흉한 미소를 지어요.[/color]", "voice": 3, "art": "hfmd_grin"},
				{"speaker": "강아지", "text": "끼잉… [color=#9b5449]강아지가 눈썹과 꼬리를 축 늘어뜨리고 도움을 구하듯 바라봐요.[/color]", "voice": 3, "art": "frodo_waiting"},
			]
		"reunion":
			_beats = [
				{"speaker": parent_word, "text": "강아지야! 어서 이리 와. 우리랑 같이 가자!", "voice": 1},
				{"speaker": "아기", "text": "아우! 우아! [color=#9b5449]아기가 활짝 웃고 두 손을 뻗어 강아지를 반겨요.[/color]", "voice": 2},
				{"speaker": parent_word, "text": "그럼 앞으로 우리 강아지를 뭐라고 불러 줄까? 음… 프로도? 프로도가 좋겠다!", "voice": 1},
				{"speaker": "아기", "text": "아우! 아아! [color=#9b5449]아기가 빵긋 웃으며 손뼉을 짝짝 쳐요.[/color]", "voice": 2, "clap": true},
				{"speaker": "강아지", "text": "왈! 왈왈! [color=#9b5449]강아지가 활짝 웃으며 꼬리를 흔들어요.[/color]", "voice": 3, "sound": true, "art": "frodo_happy"},
				{"speaker": "이야기", "text": "그렇게 강아지는 ‘프로도’라는 이름을 얻게 되었어요.", "voice": 3, "art": "frodo_happy"},
			]
		"skills":
			_beats = [
				{"speaker": "프로도가 가족이 되었어요!", "text": "[b]J 짖어! 프로도[/b]  가까운 적을 살짝 밀어요.\n[b]K 물어! 프로도[/b]  적 한 마리를 물어요. J와 K는 하나만 켤 수 있어요.\n[b]L 가져와! 프로도[/b]  선물을 찾으러 가요. 20초마다 다시 사용할 수 있어요.", "voice": 3, "art": "frodo_happy"},
			]
	if _chapter == "gift":
		_beats = [{"speaker": "프로도의 선물", "text": "", "voice": 0}]
		_build_gift(gift)
	else:
		_build()
	_gameplay = gameplay
	_previous_mode = gameplay.process_mode
	_gameplay.process_mode = Node.PROCESS_MODE_DISABLED
	_open = true
	get_tree().paused = true
	if _chapter == "gift":
		return
	_show_beat()


func _build_gift(gift: Dictionary) -> void:
	var overlay := ColorRect.new()
	overlay.color = Color(0.13, 0.08, 0.12, 0.64)
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(515, 0)
	card.theme = preload("res://assets/ui_theme.tres")
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1.0, 0.96, 0.90, 0.88)
	style.border_color = Color("#b98369")
	style.set_border_width_all(4)
	style.set_corner_radius_all(18)
	style.content_margin_top = 22
	style.content_margin_bottom = 20
	style.content_margin_left = 26
	style.content_margin_right = 26
	card.add_theme_stylebox_override("panel", style)
	center.add_child(card)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 12)
	card.add_child(stack)
	_gift_label(stack, "프로도의 선물", 30, Color("#883e35"))
	var pic := TextureRect.new()
	var textures := preload("res://assets/art/game_art.gd")
	pic.texture = textures.art_texture(gift.get("art", "frodo_ui_2"))
	if not pic.texture:
		pic.texture = textures.art_texture("frodo_ui_2")
	pic.custom_minimum_size = Vector2(172, 156)
	pic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	stack.add_child(pic)
	_gift_label(stack, gift.get("name", ""), 27, Color("#4d3030"))
	_gift_label(stack, gift.get("effect", ""), 20, Color("#67433a"))
	_next = Button.new()
	_next.text = "확인   ·   Enter / Space"
	_next.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_next.pressed.connect(_advance)
	stack.add_child(_next)
	_next.grab_focus()


func _gift_label(stack: VBoxContainer, message: String, size: int, color: Color) -> void:
	var label := Label.new()
	label.text = message
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", PANEL_FONT)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	stack.add_child(label)


func _build() -> void:
	var canvas := Control.new()
	add_child(canvas)
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.theme = preload("res://assets/ui_theme.tres")
	var sky := ColorRect.new()
	sky.color = Color("#594047")
	canvas.add_child(sky)
	sky.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var art := TextureRect.new()
	art.texture = Assets.texture(BACKDROP)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	canvas.add_child(art)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var parent_role := "dad" if GameManager.parent_type == GameManager.ParentType.DAD else "mom"
	var baby_role := "son" if GameManager.baby_gender == GameManager.BabyGender.SON else "daughter"
	_parent_picture = _portrait(canvas, Assets.appearance_key(parent_role, GameManager.parent_variant), 0.07, 0.48)
	_baby_picture = _portrait(canvas, Assets.appearance_key(baby_role, GameManager.baby_variant), 0.54, 0.93)

	for line in [_pointing_outline, _pointing]:
		line.begin_cap_mode = Line2D.LINE_CAP_ROUND
		line.end_cap_mode = Line2D.LINE_CAP_ROUND
		line.joint_mode = Line2D.LINE_JOINT_ROUND
		line.antialiased = true
		_baby_picture.add_child(line)
		line.hide()
	_baby_picture.resized.connect(_position_pointing)
	for i in range(2):
		var hand := Panel.new()
		hand.size = Vector2(31, 24)
		hand.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var paint := StyleBoxFlat.new()
		paint.bg_color = [Color("#f3bc94"), Color("#955d47"), Color("#f4c5a5"), Color("#c98e64")][clampi(GameManager.baby_variant, 0, 3)]
		paint.border_color = paint.bg_color.darkened(0.32)
		paint.set_border_width_all(2)
		paint.set_corner_radius_all(11)
		hand.add_theme_stylebox_override("panel", paint)
		_baby_picture.add_child(hand)
		hand.hide()
		_clap_hands.append(hand)
	_guest = _portrait(canvas, "", 0.43, 0.90)
	_guest.hide()
	var panel := PanelContainer.new()
	var parchment := StyleBoxTexture.new()
	parchment.texture = preload("res://assets/art/first/watercolor_action_ribbon.png")
	parchment.modulate_color = Color(1.0, 0.98, 0.94, 0.96)
	parchment.content_margin_left = 72
	parchment.content_margin_right = 72
	parchment.content_margin_top = 26
	parchment.content_margin_bottom = 23
	panel.add_theme_stylebox_override("panel", parchment)
	canvas.add_child(panel)
	panel.set_anchor(SIDE_LEFT, 0.085, true)
	panel.set_anchor(SIDE_RIGHT, 0.915, true)
	panel.set_anchor(SIDE_TOP, 0.73, true)
	panel.set_anchor(SIDE_BOTTOM, 0.965, true)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 9)
	panel.add_child(column)
	_speaker = Label.new()
	_speaker.add_theme_font_override("font", PANEL_FONT)
	_speaker.add_theme_color_override("font_color", Color("#8e4536"))
	_speaker.add_theme_font_size_override("font_size", 24)
	column.add_child(_speaker)
	_caption = RichTextLabel.new()
	_caption.bbcode_enabled = true
	_caption.fit_content = true
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_caption.scroll_active = false
	_caption.add_theme_color_override("default_color", Color("#473035"))
	_caption.add_theme_font_size_override("normal_font_size", 23)
	column.add_child(_caption)
	_next = Button.new()
	_next.size_flags_horizontal = Control.SIZE_SHRINK_END
	_next.pressed.connect(_advance)
	column.add_child(_next)
	_next.grab_focus()


func _portrait(canvas: Control, key: String, left: float, right: float) -> TextureRect:
	var portrait := TextureRect.new()
	portrait.texture = Assets.texture(Assets.portrait_path(key))
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(portrait)
	portrait.set_anchor(SIDE_LEFT, left, true)
	portrait.set_anchor(SIDE_RIGHT, right, true)
	portrait.set_anchor(SIDE_TOP, 0.09, true)
	portrait.set_anchor(SIDE_BOTTOM, 0.80, true)
	return portrait


func _show_beat() -> void:
	var beat := _beats[_index]
	_speaker.text = beat["speaker"]
	_caption.text = beat["text"]
	var voice: int = beat["voice"]
	var art_key: String = beat.get("art", "")
	_guest.visible = not art_key.is_empty()
	_baby_picture.visible = art_key.is_empty()
	_clapping = beat.get("clap", false)
	_clap_phase = 0.0
	for hand in _clap_hands:
		hand.visible = _clapping
	if _clapping:
		_move_clap_hands(0.0)
	var pointing := _chapter == "found" and _index == 0
	_pointing.visible = pointing
	_pointing_outline.visible = pointing
	if pointing:
		_position_pointing()
	if _guest.visible:
		var art := preload("res://assets/art/game_art.gd")
		_guest.texture = art.art_texture(art_key)
		if not _guest.texture:
			_guest.texture = art.art_texture("hfmd_boss" if art_key == "hfmd_grin" else "frodo")
	_parent_picture.modulate = Color.WHITE if voice == 1 else Color(0.78, 0.71, 0.73, 1.0)
	_baby_picture.modulate = Color.WHITE if voice == 2 else Color(0.78, 0.71, 0.73, 1.0)
	_baby_picture.offset_top = -10.0 if voice == 2 else 0.0
	if beat.get("sound", false):
		_bark.play()
	elif voice == 2:
		_coo.pitch_scale = 1.2 if _index == _beats.size() - 1 else 0.92
		_coo.play()
	_next.text = ({"intro": "찾으러 가기", "found": "구출하기", "reunion": "프로도와 함께", "skills": "게임 계속"}.get(_chapter, "계속") if _index == _beats.size() - 1 else "다음") + "   ·   Enter / Space"


func _position_pointing() -> void:
	var extent := minf(_baby_picture.size.x, _baby_picture.size.y)
	var center := _baby_picture.size * 0.5
	var shoulder := center + Vector2(-0.12, 0.14) * extent
	var elbow := shoulder + Vector2(-0.085, 0.025) * extent
	var hand := elbow + Vector2(-0.12, -0.05) * extent
	var finger := hand + Vector2(-0.057, -0.008) * extent
	var points := PackedVector2Array([shoulder, elbow, hand, finger])
	var shades := [Color("#f3bc94"), Color("#955d47"), Color("#f4c5a5"), Color("#c98e64")]
	var tone: Color = shades[clampi(GameManager.baby_variant, 0, 3)]
	_pointing_outline.width = extent * 0.049
	_pointing_outline.default_color = tone.darkened(0.34)
	_pointing_outline.points = points
	_pointing.width = extent * 0.037
	_pointing.default_color = tone
	_pointing.points = points


func _move_clap_hands(delta: float) -> void:
	_clap_phase += delta * 12.0
	var center := _baby_picture.size * Vector2(0.50, 0.66)
	var separation := 16.0 + absf(sin(_clap_phase)) * 31.0
	for i in range(2):
		var hand := _clap_hands[i]
		var side := -1.0 if i == 0 else 1.0
		hand.position = center + Vector2(separation * side, -absf(sin(_clap_phase)) * 7.0) - hand.size * 0.5
		hand.rotation = side * -0.24


func _process(delta: float) -> void:
	if _clapping:
		_move_clap_hands(delta)
	if _open and not get_tree().paused:
		get_tree().paused = true


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not _open or not key:
		return
	get_viewport().set_input_as_handled()
	if key.pressed and not key.echo and (
		key.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]
		or key.physical_keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]
	):
		_advance()


func _advance() -> void:
	if not _open:
		return
	_index += 1
	if _index < _beats.size():
		_show_beat()
		return
	_open = false
	_next.disabled = true
	if is_instance_valid(_gameplay):
		_gameplay.process_mode = _previous_mode
	get_tree().paused = false
	finished.emit()
	queue_free()

func _make_coo() -> AudioStreamWAV:
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate = 16000
	var data := PackedByteArray()
	data.resize(7600 * 2)
	for i in range(7600):
		var t := float(i) / 16000.0
		var syllable := fmod(t, 0.24)
		var envelope := pow(sin(PI * clampf(syllable / 0.24, 0.0, 1.0)), 2.0)
		var phase := TAU * (325.0 * t + 38.0 * t * t)
		var sample := (sin(phase) * 0.72 + sin(phase * 2.0) * 0.18 + sin(phase * 3.0) * 0.10)
		data.encode_s16(i * 2, int(sample * envelope * 10600.0))
	clip.data = data
	return clip

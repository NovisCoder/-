extends Node
## 게임 전체의 소리를 맡는 자동 로드(Audio)입니다.
## - 배경음악(BGM): 장면에 맞춰 부드럽게 바꿉니다 (타이틀·플레이·보스·아기 혼자·오프닝).
## - 효과음(SFX): play("이름") 으로 재생합니다. 같은 소리가 한 프레임에 몰리면 걸러 냅니다.
## - 목소리(Voice): 나레이션·대사. 목소리가 나오는 동안 배경음악을 살짝 줄입니다.
## 소리는 게임 동작에 영향을 주지 않습니다. 음 높이 흔들림도 고정 시드 난수만 씁니다 (시드 재현성).
## 에셋 출처: assets/audio/audio_sources.json (힉스필드 생성)

const SETTINGS_PATH := "user://audio.cfg"
const BUSES := ["Music", "Sfx", "Voice"]
## 기본 볼륨(0~1). 설정 화면에서 바꾸면 SETTINGS_PATH 에 저장합니다.
const DEFAULT_VOLUME := {"Music": 0.7, "Sfx": 0.8, "Voice": 0.9}
const MUSIC := {
	"title": "res://assets/audio/bgm/bgm_title.mp3",
	"play": "res://assets/audio/bgm/bgm_play.mp3",
	"boss": "res://assets/audio/bgm/bgm_boss.mp3",
	"baby_alone": "res://assets/audio/bgm/bgm_baby_alone.mp3",
	"opening": "res://assets/audio/bgm/bgm_opening.mp3",
}
## 효과음별 기본 음량(dB)과 같은 소리를 다시 낼 수 있는 최소 간격(프레임)
const SFX_MIX := {
	"hit_soft": [-14.0, 4], "enemy_pop": [-12.0, 4], "gem_pickup": [-16.0, 3],
	"hit_crit": [-6.0, 6], "ui_hover": [-12.0, 3], "ui_rattle": [-17.0, 4], "ui_confirm": [-6.0, 4], "ui_back": [-7.0, 4],
	"page_turn": [-10.0, 6], "parent_hurt": [-6.0, 8], "baby_hurt": [-6.0, 8],
	"gold": [-10.0, 10], "level_up": [-6.0, 10], "swap": [-6.0, 10],
}
## 무기 소리는 쏠 때마다 나므로 기본은 작게, 같은 무기는 일정 간격으로만
const WEAPON_DB := -15.0
const WEAPON_GAP := 7
## 무기 단계: 레벨 → 소리 번호. p_shot 은 3단계, 나머지는 2단계 소리가 있습니다.
const WEAPON_TIERS := {"p_shot": [1, 1, 2, 2, 3], "p_orbit": [1, 1, 1, 1, 1]}
const MUSIC_FADE := 1.2
const DUCK_DB := -7.0

var volume := DEFAULT_VOLUME.duplicate()
var music_key := ""

var _music_a := AudioStreamPlayer.new()
var _music_b := AudioStreamPlayer.new()
var _music_now: AudioStreamPlayer
var _music_fade: Tween
var _voice := AudioStreamPlayer.new()
var _sfx_pool: Array[AudioStreamPlayer] = []
var _sfx_next := 0
var _last_frame := {}
var _cache := {}
var _rng := RandomNumberGenerator.new()
var _nav_frame := -100
var _duck := 0.0
var _volume_dirty := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.seed = 20261205
	for bus_name in BUSES:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			var index := AudioServer.bus_count - 1
			AudioServer.set_bus_name(index, bus_name)
			AudioServer.set_bus_send(index, "Master")
	for player in [_music_a, _music_b]:
		player.bus = "Music"
		player.volume_db = -80.0
		add_child(player)
	_music_now = _music_a
	_voice.bus = "Voice"
	add_child(_voice)
	for i in 12:
		var player := AudioStreamPlayer.new()
		player.bus = "Sfx"
		add_child(player)
		_sfx_pool.append(player)
	load_volume()
	get_tree().node_added.connect(_on_node_added)
	get_tree().scene_changed.connect(_on_scene_changed)
	GameManager.parent_fallen.connect(_on_parent_fallen)
	GameManager.state_changed.connect(_on_state_changed)


func _process(delta: float) -> void:
	# 목소리가 나오는 동안 배경음악을 줄였다가 끝나면 천천히 되돌림
	var target := DUCK_DB if _voice.playing else 0.0
	_duck = move_toward(_duck, target, delta * 14.0)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), _linear_db("Music") + _duck)


func _input(event: InputEvent) -> void:
	# 키보드·패드로 메뉴를 옮겨 다닐 때만 초점 이동 소리를 냄 (코드가 초점을 줄 때는 조용히)
	if event.is_pressed() and not event.is_echo():
		for action in ["ui_up", "ui_down", "ui_left", "ui_right", "ui_focus_next", "ui_focus_prev"]:
			if event.is_action(action):
				_nav_frame = Engine.get_process_frames()
				return


# ---------------------------------------------------------------- 배경음악

## key: MUSIC 의 이름. 빈 문자열이면 음악을 멈춥니다.
func music(key: String, fade := MUSIC_FADE) -> void:
	if key == music_key:
		return
	music_key = key
	var old := _music_now
	var fresh := _music_b if old == _music_a else _music_a
	if is_instance_valid(_music_fade):
		_music_fade.kill()
	_music_fade = create_tween().set_parallel(true)
	_music_fade.tween_property(old, "volume_db", -80.0, fade)
	var stream := _stream(MUSIC.get(key, "")) as AudioStreamMP3
	if stream != null:
		stream.loop = true
		fresh.stream = stream
		fresh.volume_db = -30.0
		fresh.play()
		_music_now = fresh
		_music_fade.tween_property(fresh, "volume_db", 0.0, fade)
	_music_fade.chain().tween_callback(old.stop)


func _on_scene_changed() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	match scene.name:
		"Title", "Lobby":
			music("title")
		"Main":
			music("play")
		"Result":
			music("")
			play("result")


func _on_parent_fallen() -> void:
	play("parent_down")
	music("baby_alone", 2.5)


func _on_state_changed(new_state) -> void:
	if new_state == GameManager.State.GAME_OVER:
		music("", 0.6)
		play("game_over")


# ---------------------------------------------------------------- 효과음

## name: assets/audio/sfx/<name>.mp3. 반환값은 실제로 재생했는지 여부.
func play(sound: String, volume_db := 0.0, pitch_jitter := 0.0) -> bool:
	var mix: Array = SFX_MIX.get(sound, [-4.0, 2])
	if not _ready_again(sound, mix[1]):
		return false
	var stream := _stream("res://assets/audio/sfx/%s.mp3" % sound)
	if stream == null:
		return false
	var player := _sfx_pool[_sfx_next]
	_sfx_next = (_sfx_next + 1) % _sfx_pool.size()
	player.stream = stream
	player.volume_db = mix[0] + volume_db
	player.pitch_scale = 1.0 + (_rng.randf_range(-pitch_jitter, pitch_jitter) if pitch_jitter > 0.0 else 0.0)
	player.play()
	return true


## 무기를 쏠 때. 레벨이 오르면 더 크고 화려한 단계의 소리로 바뀝니다.
func weapon(id: String, level: int) -> void:
	if not _ready_again("weapon:" + id, WEAPON_GAP):
		return
	var sound := weapon_sound(id, level)
	_last_frame.erase(sound)
	play(sound, WEAPON_DB + 1.5 * (weapon_tier(id, level) - 1), 0.05)


static func weapon_tier(id: String, level: int) -> int:
	var tiers: Array = WEAPON_TIERS.get(id, [1, 1, 1, 2, 2])
	return tiers[clampi(level - 1, 0, tiers.size() - 1)]


static func weapon_sound(id: String, level: int) -> String:
	return "w_%s_%d" % [id, weapon_tier(id, level)]


## 적이 맞았을 때. 보스는 조금 더 묵직하게.
func enemy_hit(is_boss := false) -> void:
	play("hit_soft", 3.0 if is_boss else 0.0, 0.08)


## 치명타 피해 연출용 연결점. (치명타 규칙은 아직 게임에 없음 → GDD 검토 후 연결)
func critical_hit() -> void:
	play("hit_crit", 0.0, 0.04)


func _ready_again(key: String, gap_frames: int) -> bool:
	var frame := Engine.get_process_frames()
	if frame - int(_last_frame.get(key, -1000)) < gap_frames:
		return false
	_last_frame[key] = frame
	return true


# ---------------------------------------------------------------- 목소리

## 목소리 하나를 재생합니다 (앞 목소리는 끊음). 길이(초)를 돌려줍니다. 없으면 0.
func voice(path: String) -> float:
	_voice.stop()
	_voice.stream_paused = false
	if path.is_empty():
		return 0.0
	var stream := _stream(path)
	if stream == null:
		return 0.0
	_voice.stream = stream
	_voice.play()
	return stream.get_length()


func stop_voice() -> void:
	_voice.stop()


func pause_voice(paused: bool) -> void:
	_voice.stream_paused = paused


func is_voice_playing() -> bool:
	return _voice.playing


# ---------------------------------------------------------------- 메뉴 버튼

func _on_node_added(node: Node) -> void:
	var button := node as BaseButton
	if button == null:
		return
	button.mouse_entered.connect(_on_button_hover.bind(button))
	button.focus_entered.connect(_on_button_focus.bind(button))
	button.pressed.connect(_on_button_pressed.bind(button))


func _on_button_hover(button: BaseButton) -> void:
	if not button.disabled:
		play("ui_rattle", 0.0, 0.08)  # 메뉴 이동: 짧고 작은 딸랑이 소리


func _on_button_focus(_button: BaseButton) -> void:
	if Engine.get_process_frames() - _nav_frame <= 2:
		play("ui_rattle", 0.0, 0.08)  # 메뉴 이동: 짧고 작은 딸랑이 소리


func _on_button_pressed(button: BaseButton) -> void:
	var label := (button as Button).text if button is Button else ""
	if label.contains("Enter / Space"):
		return  # 대화 넘기기 버튼: 대화 창이 페이지 넘김 소리를 직접 냄 (키보드와 같은 소리)
	if label.begins_with("닫기") or label.contains("돌아가") or label.begins_with("타이틀"):
		play("ui_back")
	else:
		play("ui_confirm")


# ---------------------------------------------------------------- 볼륨

func set_volume(bus_name: String, value: float, remember := true) -> void:
	_volume_dirty = _volume_dirty or remember
	volume[bus_name] = clampf(value, 0.0, 1.0)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(bus_name), _linear_db(bus_name))


func load_volume() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) == OK:
		for bus_name in BUSES:
			volume[bus_name] = clampf(float(config.get_value("volume", bus_name, DEFAULT_VOLUME[bus_name])), 0.0, 1.0)
	for bus_name in BUSES:
		set_volume(bus_name, volume[bus_name], false)


## 바뀐 것이 있을 때만 파일에 씁니다.
func save_volume() -> void:
	if not _volume_dirty:
		return
	_volume_dirty = false
	var config := ConfigFile.new()
	for bus_name in BUSES:
		config.set_value("volume", bus_name, volume[bus_name])
	if config.save(SETTINGS_PATH) != OK:
		push_warning("소리 설정을 저장하지 못했습니다.")


func _linear_db(bus_name: String) -> float:
	var value: float = volume.get(bus_name, 1.0)
	return -80.0 if value <= 0.001 else linear_to_db(value)


func _stream(path: String) -> AudioStream:
	if not _cache.has(path):
		_cache[path] = load(path) if ResourceLoader.exists(path) else null
	return _cache[path]

extends SceneTree
## 사운드 점검: 모든 대사에 목소리(또는 옹알이·짖음)가 있는지, 오프닝 나레이션 길이,
## 무기 단계별 소리 파일, 효과음 간격 제한, 장면별 배경음악 전환.

const SaveGuard := preload("res://tests/test_save_guard.gd")
const BOSS_STORY := preload("res://scenes/ui/boss_story.gd")
const VOICES := preload("res://scenes/ui/voice_bank.gd")
## 자동 로드(Audio·GameManager)를 쓰는 스크립트는 실행 중에 불러옴 (preload 는 자동 로드 등록 전에 컴파일됨)
var STORY: GDScript
var OPENING: GDScript
var failures := 0


func _initialize() -> void:
	SaveGuard.isolate(self, "step26")
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	failures += int(not ok)


func run() -> void:
	STORY = load("res://scenes/ui/frodo_intro.gd")
	OPENING = load("res://scenes/ui/opening_story.gd")
	var audio := root.get_node("Audio")
	var game := root.get_node("GameManager")

	check(VOICES.spoken("아! 저어! [color=#9b5449]아기가 가리켜요.[/color]") == "아! 저어!", "지문(color)을 지운 말한 부분만 남김")

	# 보스 대화: 다섯 보스 × 경고·만남 × 아빠·엄마
	var missing: Array[String] = []
	for art_key in BOSS_STORY.SCENES:
		for phase in ["warning", "encounter"]:
			for is_dad in [true, false]:
				for beat in BOSS_STORY.make_beats(art_key, "보스", "아빠" if is_dad else "엄마", phase):
					var path := VOICES.path_for(beat, is_dad)
					if path.is_empty() or not ResourceLoader.exists(path):
						missing.append("%s/%s: %s" % [art_key, phase, beat.text])
	check(missing.is_empty(), "보스 대화 30줄 모두 소리 있음 %s" % str(missing))

	# 프로도 이야기 장면 (intro·found·reunion), 아빠·엄마 모두
	missing.clear()
	var holder := Node.new()
	root.add_child(holder)
	for parent_type in [game.ParentType.DAD, game.ParentType.MOM]:
		game.parent_type = parent_type
		for chapter in ["intro", "found", "reunion"]:
			var story: CanvasLayer = STORY.new()
			holder.add_child(story)
			story.begin(null, holder, chapter)
			for beat in story._beats:
				if beat.get("silent", false):
					continue
				var path := VOICES.path_for(beat, parent_type == game.ParentType.DAD)
				if path.is_empty() or not ResourceLoader.exists(path):
					missing.append("%s: %s" % [chapter, beat.text])
			for i in story._beats.size():
				story._advance()
	paused = false
	check(missing.is_empty(), "프로도 이야기 대사 모두 소리 있음 %s" % str(missing))
	game.parent_type = game.ParentType.DAD
	check(VOICES.path_for({"text": "왜 그래, 아가야? 어디서 무슨 소리가 들려?"}, true).ends_with("dad_intro_1.mp3")
		and VOICES.path_for({"text": "왜 그래, 아가야? 어디서 무슨 소리가 들려?"}, false).ends_with("mom_intro_1.mp3"),
		"부모 대사는 아빠·엄마 목소리를 따로 고름")

	# 오프닝: 장면마다 나레이션, 장면 길이는 목소리보다 김
	var opening_ok := true
	for i in OPENING.SHOTS.size():
		opening_ok = opening_ok and ResourceLoader.exists(VOICES.opening_path(i))
	check(opening_ok, "오프닝 12장면 나레이션 파일 있음")
	var scene_host := Node.new()
	root.add_child(scene_host)
	var opening: CanvasLayer = OPENING.new()
	root.add_child(opening)
	opening.begin(scene_host)
	var voice_length: float = load(VOICES.opening_path(1)).get_length()
	opening._next_shot()
	check(opening._duration >= voice_length + 0.9, "오프닝 장면 길이(%.1f초)가 나레이션(%.1f초)보다 김" % [opening._duration, voice_length])
	check(audio.is_voice_playing() or DisplayServer.get_name() == "headless", "오프닝 나레이션 재생")
	check(audio.music_key == "opening", "오프닝 배경음악")
	opening._on_focus_changed(false)
	check(audio._voice.stream_paused, "다른 창으로 이동하면 나레이션 정지")
	opening._on_focus_changed(true)
	check(not audio._voice.stream_paused, "다시 돌아오면 나레이션 재개")
	opening._toggle_reading_pause()
	opening._next_shot()
	opening._on_focus_changed(true)
	check(audio._voice.stream_paused, "일시정지 중 장면을 넘겨도 나레이션 정지 유지")
	opening._toggle_reading_pause()
	opening._show_prompt()
	opening._finish()
	check(audio.music_key == "play" and not audio.is_voice_playing(), "오프닝이 끝나면 나레이션을 멈추고 플레이 음악")
	paused = false

	# 무기: 모든 무기 × 모든 레벨에 소리 파일
	missing.clear()
	var tiers := {}
	for file in DirAccess.get_files_at("res://data/weapons"):
		if not file.ends_with(".tres"):
			continue
		var data := load("res://data/weapons/" + file) as WeaponData
		for level in range(1, data.max_level() + 1):
			var sound: String = audio.weapon_sound(data.id, level)
			if not ResourceLoader.exists("res://assets/audio/sfx/%s.mp3" % sound):
				missing.append(sound)
		tiers[data.id] = [audio.weapon_tier(data.id, 1), audio.weapon_tier(data.id, data.max_level())]
	check(missing.is_empty() and tiers.size() == 8, "무기 8종 모든 레벨에 소리 파일 %s" % str(missing))
	check(tiers["p_shot"] == [1, 3] and tiers["b_cry"] == [1, 2], "레벨이 오르면 더 강한 단계의 소리 (%s)" % str(tiers))

	# 효과음: 한 프레임에 몰리면 한 번만
	await process_frame
	check(audio.play("hit_soft") and not audio.play("hit_soft"), "같은 효과음은 같은 프레임에 한 번만")
	for i in 6:
		await process_frame
	check(audio.play("hit_soft"), "간격이 지나면 다시 재생")
	check(not audio.play("no_such_sound"), "없는 효과음은 조용히 무시")

	# 장면별 배경음악
	change_scene_to_file("res://scenes/ui/title.tscn")
	await scene_changed
	check(audio.music_key == "title", "타이틀 음악")
	check(current_scene.get_node("DisplaySettings").find_child("VolumeMusic", true, false) != null, "설정 창에 소리 크기 조절")
	audio.music("boss")
	check(audio.music_key == "boss", "보스 음악으로 전환")
	change_scene_to_file("res://scenes/main/main.tscn")
	await scene_changed
	for actor in [game.parent, game.baby]:
		var id := "b_shot" if actor == game.baby else "p_shot"
		actor.shot_level = 5
		var before: int = audio._sfx_next
		actor._fire_at(game.baby if actor == game.parent else game.parent)
		check(audio._sfx_next == (before + 1) % audio._sfx_pool.size()
			and audio._sfx_pool[before].stream.resource_path.ends_with(audio.weapon_sound(id, 5) + ".mp3"),
			"%s 다중 발사 시 강화 효과음 한 번" % id)

	holder.queue_free()
	scene_host.queue_free()
	print("RESULT fails=", failures)
	quit()

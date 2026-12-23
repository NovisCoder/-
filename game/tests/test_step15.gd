extends SceneTree
# 실제 저장 파일 보호: _initialize 첫 줄에서 테스트 전용 저장 경로로 바꿈 (test_save_guard.gd)
const SaveGuard = preload("res://tests/test_save_guard.gd")
const REFERENCE_TIMER_SECONDS := 10.0
# 12단계 점검: 전환 연출 (슬로모션 + 붉은 테두리 + 카메라 확대·흔들림 + 흰 번쩍임)
#  A: 정상 전환 흐름과 시간
#  B: 연출 도중 새 판 시작 → 속도 원래대로, 이전 연출은 무시

var frame := 0
var fails := 0
var main: Node
var phase := "A_start"
var t0 := 0
var transition_seconds := -1.0
var saw := {}
var warmup_frames := 0

func _process(_delta: float) -> bool:
	# 첫 로딩 직후 여러 물리 틱이 한 화면 프레임에 몰릴 수 있습니다.
	# 연출 타이머를 시작하기 전에 실제 화면 갱신을 기다립니다.
	if phase == "A_start" and main.is_node_ready():
		warmup_frames += 1
	return false

func _initialize() -> void:
	SaveGuard.isolate(self, "step15")
	new_run()

func new_run() -> void:
	if main:
		main.queue_free()
	main = (load("res://scenes/main/main.tscn") as PackedScene).instantiate()
	main.result_delay = 9999.0
	# Check animation timing independently of arena texture loading (covered in step21).
	main.get_node("Ground").use_draft_art = false
	root.add_child.call_deferred(main)
	set_deferred("current_scene", main)

func gm(): return root.get_node("GameManager")
func p(): return main.get_node("World/Parent")
func b(): return main.get_node("World/Baby")
func fx(): return main.get_node("TransitionEffect")
func cam(): return main.get_node("CameraController")
func vig() -> float: return fx().get_node("%Vignette").material.get_shader_parameter("strength")
func now() -> int: return Time.get_ticks_msec()

func check(name: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + name)
	if not ok: fails += 1

func _physics_process(_delta: float) -> bool:
	if not main.is_node_ready():
		return false
	frame += 1
	if main and main.is_inside_tree() and main.has_node("GriefPopup"):
		main.get_node("GriefPopup").enabled = false  # 슬픔 알림은 test_step14
	match phase:
		"A_start":
			if frame < 5 or warmup_frames < 3: return false
			main.get_node("EnemySpawner").enabled = false
			check("시작: 속도 1, 테두리 0, 확대 1", Engine.time_scale == 1.0 and vig() == 0.0 and cam().zoom == Vector2.ONE)
			phase = "A_slow"
			# Use an independent timer on the same unscaled idle clock as the transition.
			var reference_timer := create_timer(REFERENCE_TIMER_SECONDS, true, false, true)
			gm().state_changed.connect(func(_state: int) -> void:
				if gm().get_state_name() == "BABY_ACTIVE":
					transition_seconds = REFERENCE_TIMER_SECONDS - reference_timer.time_left
			, CONNECT_ONE_SHOT)
			p().debug_knock_down()
		"A_slow":
			if gm().get_state_name() == "PARENT_ACTIVE":
				saw.slow = saw.get("slow", false) or Engine.time_scale == 0.25
				saw.transitioning = saw.get("transitioning", false) or gm().is_transitioning
				saw.max_vig = maxf(saw.get("max_vig", 0.0), vig())
				saw.max_zoom = maxf(saw.get("max_zoom", 1.0), cam().zoom.x)
				saw.shake = saw.get("shake", false) or cam().offset != Vector2.ZERO
				if not saw.has("baby_blocked"):
					b()._invincible_left = 0.0
					saw.baby_blocked = not b().take_damage(10.0)
				return false
			check("연출 중 슬로모션 (×0.25)", saw.slow)
			check("연출 중 is_transitioning", saw.transitioning)
			check("연출 중에도 아기는 피해 안 받음", saw.baby_blocked)
			check("붉은 테두리 진해짐 (최대 %.2f)" % saw.max_vig, saw.max_vig > 0.6)
			check("카메라 확대 (최대 %.2f)" % saw.max_zoom, saw.max_zoom > 1.1)
			check("카메라 흔들림", saw.shake)
			check("엔진 시간 약 1.2초 뒤 전환 (%.2f초)" % transition_seconds,
				absf(transition_seconds - 1.2) < 0.2)
			check("전환 직후 속도 원래대로", Engine.time_scale == 1.0 and not gm().is_transitioning)
			check("전환 직후 흰 번쩍임", fx().get_node("%Flash").color.a > 0.3)
			t0 = now()
			phase = "A_after"
		"A_after":
			if now() - t0 < 1100: return false
			check("번쩍임 사라짐", fx().get_node("%Flash").color.a < 0.01)
			check("아기 단계: 옅은 테두리 남음 (%.2f)" % vig(), absf(vig() - 0.3) < 0.02)
			check("카메라 원래 크기, 흔들림 없음", cam().zoom.is_equal_approx(Vector2.ONE) and cam().offset == Vector2.ZERO)
			check("카메라가 아기를 따라감", gm().current_target == b())
			new_run()
			phase = "B_start"
			frame = 0
		"B_start":
			if frame < 5: return false
			check("새 판: 테두리 0", vig() == 0.0)
			main.get_node("EnemySpawner").enabled = false
			p().debug_knock_down()
			phase = "B_mid"
			frame = 0
		"B_mid":
			if frame < 6: return false
			check("B 연출 중 (슬로모션)", Engine.time_scale == 0.25)
			new_run()  # 연출 도중 0번 키처럼 다시 시작
			phase = "B_new"
			frame = 0
			t0 = now()
		"B_new":
			if frame == 5:
				main.get_node("EnemySpawner").enabled = false
				check("B 다시 시작: 속도 1, 테두리 0, 확대 1", Engine.time_scale == 1.0 and vig() == 0.0 and cam().zoom == Vector2.ONE)
			if now() - t0 < 2000: return false
			check("B 이전 판 연출이 새 판을 아기로 바꾸지 않음", gm().get_state_name() == "PARENT_ACTIVE" and not gm().is_transitioning and Engine.time_scale == 1.0)
			print("RESULT fails=", fails)
			return true
	return false

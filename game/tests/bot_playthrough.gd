extends SceneTree
# 피하면서 보석을 줍는 간단한 봇으로 한 판 플레이 (최대 12분)
#
# 측정 기록 (Milestone 02-A)
# - 환경 변수 BOT_OUT 에 절대 경로(또는 user://...)를 주면 결과를 JSON 파일 1개로 저장합니다.
#   BOT_OUT 이 없으면 예전처럼 화면 출력(RUN 줄)만 합니다.
# - 측정 코드는 게임 상태를 읽기만 하고 난수를 쓰지 않습니다. 봇의 이동·카드 선택 방식은 그대로입니다.
# - 모든 시각은 GameManager 의 게임 시계(parent_time + baby_time, 초) 기준입니다.
#   일시정지(레벨업 창·슬픔 알림·유산 창) 시간은 빠지고, 전환 슬로모션은 느려진 만큼 반영됩니다.
# - 측정할 수 없는 값은 null 로 기록합니다.
# - 종료 코드: 0 = 정상(game_over / timeout), 2 = 실행 오류(error), 3 = JSON 저장 실패
# - 스키마 v2 (Milestone 02-B): 무적 종료를 "예상(설정값)"과 "관측"으로 분리, 실제 프레임 간격 검증,
#   최종 무기 목록. 자세한 정의는 docs/BOT_METRICS.md

const SCHEMA_VERSION := 2
## 전환 순간 "아기 주변 적"을 세는 반경 (Godot 월드 단위). 분석용 기준이며 게임 규칙 값이 아님
const NEARBY_RADIUS := 300.0
const MAX_FRAMES := 60 * 720
## 일시정지가 아닌데 게임 시계가 이만큼(프레임) 멈춰 있으면 오류로 처리
const STALL_FRAMES := 60 * 30
## 일시정지가 이만큼(프레임) 넘게 풀리지 않으면 오류로 처리
const PAUSE_STALL_FRAMES := 60 * 120

var frame := 0
var down_at := -1.0
var down_level := 0
var main: Node

# --- 측정 값 (측정 불가 = null) ---
var run_seed = null
var parent_down_sec = null
var nearby_at_parent_down = null
var control_sec = null
var parent_level_at_transition = null
var baby_hp_at_transition = null
var baby_max_hp_at_transition = null
var nearby_at_transition = null
## 설정값(GameManager.transition_grace_time)으로 계산한 예상 무적 종료 시각
var grace_end_expected_sec = null
## 실제로 관측한 무적 종료 시각 (관측하지 못하면 null)
var grace_end_observed_sec = null
## 관측 방법: "invincibility_zero" (무적 0 을 직접 봄) / "first_hit" (무적 종료 프레임에 바로 맞음)
var grace_end_observed_via = null
var nearby_at_grace_end = null
var first_damage_sec = null
var first_damage_amount = null
var baby_death_sec = null

# --- 프레임 간격 검증 (엔진이 실제로 넘겨준 process delta 를 기록) ---
var _scale_at_frame_start := 1.0
var _pd_seen := 0
var _pd_samples := 0
var _pd_skipped := 0
var _pd_min := INF
var _pd_max := -INF

var _finished := false
var _last_clock := -1.0
var _clock_still_frames := 0
var _paused_frames := 0

func _initialize() -> void:
	var env_seed := OS.get_environment("SEED")
	if env_seed != "" and not env_seed.is_valid_int():
		_fail("SEED 값이 정수가 아님: '%s'" % env_seed)
		return
	# 예전과 같은 방식: SEED 가 없으면 randi() 한 번으로 시드를 정함 (그 값을 기록하기 위해 변수에 담음)
	run_seed = int(env_seed) if env_seed != "" else randi()
	seed(run_seed)
	main = (load("res://scenes/main/main.tscn") as PackedScene).instantiate()
	main.result_delay = 9999.0
	root.add_child(main)
	current_scene = main

	var gm = root.get_node_or_null("GameManager")
	var baby = main.get_node_or_null("World/Baby")
	if gm == null or baby == null or main.get_node_or_null("ExperienceSystem") == null:
		_fail("필수 노드를 찾지 못함 (GameManager / World/Baby / ExperienceSystem)")
		return
	# 측정용 신호 연결 (읽기만 함)
	gm.parent_fallen.connect(_on_parent_fallen)
	gm.state_changed.connect(_on_state_changed)
	baby.damaged.connect(_on_baby_damaged)
	baby.died.connect(_on_baby_died)

func _physics_process(_d: float) -> bool:
	if _finished:
		return true
	frame += 1
	# 이 프레임 시작 시점의 시간 배율 (엔진은 프레임 시작 때의 배율로 process delta 를 계산)
	_scale_at_frame_start = Engine.time_scale
	if _watchdog():
		return true
	var gm = root.get_node("GameManager")
	var ui = main.get_node("LevelUpUI")
	if ui.is_open:
		if ui.get_node("%ParentSection").visible:
			var c = ui.get_node("%ParentCards").get_children().filter(func(x): return not x.is_queued_for_deletion())
			c[randi() % c.size()].button_pressed = true
		if ui.is_inherit:
			var ic = ui.get_node("%InheritCards").get_children().filter(func(x): return not x.is_queued_for_deletion())
			var pickc = ic[randi() % ic.size()]
			pickc.button_pressed = true
			print("  유산: ", pickc.get_meta("data").title)
		if ui.get_node("%BabySection").visible:
			var c2 = ui.get_node("%BabyCards").get_children().filter(func(x): return not x.is_queued_for_deletion())
			c2[randi() % c2.size()].button_pressed = true
		ui.get_node("%ConfirmButton").pressed.emit()
	if down_at < 0 and gm.get_state_name() == "BABY_ACTIVE":
		down_at = gm.parent_time
		down_level = main.get_node("ExperienceSystem").level
	_check_grace_end(gm)
	if gm.get_state_name() == "GAME_OVER" or frame > MAX_FRAMES:
		var bs = main.get_node("World/Baby")
		print("  아기 HP %d, 속도 %.0f (바이러스 %.0f)" % [bs.stats.max_hp, bs.get_move_speed(), 110.0 * gm.pace])
		print("RUN parent=%.0fs (Lv%d) baby=%.0fs total=%.0fs level=%d kills=%d" % [gm.parent_time, down_level, gm.baby_time, gm.parent_time + gm.baby_time, main.get_node("ExperienceSystem").level, gm.kills])
		_finish("game_over" if gm.get_state_name() == "GAME_OVER" else "timeout", null)
		return true
	var me = gm.current_target
	if me == null: return false
	# 피하기: 가까운 적일수록 강하게 밀어내는 방향
	var away := Vector2.ZERO
	for e in get_nodes_in_group("enemies"):
		var off: Vector2 = me.global_position - e.global_position
		var d := off.length()
		if d < 260.0 and d > 0.1:
			away += off.normalized() * pow((260.0 - d) / 260.0, 2) * 3.0
	for s in get_nodes_in_group("enemy_projectiles"):
		var off2: Vector2 = me.global_position - s.global_position
		if off2.length() < 120.0: away += off2.normalized() * 2.0
	# 보석 쪽으로 끌림
	var best = null
	var bd := INF
	for g in get_nodes_in_group("xp_gems"):
		var d2: float = me.global_position.distance_to(g.global_position)
		if d2 < bd: bd = d2; best = g
	var want := away
	if best and bd < 500.0:
		want += me.global_position.direction_to(best.global_position) * 0.8
	for a in ["move_left", "move_right", "move_up", "move_down"]: Input.action_release(a)
	if want.length() > 0.2:
		var dir := want.normalized()
		if dir.x < -0.38: Input.action_press("move_left")
		if dir.x > 0.38: Input.action_press("move_right")
		if dir.y < -0.38: Input.action_press("move_up")
		if dir.y > 0.38: Input.action_press("move_down")
	return false

# ------------------------------------------------------------------
# 측정 (게임 상태를 읽기만 함, 난수 사용 없음)
# ------------------------------------------------------------------

## 게임 시계 (초): 부모 단계 시간 + 아기 단계 시간
func _clock():
	var gm = root.get_node_or_null("GameManager")
	if gm == null:
		return null
	return gm.parent_time + gm.baby_time

func _snap(v):
	return null if v == null else snappedf(float(v), 0.001)

## 아기 중심 NEARBY_RADIUS 안의 살아 있는 적 수
func _count_nearby():
	var baby = main.get_node_or_null("World/Baby") if main else null
	if baby == null:
		return null
	var n := 0
	for e in get_nodes_in_group("enemies"):
		if e.is_queued_for_deletion() or (e.has_method("is_dying") and e.is_dying()):
			continue
		if e.global_position.distance_to(baby.global_position) <= NEARBY_RADIUS:
			n += 1
	return n

## 1) 부모 HP 0 (전환 연출 시작) 순간
func _on_parent_fallen() -> void:
	if parent_down_sec == null:
		parent_down_sec = _clock()
		nearby_at_parent_down = _count_nearby()

## 2) 아기 조작권 전환 순간 (GameManager._switch_to_baby 가 슬픔·밀어내기·탄 제거 뒤 알림)
func _on_state_changed(_new_state) -> void:
	var gm = root.get_node_or_null("GameManager")
	if gm == null or gm.get_state_name() != "BABY_ACTIVE" or control_sec != null:
		return
	control_sec = _clock()
	var xp = main.get_node_or_null("ExperienceSystem")
	parent_level_at_transition = xp.level if xp else null
	var baby = main.get_node_or_null("World/Baby")
	if baby:
		baby_hp_at_transition = baby.hp
		baby_max_hp_at_transition = baby.stats.max_hp
	nearby_at_transition = _count_nearby()
	# 예상 무적 종료: 무적 시간과 게임 시계는 둘 다 일시정지 중 멈추고 같은 delta 로 흐르므로 단순 합
	if control_sec != null:
		grace_end_expected_sec = control_sec + gm.transition_grace_time

## 전환 유예 무적 종료 확인 (일시정지 중에는 무적 시간도 멈추므로 일시정지가 아닐 때만)
## 봇의 물리 처리는 같은 프레임의 캐릭터 처리보다 먼저 불리므로, 여기서 무적 0 을 보면
## 직전 프레임에 무적이 끝났고 그 프레임에 맞지 않았다는 뜻입니다.
## 무적이 끝난 바로 그 프레임에 맞아 무적이 다시 걸리면 여기서는 0 을 볼 수 없으므로
## _on_baby_damaged 가 그 피격 시각을 관측값으로 기록합니다.
func _check_grace_end(gm) -> void:
	if control_sec == null or paused or gm.get_state_name() != "BABY_ACTIVE":
		return
	var now = _clock()
	# 예상 무적 종료 시각을 처음 넘긴 관측 프레임의 주변 적 수
	if nearby_at_grace_end == null and grace_end_expected_sec != null and now != null \
			and now >= grace_end_expected_sec - 0.0005:
		nearby_at_grace_end = _count_nearby()
	if grace_end_observed_sec != null:
		return
	var baby = main.get_node_or_null("World/Baby")
	if baby and baby.get_invincible_left() <= 0.0:
		grace_end_observed_sec = now
		grace_end_observed_via = "invincibility_zero"

## 프레임 간격 검증: 엔진이 실제로 넘겨준 process delta 를 시간 배율로 나눠 실제 프레임 간격을 구함.
## 배율이 프레임 도중 바뀐 프레임(전환 연출 시작·끝)은 나눗셈이 맞지 않으므로 제외하고 따로 셈.
## 시작 직후 첫 프레임은 엔진 초기화 프레임이라 제외. 반드시 false 를 돌려줘야 함 (true = 종료)
func _process(delta: float) -> bool:
	if is_instance_valid(main) and main.is_node_ready():
		var rescue = main.get_node_or_null("FrodoRescue")
		if rescue and is_instance_valid(rescue.intro) and paused and not rescue.intro.is_queued_for_deletion():
			rescue.intro._advance()
		# 보스 경고·조우 대화는 넘기고, 격파 보상 창은 항상 첫 장비를 고름 (시드 재현성을 위해 고정 선택)
		var bosses = main.get_node_or_null("FamilyBosses")
		if bosses and paused:
			var dialogue = bosses._dialogue
			if is_instance_valid(dialogue) and not dialogue.is_queued_for_deletion():
				dialogue._advance()
			elif bosses.is_showing_reward():
				var choices: Array = bosses._reward.find_children("*", "Button", true, false)
				if not choices.is_empty():
					choices[0].pressed.emit()
	_pd_seen += 1
	var ts := Engine.time_scale
	if _pd_seen <= 1 or ts <= 0.0 or not is_equal_approx(ts, _scale_at_frame_start):
		_pd_skipped += 1
		return false
	var raw := delta / ts
	_pd_samples += 1
	_pd_min = minf(_pd_min, raw)
	_pd_max = maxf(_pd_max, raw)
	return false

## 5) 전환 후 아기가 처음 맞은 순간 (무적에 막히지 않고 들어간 첫 피격. 보호막이 전부 막아도 피격으로 셈)
func _on_baby_damaged(amount: float) -> void:
	if first_damage_sec != null or control_sec == null:
		return
	first_damage_sec = _clock()
	first_damage_amount = amount
	# 피해는 무적이 0 이하일 때만 들어갑니다 (CharacterBase.take_damage). 이 프레임 시작 때 봇은
	# 무적이 남아 있는 것을 봤으므로(아니면 이미 관측됨), 무적은 바로 이 프레임에 끝나고 즉시 맞은 것
	# → 무적 종료가 실제로 관측된 시각으로 기록 (같은 프레임에 무적이 다시 걸리는 경우)
	if grace_end_observed_sec == null:
		grace_end_observed_sec = first_damage_sec
		grace_end_observed_via = "first_hit"

## 6) 아기 사망 순간
func _on_baby_died() -> void:
	if baby_death_sec == null:
		baby_death_sec = _clock()

## 비정상 상태 감시. 문제가 있으면 error 로 끝내고 true 를 돌려줌
func _watchdog() -> bool:
	var gm = root.get_node_or_null("GameManager")
	if gm == null or main == null or not is_instance_valid(main) \
			or main.get_node_or_null("LevelUpUI") == null or main.get_node_or_null("World/Baby") == null:
		_fail("필수 노드가 사라짐 (frame %d)" % frame)
		return true
	if gm.get_state_name() == "GAME_OVER":
		return false
	if paused:
		_paused_frames += 1
		if _paused_frames > PAUSE_STALL_FRAMES:
			_fail("일시정지가 %d프레임 넘게 풀리지 않음" % PAUSE_STALL_FRAMES)
			return true
		return false
	_paused_frames = 0
	var now = _clock()
	if now == _last_clock:
		_clock_still_frames += 1
		if _clock_still_frames > STALL_FRAMES:
			_fail("게임 시계가 %d프레임 동안 멈춤 (상태 %s)" % [STALL_FRAMES, gm.get_state_name()])
			return true
	else:
		_clock_still_frames = 0
		_last_clock = now
	return false

func _fail(message: String) -> void:
	printerr("BOT_ERROR: ", message)
	_finish("error", message)

func _finish(reason: String, error_message) -> void:
	if _finished:
		return
	_finished = true
	var code := 2 if reason == "error" else 0
	var write_err := _write_json(_build_result(reason, error_message))
	if write_err != OK:
		code = 3
	quit(code)

func _build_result(reason: String, error_message) -> Dictionary:
	var gm = root.get_node_or_null("GameManager")
	var xp = main.get_node_or_null("ExperienceSystem") if main and is_instance_valid(main) else null
	var transitioned: bool = control_sec != null
	var parent_sec = gm.parent_time if gm else null
	var baby_sec = gm.baby_time if (gm and transitioned) else null
	var total_sec = null
	if parent_sec != null:
		total_sec = parent_sec + (baby_sec if baby_sec != null else 0.0)
	var to_first = null
	if first_damage_sec != null and control_sec != null:
		to_first = first_damage_sec - control_sec
	var inherited = null
	if gm and transitioned and gm.inherited != "":
		inherited = gm.inherited
	var commit := OS.get_environment("GIT_COMMIT")
	var run_id := OS.get_environment("BOT_RUN_ID")
	# 첫 피격이 예상 무적 종료 후 1물리 프레임 이내였는가 (게임 시계 기준, 측정 지연 ±1프레임 허용)
	var step := 1.0 / float(Engine.physics_ticks_per_second)
	var hit_at_grace = null
	var after_grace = null
	if grace_end_expected_sec != null:
		if first_damage_sec != null:
			after_grace = first_damage_sec - grace_end_expected_sec
			hit_at_grace = absf(after_grace) <= step + 0.001
		else:
			var now = _clock()
			if now != null and now > grace_end_expected_sec + step + 0.001:
				hit_at_grace = false  # 판정 구간이 지나도록 맞지 않음
	var env_fps := OS.get_environment("BOT_FIXED_FPS")
	var declared_fps = int(env_fps) if env_fps.is_valid_int() else null
	return {
		"schema_version": SCHEMA_VERSION,
		"run_id": run_id if run_id != "" else ("local-seed-%s" % str(run_seed)),
		"seed": run_seed,
		"git_commit": commit if commit != "" else null,
		"godot_version": Engine.get_version_info()["string"],
		"termination_reason": reason,
		"parent_survival_sec": _snap(parent_sec),
		"baby_survival_sec": _snap(baby_sec),
		"total_survival_sec": _snap(total_sec),
		"parent_level_at_transition": parent_level_at_transition,
		"final_level": xp.level if xp else null,
		"kills": gm.kills if gm else null,
		"inheritance": inherited,
		"baby_hp_at_transition": _snap(baby_hp_at_transition),
		"nearby_enemies_at_transition": nearby_at_transition,
		"time_to_first_baby_damage_sec": _snap(to_first),
		"error_message": error_message,
		# --- 추가 필드 (분석 보조) ---
		"time_basis": "game_clock_sec",
		"nearby_radius": NEARBY_RADIUS,
		"baby_max_hp_at_transition": _snap(baby_max_hp_at_transition),
		"first_baby_damage_amount": _snap(first_damage_amount),
		"nearby_enemies_at_parent_down": nearby_at_parent_down,
		"nearby_enemies_at_grace_end": nearby_at_grace_end,
		# --- v2: 무적 종료 (예상/관측 분리) ---
		"grace_end_expected_sec": _snap(grace_end_expected_sec),
		"grace_end_observed_sec": _snap(grace_end_observed_sec),
		"grace_end_observed_via": grace_end_observed_via,
		"hit_at_grace_end": hit_at_grace,
		"first_damage_after_grace_sec": _snap(after_grace),
		"events": {
			"parent_down_sec": _snap(parent_down_sec),
			"control_transfer_sec": _snap(control_sec),
			"first_baby_damage_sec": _snap(first_damage_sec),
			"baby_death_sec": _snap(baby_death_sec),
		},
		"weapons": _weapon_list(),
		"frames": frame,
		"max_frames": MAX_FRAMES,
		# --- v2: 프레임 간격 ---
		"fixed_fps": declared_fps,
		"process_delta_fixed": _process_delta_fixed(declared_fps),
		"process_delta": {
			"samples": _pd_samples,
			"skipped": _pd_skipped,
			"min": snappedf(_pd_min, 0.0000001) if _pd_samples > 0 else null,
			"max": snappedf(_pd_max, 0.0000001) if _pd_samples > 0 else null,
		},
	}

## 실제 관측한 process delta(시간 배율 제거)가 모든 프레임에서 같고, 지정 FPS 가 있으면 1/FPS 와 같은가.
## 표본이 없으면 판단할 수 없으므로 null
func _process_delta_fixed(declared_fps):
	if _pd_samples < 2:
		return null
	var constant := (_pd_max - _pd_min) <= 0.000001
	if declared_fps == null or int(declared_fps) <= 0:
		return constant
	return constant and absf(_pd_min - 1.0 / float(declared_fps)) <= 0.000001

## 최종 무기 목록: 기본 공격(p_shot / b_shot = shot_level)과 얻은 무기 (얻은 순서)
func _weapon_list():
	if main == null or not is_instance_valid(main):
		return null
	var out := {}
	for pair in [["parent", "World/Parent", "p_shot"], ["baby", "World/Baby", "b_shot"]]:
		var c = main.get_node_or_null(pair[1])
		if c == null:
			out[pair[0]] = null
			continue
		var items := [{"id": pair[2], "level": int(c.shot_level)}]
		var holder = c.get_node_or_null("Weapons")
		if holder:
			for w in holder.get_children():
				if w.is_queued_for_deletion() or w.get("data") == null:
					continue
				items.append({"id": str(w.data.id), "level": int(w.level)})
		out[pair[0]] = items
	return out

## BOT_OUT 경로에 JSON 저장. 성공하면 OK
func _write_json(data: Dictionary) -> int:
	var out := OS.get_environment("BOT_OUT")
	if out == "":
		print("BOT_JSON skipped: BOT_OUT 환경 변수가 없어 JSON 파일을 쓰지 않음")
		return OK
	if out.begins_with("res://"):
		printerr("BOT_JSON_ERROR: BOT_OUT 은 프로젝트(res://) 안을 가리킬 수 없음: ", out)
		return ERR_INVALID_PARAMETER
	var path := ProjectSettings.globalize_path(out) if out.begins_with("user://") else out
	if not path.is_absolute_path():
		printerr("BOT_JSON_ERROR: BOT_OUT 은 절대 경로여야 함: ", out)
		return ERR_INVALID_PARAMETER
	# 게임 저장 파일과 겹치지 않게
	if path.simplify_path() == ProjectSettings.globalize_path("user://save.cfg").simplify_path():
		printerr("BOT_JSON_ERROR: BOT_OUT 이 게임 저장 파일(user://save.cfg)과 같음")
		return ERR_INVALID_PARAMETER
	var dir := path.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		var mk := DirAccess.make_dir_recursive_absolute(dir)
		if mk != OK:
			printerr("BOT_JSON_ERROR: 출력 폴더를 만들지 못함 %s (%s)" % [dir, error_string(mk)])
			return mk
	var text := JSON.stringify(data, "  ", false)
	if text == "":
		printerr("BOT_JSON_ERROR: JSON 직렬화 실패")
		return ERR_PARSE_ERROR
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		var oe := FileAccess.get_open_error()
		printerr("BOT_JSON_ERROR: 파일을 열지 못함 %s (%s)" % [path, error_string(oe)])
		return oe
	f.store_string(text + "\n")
	var we := f.get_error()
	f.close()
	if we != OK:
		printerr("BOT_JSON_ERROR: 파일 쓰기 실패 %s (%s)" % [path, error_string(we)])
		return we
	print("BOT_JSON_WRITTEN ", path)
	return OK

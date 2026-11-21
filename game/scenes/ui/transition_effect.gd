extends CanvasLayer
## 부모 → 아기 전환 연출 (화면 효과)
##
## 1) 부모가 쓰러진 순간 (GameManager.parent_fallen)
##    - 화면 가장자리가 붉게 물듦 (비네트)
##    - 카메라가 부모 쪽으로 천천히 다가가고 살짝 흔들림
##    - 게임은 GameManager 가 슬로모션으로 만듦
## 2) 아기로 넘어간 순간 (BABY_ACTIVE)
##    - 하얗게 번쩍
##    - 붉은 테두리는 옅게 남아 "혼자 남은" 긴장감을 줌
##    - 카메라는 원래 크기로
## 3) 새 판 (PARENT_ACTIVE) → 모두 원래대로
##
## 슬로모션 중에도 효과는 실제 시간으로 움직이도록 Tween 에 set_ignore_time_scale 을 씁니다.

## 카메라 (main.tscn 에서 연결)
@export var camera: Camera2D
## 부모가 쓰러질 때 테두리 진하기
@export var fall_vignette: float = 0.85
## 아기 단계 동안 남는 테두리 진하기
@export var baby_vignette: float = 0.3
## 부모가 쓰러질 때 카메라 확대 (1.0 = 그대로)
@export var fall_zoom: float = 1.3
## 카메라 흔들림 세기 (픽셀)
@export var shake_strength: float = 7.0

## 흔들리는 시간 (밀리초)
const SHAKE_MS := 600

@onready var vignette: ColorRect = %Vignette
@onready var flash: ColorRect = %Flash

var _material: ShaderMaterial
## 흔들림이 끝나는 시각 (밀리초, 실제 시계 기준)
var _shake_until: int = 0
var _tweens: Array[Tween] = []
## 흔들림 전용 난수. 화면 연출이 게임 전역 난수(적 생성·카드 등)를 소비하지 않도록 분리합니다.
## (흔들림 길이는 실제 시계 기준이라 프레임 수가 실행마다 다를 수 있어, 전역 난수를 쓰면 시드 재현성이 깨짐)
var _shake_rng := RandomNumberGenerator.new()


func _ready() -> void:
	_material = vignette.material as ShaderMaterial
	_set_vignette(0.0)
	flash.color.a = 0.0
	GameManager.parent_fallen.connect(_on_parent_fallen)
	GameManager.state_changed.connect(_on_state_changed)


func _on_parent_fallen() -> void:
	var t := _new_tween()
	t.tween_method(_set_vignette, _get_vignette(), fall_vignette, 0.35)
	_shake_until = Time.get_ticks_msec() + SHAKE_MS
	if camera:
		var z := _new_tween()
		z.tween_property(camera, "zoom", Vector2.ONE * fall_zoom, maxf(GameManager.transition_effect_time, 0.3)) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _on_state_changed(new_state: GameManager.State) -> void:
	match new_state:
		GameManager.State.BABY_ACTIVE:
			_kill_tweens()
			flash.color.a = 0.7
			var t := _new_tween()
			t.tween_property(flash, "color:a", 0.0, 0.45)
			t.parallel().tween_method(_set_vignette, _get_vignette(), baby_vignette, 0.8)
			if camera:
				t.parallel().tween_property(camera, "zoom", Vector2.ONE, 0.8).set_trans(Tween.TRANS_SINE)
			_shake_until = 0
		GameManager.State.PARENT_ACTIVE:
			_kill_tweens()
			_set_vignette(0.0)
			flash.color.a = 0.0
			_shake_until = 0
			if camera:
				camera.zoom = Vector2.ONE
				camera.offset = Vector2.ZERO


## 흔들림은 실제 시계로 잼 (슬로모션이어도 같은 길이)
func _process(_delta: float) -> void:
	if camera == null:
		return
	var left := _shake_until - Time.get_ticks_msec()
	if left > 0:
		var power := shake_strength * clampf(float(left) / SHAKE_MS, 0.0, 1.0)
		camera.offset = Vector2(_shake_rng.randf_range(-1, 1), _shake_rng.randf_range(-1, 1)) * power
	elif camera.offset != Vector2.ZERO:
		camera.offset = Vector2.ZERO


func _new_tween() -> Tween:
	var t := create_tween()
	t.set_ignore_time_scale(true)
	_tweens.append(t)
	return t


func _kill_tweens() -> void:
	for t in _tweens:
		if t.is_valid():
			t.kill()
	_tweens.clear()


func _set_vignette(value: float) -> void:
	_material.set_shader_parameter("strength", value)


func _get_vignette() -> float:
	return _material.get_shader_parameter("strength")

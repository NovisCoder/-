extends Node
## 개발용 테스트 키입니다. 내보낸(출시) 게임에서는 자동으로 꺼집니다.
##
## 1 : 부모에게 피해 20
## 2 : 부모 즉시 쓰러뜨리기
## 3 : 아기에게 피해 20 시도 (부모가 살아 있으면 막혀야 정상)
## 4 : 현재 타겟 주변에 적 8마리 소환
## 5 : 적 자동 생성 켜기/끄기
## 6 : 공격 범위 원 표시 켜기/끄기
## 7 : 즉시 레벨업
## 8 : 부모 특별 능력 4개 얻기 (유산 3개·호통)
## 9 : 적 모두 없애기
## 0 : 새 판 시작 (씬 다시 불러오기)
## T : 시간 +1분 (난이도와 등장하는 적을 미리 확인)
## W : 부모·아기 무기를 모두 1레벨씩 올리기 (없으면 새로 얻음)
## Tab : 개발용 정보(영어 글자) 보이기/숨기기
##
## F키 대신 숫자 키를 쓰는 이유: 에디터 안에서 게임을 실행할 때
## F키 일부가 에디터 단축키(실행, 정지 등)와 겹칠 수 있기 때문입니다.

## 적 생성기 (main.tscn 에서 연결)
@export var spawner: Node


func _ready() -> void:
	if not OS.is_debug_build():
		queue_free()


## Tab 은 Godot 이 "다음 버튼으로 초점 옮기기"에 먼저 쓰는 키라서,
## 다른 키보다 먼저 받는 _input 에서 처리하고 "처리했음"으로 표시합니다.
func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.physical_keycode == KEY_TAB:
		var debug_label := get_tree().current_scene.get_node_or_null("DebugHud/Label")
		if debug_label:
			debug_label.visible = not debug_label.visible
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return

	match key.physical_keycode:
		KEY_1:
			_damage_parent()
		KEY_2:
			_knock_down_parent()
		KEY_3:
			_damage_baby()
		KEY_4:
			if spawner:
				spawner.spawn_ring(8)
				print("[테스트] 적 8마리 소환")
		KEY_5:
			if spawner:
				spawner.enabled = not spawner.enabled
				print("[테스트] 적 자동 생성: %s" % ("켜짐" if spawner.enabled else "꺼짐"))
		KEY_6:
			CharacterBase.show_attack_range = not CharacterBase.show_attack_range
			print("[테스트] 공격 범위 표시: %s" % ("켜짐" if CharacterBase.show_attack_range else "꺼짐"))
		KEY_7:
			var experience := get_tree().get_first_node_in_group("experience_system")
			if experience:
				experience.debug_level_up()
		KEY_8:
			_grant_all_specials()
		KEY_9:
			if spawner:
				spawner.clear_all()
				print("[테스트] 적 모두 없앰")
		KEY_W:
			_level_up_all_weapons()
		KEY_T:
			if spawner:
				spawner.debug_skip_minute()
		KEY_0:
			print("[테스트] 새 판 시작")
			get_tree().reload_current_scene()


func _damage_parent() -> void:
	var parent := GameManager.parent as CharacterBase
	if not is_instance_valid(parent):
		return
	if not parent.take_damage(20.0):
		print("[테스트] 부모 피해가 막힘 (쓰러졌거나 무적 시간 중)")


func _knock_down_parent() -> void:
	var parent := GameManager.parent
	if is_instance_valid(parent):
		parent.debug_knock_down()


func _damage_baby() -> void:
	var baby := GameManager.baby as CharacterBase
	if not is_instance_valid(baby):
		return
	if baby.take_damage(20.0):
		print("[테스트] 아기가 피해를 받음 (아기 단계라서 정상)")
	else:
		print("[테스트] 아기 피해가 막힘 (부모가 살아 있거나 무적 시간 중)")


func _grant_all_specials() -> void:
	var parent := GameManager.parent as CharacterBase
	var baby := GameManager.baby as CharacterBase
	if not is_instance_valid(parent) or not is_instance_valid(baby):
		return
	for id in ["legacy_hug", "legacy_shout", "legacy_umbrella", "roar_knockback"]:
		if not parent.specials.has(id):
			parent.specials.append(id)
	print("[테스트] 부모 특별 능력 모두 얻음: %s" % [parent.specials])


func _level_up_all_weapons() -> void:
	var manager := get_tree().get_first_node_in_group("upgrade_manager")
	if manager == null:
		return
	for w in manager.weapons.values():
		var character := GameManager.parent if w.owner == UpgradeData.Owner.PARENT else GameManager.baby
		if is_instance_valid(character) and character.get_weapon_level(w) < w.max_level():
			character.add_weapon(w)

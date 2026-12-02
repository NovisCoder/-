extends CanvasLayer
## 개발용 상태 표시입니다. Tab 키로 켜고 끕니다. (기본은 숨김. 정식 화면 표시는 hud.gd)
## 게임 오버가 되면 화면 가운데에 GAME OVER 를 띄웁니다. (임시. 결과 화면은 나중 단계)
## 한글 폰트를 아직 넣지 않아서, 글자가 깨지지 않도록 영어로 표시합니다.

## 적 생성기 (main.tscn 에서 연결). 켜짐/꺼짐 표시용
@export var spawner: Node

@onready var label: Label = $Label
@onready var game_over_label: Label = $GameOverLabel
@onready var game_over_dim: ColorRect = $GameOverDim


func _process(_delta: float) -> void:
	var parent := GameManager.parent as CharacterBase
	var baby := GameManager.baby as CharacterBase
	if not is_instance_valid(parent) or not is_instance_valid(baby):
		return

	var lines: Array[String] = []
	lines.append("STATE: %s" % GameManager.get_state_name())
	lines.append("PARENT HP: %.0f / %.0f   (%s)" % [parent.hp, parent.stats.max_hp, CharacterBase.Mode.keys()[parent.mode]])
	var baby_line := "BABY   HP: %.0f / %.0f   (%s)" % [baby.hp, baby.stats.max_hp, CharacterBase.Mode.keys()[baby.mode]]
	if GameManager.is_baby_active() and baby.get_invincible_left() > 0.0:
		baby_line += "   INVINCIBLE %.1fs" % baby.get_invincible_left()
	if baby.shield > 0.0:
		baby_line += "   SHIELD %.0f" % baby.shield
	if baby.get_temp_damage_left() > 0.0:
		baby_line += "   UMBRELLA %.1fs" % baby.get_temp_damage_left()
	lines.append(baby_line)
	if not parent.specials.is_empty():
		lines.append("SPECIALS  parent: %s" % ", ".join(parent.specials))
	lines.append("WEAPONS  parent: shot Lv%d %s   baby: shot Lv%d %s" % [parent.shot_level, " ".join(parent.get_weapon_names()), baby.shot_level, " ".join(baby.get_weapon_names())])
	var experience := get_tree().get_first_node_in_group("experience_system")
	if experience:
		lines.append("LEVEL: %d   XP: %d / %d" % [experience.level, experience.xp, experience.xp_needed()])
	lines.append("TIME: parent %.1fs + baby %.1fs" % [GameManager.parent_time, GameManager.baby_time])
	var player: CharacterBase = GameManager.controlled as CharacterBase if is_instance_valid(GameManager.controlled) else parent
	lines.append("SPEED: pace x%.2f   player %.0f   min %.0f   fastest enemy %.0f" % [GameManager.pace, player.get_move_speed(), GameManager.min_player_speed, GameManager.min_player_speed / 1.03])
	lines.append("CONTROLLED: %s   TARGET (enemies + camera): %s   SWAP cooldown %.1fs" % [
		GameManager.controlled.name if is_instance_valid(GameManager.controlled) else "-",
		GameManager.current_target.name if is_instance_valid(GameManager.current_target) else "-",
		GameManager.get_swap_cooldown_left()])
	var spawn_state := "ON" if (spawner and spawner.enabled) else "OFF"
	lines.append("ENEMIES: %d   auto spawn: %s   KILLS: %d" % [get_tree().get_nodes_in_group("enemies").size(), spawn_state, GameManager.kills])
	if spawner and spawner.spawn_table:
		lines.append("DIFFICULTY: %.1f min   every %.2fs   max %d   enemy HP x%.2f" % [spawner.get_minutes(), spawner.current_interval(), spawner.current_max_enemies(), spawner.current_hp_multiplier()])
	lines.append("")
	lines.append("[1] damage parent 20   [2] knock down parent   [3] try damage baby 20")
	lines.append("[4] spawn 8 enemies   [5] auto spawn on/off   [6] show attack range   [7] level up   [8] parent specials")
	lines.append("[9] clear enemies   [0] restart   [T] time +1 min   [W] weapons +1   [Q] swap parent/baby")
	label.text = "\n".join(lines)

	game_over_label.visible = GameManager.state == GameManager.State.GAME_OVER
	game_over_dim.visible = game_over_label.visible

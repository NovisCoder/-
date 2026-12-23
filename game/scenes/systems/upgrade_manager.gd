extends Node
## 성장 선택을 관리합니다.
## - 부모: 레벨이 오를 때마다 체력·공격·방어·속도 카드 중 1장을 선택
## - 아기: 공용 레벨 2의 배수마다 공격·보호·속도 카드 중 1장을 선택
## - 같은 레벨에 둘 다 해당하면 한 화면에 함께 보여 줌
## - 쓰러진 쪽의 카드는 나오지 않음 (부모가 쓰러진 뒤에는 아기 카드만)
## - 고른 효과는 각자의 스탯 복사본에 적용되므로 전환 뒤에도 그대로 유지됨
## - "공격형" 칸에는 무기 카드가 나옴: 아직 없는 무기(새 무기) 또는 가진 무기의 다음 레벨 중 무작위 1장
##   (부모는 공격형을 2번 고른 뒤 세 번째에는 부모의 사랑 "마지막 외침" 카드가 나옴)
##
## 유산: 부모가 쓰러지면 게임이 잠깐 멈추고, 부모가 얻은 것 중 딱 1개를 아기가 물려받습니다.
##   후보 = 부모가 고른 능력치 카드(체력·방어·속도형), 호통, 부모 무기(그 레벨 그대로)
##   부모의 사랑 카드는 쓰러지는 순간 이미 발동하므로 후보에서 빠집니다. 회복 카드도 빠집니다.
##   부모가 얻은 것이 하나도 없으면 유산 창은 열리지 않습니다.

## 성장 능력 데이터 목록. 새 능력을 만들면 여기에 경로를 한 줄 추가하세요.
const UPGRADE_FILES: Array[String] = [
	"res://data/upgrades/parent_health_1.tres", "res://data/upgrades/parent_health_2.tres",
	"res://data/upgrades/parent_health_3.tres", "res://data/upgrades/parent_health_4.tres",
	"res://data/upgrades/parent_defense_1.tres", "res://data/upgrades/parent_defense_2.tres",
	"res://data/upgrades/parent_defense_3.tres", "res://data/upgrades/parent_defense_4.tres",
	"res://data/upgrades/baby_guard_1.tres", "res://data/upgrades/baby_guard_2.tres",
	"res://data/upgrades/baby_guard_3.tres", "res://data/upgrades/baby_guard_4.tres",
	"res://data/upgrades/parent_speed_1.tres", "res://data/upgrades/parent_speed_2.tres",
	"res://data/upgrades/parent_speed_3.tres", "res://data/upgrades/parent_speed_4.tres",
	"res://data/upgrades/baby_speed_1.tres", "res://data/upgrades/baby_speed_2.tres",
	"res://data/upgrades/baby_speed_3.tres", "res://data/upgrades/baby_speed_4.tres",
]
## 부모의 사랑 "마지막 외침" (부모 공격형 세 번째 선택)
const SHOUT_LEGACY := "res://data/upgrades/parent_attack_3.tres"
## 무기 목록. 새 무기를 만들면 여기에 경로를 한 줄 추가하세요.
const WEAPON_FILES: Array[String] = [
	"res://data/weapons/p_shot.tres", "res://data/weapons/p_fan.tres",
	"res://data/weapons/p_beam.tres", "res://data/weapons/p_orbit.tres",
	"res://data/weapons/b_shot.tres", "res://data/weapons/b_bounce.tres",
	"res://data/weapons/b_bubble.tres", "res://data/weapons/b_cry.tres",
]

const PARENT_BRANCHES := [UpgradeData.Branch.HEALTH, UpgradeData.Branch.ATTACK, UpgradeData.Branch.DEFENSE, UpgradeData.Branch.SPEED]
const BABY_BRANCHES := [UpgradeData.Branch.ATTACK, UpgradeData.Branch.GUARD, UpgradeData.Branch.SPEED]

@export var config: BalanceConfig
@export var level_up_ui: Node
## 부모가 쓰러질 때 뜨는 "슬픔" 알림. 이 알림이 닫힌 뒤에 유산 창을 엽니다.
@export var grief_popup: Node

## 모든 성장 능력 데이터
var _all: Array[UpgradeData] = []
## 방향별로 지금까지 받은 단계. 예: { "0:1": 2 } = 부모 공격형 2단계까지 받음
var _taken: Dictionary = {}
## 아직 보여 주지 못한 성장 선택 레벨들 (연속 레벨업 대비)
var _pending_levels: Array[int] = []
## 모든 무기 데이터 (id → WeaponData)
var weapons: Dictionary = {}
## 공격형 칸을 고른 횟수 (부모·아기 따로)
var _attack_picks: Dictionary = {}
var _learned: Dictionary = {}

## 유산 기능 켜기/끄기 (테스트용. 끄면 부모가 쓰러져도 유산 창이 열리지 않음)
@export var inheritance_enabled: bool = true
## 부모가 고른 능력치·특별 능력 카드 (유산 후보)
var _parent_picks: Array[UpgradeData] = []
## 유산 창을 아직 열지 못했는가 (레벨업 창이 열려 있으면 그 뒤에 엶)
var _inherit_pending: bool = false


func _ready() -> void:
	add_to_group("upgrade_manager")
	for path in UPGRADE_FILES:
		var data := load(path) as UpgradeData
		if data == null:
			push_error("성장 데이터를 불러오지 못했습니다: %s" % path)
			continue
		_all.append(data)
	for path in WEAPON_FILES:
		var w := load(path) as WeaponData
		if w == null:
			push_error("무기 데이터를 불러오지 못했습니다: %s" % path)
			continue
		weapons[w.id] = w
	if level_up_ui:
		level_up_ui.choice_made.connect(_on_choice_made)
		level_up_ui.inherit_chosen.connect(_on_inherit_chosen)
	GameManager.state_changed.connect(_on_state_changed)
	if grief_popup:
		grief_popup.closed.connect(func() -> void: call_deferred("_open_next"))


## ExperienceSystem 이 레벨업 때 부릅니다.
func request_choice(new_level: int) -> void:
	if _parent_due(new_level) or _baby_due(new_level):
		_pending_levels.append(new_level)
		# 레벨업은 보석을 줍는 물리 처리 도중에 일어나므로, 창은 한 박자 뒤에 엽니다.
		call_deferred("_open_next")


## 성장 선택(레벨업·유산·슬픔 알림)이 열려 있거나 열릴 차례인가?
## 이야기 이벤트(프로도·보스)는 이 값이 false 가 된 뒤에 시작해서 선택 창과 겹치지 않게 합니다.
func is_choosing() -> bool:
	if level_up_ui and level_up_ui.is_open:
		return true
	if grief_popup and grief_popup.is_showing:
		return true
	return _inherit_pending or not _pending_levels.is_empty()


func _parent_due(lv: int) -> bool:
	return lv % config.parent_choice_every == 0


func _baby_due(lv: int) -> bool:
	return lv % config.baby_choice_every == 0


## 대기 중인 성장 선택을 하나 엽니다.
func _open_next() -> void:
	var encounters := get_parent().get_node_or_null("FamilyBosses")
	if encounters and encounters.is_showing_reward():
		return
	var pause_menu := get_parent().get_node_or_null("PauseMenu")
	if pause_menu and pause_menu.is_pausing_game():
		return
	if level_up_ui == null or level_up_ui.is_open:
		return
	if grief_popup and grief_popup.is_showing:
		return  # 슬픔 알림이 닫히면 다시 불림
	if _inherit_pending:
		_open_inherit()  # 유산이 먼저. 고르고 나면 다시 _open_next 로 돌아옴
		return
	if _pending_levels.is_empty():
		return
	if GameManager.state == GameManager.State.GAME_OVER:
		_pending_levels.clear()
		return
	var lv: int = _pending_levels.pop_front()

	var parent_cards: Array[UpgradeData] = []
	var baby_cards: Array[UpgradeData] = []
	# 창을 여는 "지금" 살아 있는지 다시 확인 (그사이 부모가 쓰러졌을 수 있음)
	if _parent_due(lv) and _is_alive(GameManager.parent):
		for b in PARENT_BRANCHES:
			parent_cards.append(_next_card(UpgradeData.Owner.PARENT, b))
	if _baby_due(lv) and _is_alive(GameManager.baby):
		for b in BABY_BRANCHES:
			baby_cards.append(_next_card(UpgradeData.Owner.BABY, b))

	if parent_cards.is_empty() and baby_cards.is_empty():
		_open_next()  # 이번 레벨은 고를 사람이 없음 → 다음 대기로
		return
	level_up_ui.open(lv, parent_cards, baby_cards)


func _is_alive(character: Node) -> bool:
	return is_instance_valid(character) and character.is_active()


## 이 방향에서 아직 받지 않은 다음 단계 카드. 다 받았으면 회복 카드.
## 공격형은 무기 카드.
func _next_card(owner: UpgradeData.Owner, branch: UpgradeData.Branch) -> UpgradeData:
	if branch == UpgradeData.Branch.ATTACK:
		return _attack_card(owner)
	var next_tier: int = _taken.get(_key(owner, branch), 0) + 1
	for data in _all:
		if data.owner == owner and data.branch == branch and data.tier == next_tier:
			return data
	return _heal_card(owner, branch)


## 공격형 칸 카드: 부모의 세 번째 공격형 선택이면 부모의 사랑 "마지막 외침", 아니면 무작위 무기 카드
func _attack_card(owner: UpgradeData.Owner) -> UpgradeData:
	var character: CharacterBase = GameManager.parent if owner == UpgradeData.Owner.PARENT else GameManager.baby
	if owner == UpgradeData.Owner.PARENT and _attack_picks.get(owner, 0) == 2 and not character.specials.has("love_shout"):
		return load(SHOUT_LEGACY)
	var choices: Array[WeaponData] = []
	for w in weapons.values():
		var lv := character.get_weapon_level(w)
		# 자기 무기, 또는 유산으로 물려받은 상대 무기(기본 공격 제외)
		var mine: bool = w.owner == owner or (w.weapon_script != null and lv > 0)
		if mine and lv < w.max_level():
			choices.append(w)
	if choices.is_empty():
		return _heal_card(owner, UpgradeData.Branch.ATTACK)
	return make_weapon_card(choices.pick_random(), character, owner)


## 무기 카드 만들기 (다음 레벨의 설명을 보여 줌)
## owner = 카드를 받을 쪽 (유산으로 물려받은 부모 무기는 아기가 계속 올릴 수 있음)
func make_weapon_card(w: WeaponData, character: CharacterBase, owner: int = -1) -> UpgradeData:
	var next_level := character.get_weapon_level(w) + 1
	var card := UpgradeData.new()
	card.title = w.title
	card.description = w.descriptions[next_level - 1]
	if w.weapon_script != null and next_level > 1:
		var old_count: int = w.at(w.count, next_level - 1)
		var new_count: int = w.at(w.count, next_level)
		if old_count != new_count:
			var pattern: String = {"p_fan": "부채꼴", "p_beam": "앞뒤 발사", "p_orbit": "회전 별",
				"b_bounce": "통통 공", "b_bubble": "방울"}.get(w.id, "발사")
			var unit := "발" if w.id in ["p_fan", "p_beam"] else "개"
			card.description = "%s %d%s → %d%s\n피해 ×%s" % [pattern, old_count, unit,
				new_count, unit, String.num(w.at(w.damage_factor, next_level), 2)]
	if w.weapon_script == null and next_level > 1:
		var before := character.shot_count_at(next_level - 1)
		var after := character.shot_count_at(next_level)
		if before != after:
			card.description = "동시 발사 %d발 → %d발\n%s" % [before, after,
				"적 1명 추가 관통" if next_level >= 5 else "부채꼴로 발사"]
		else:
			card.description = "기본탄 피해\n%d%% → %d%%" % [
				roundi(character.shot_factor_at(next_level - 1) * 100),
				roundi(character.shot_factor_at(next_level) * 100)]
	card.owner = w.owner if owner < 0 else owner
	card.branch = UpgradeData.Branch.ATTACK
	card.tier = next_level
	card.effect = UpgradeData.Effect.WEAPON
	card.special_id = w.id
	return card


func _heal_card(owner: UpgradeData.Owner, branch: UpgradeData.Branch) -> UpgradeData:
	# 이 방향은 끝까지 받음 → 대신 회복 카드
	var heal := UpgradeData.new()
	heal.title = "한숨 돌리기"
	# 주의: % 로 글자를 끼워 넣을 때 "%" 기호 자체는 "%%" 로 써야 합니다.
	heal.description = "HP 30%% 회복\n(%s은 모두 배웠어요)" % UpgradeData.branch_name(branch)
	heal.owner = owner
	heal.branch = branch
	heal.tier = 0
	heal.effect = UpgradeData.Effect.HEAL
	heal.value = 0.3
	return heal


func _key(owner: int, branch: int) -> String:
	return "%d:%d" % [owner, branch]


## 선택 창에서 "결정"을 누르면 불립니다. (고르지 않은 쪽은 null)
func _on_choice_made(parent_choice: UpgradeData, baby_choice: UpgradeData) -> void:
	if parent_choice:
		apply(parent_choice)
	if baby_choice:
		apply(baby_choice)
	call_deferred("_open_next")  # 연속 레벨업으로 대기 중인 선택이 있으면 이어서


## 성장 효과 적용. 효과 종류마다 처리 방법이 다르고, 새 종류가 생기면 여기에만 추가합니다.
func apply(data: UpgradeData) -> void:
	var character: CharacterBase = GameManager.parent if data.owner == UpgradeData.Owner.PARENT else GameManager.baby
	if not is_instance_valid(character):
		return
	if data.branch == UpgradeData.Branch.ATTACK:
		_attack_picks[data.owner] = _attack_picks.get(data.owner, 0) + 1
	elif data.tier > 0:
		_taken[_key(data.owner, data.branch)] = data.tier
	print("[성장] %s: %s '%s' (%d)" % [character.name, UpgradeData.branch_name(data.branch), data.title, data.tier])
	# 유산 후보로 기억 (능력치 카드·호통. 부모의 사랑과 회복은 제외)
	if data.owner == UpgradeData.Owner.PARENT and not data.is_parents_love:
		if data.effect in [UpgradeData.Effect.ADD, UpgradeData.Effect.MULTIPLY, UpgradeData.Effect.SPECIAL]:
			_parent_picks.append(data)

	if data.effect not in [UpgradeData.Effect.WEAPON, UpgradeData.Effect.HEAL]:
		var entries: Dictionary = _learned.get(data.owner, {})
		entries[data.title] = {"title": data.title, "detail": data.description, "branch": data.branch, "tier": data.tier}
		_learned[data.owner] = entries
	match data.effect:
		UpgradeData.Effect.ADD:
			character.add_stat(data.stat, data.value)
		UpgradeData.Effect.MULTIPLY:
			character.multiply_stat(data.stat, data.value)
		UpgradeData.Effect.HEAL:
			character.heal_fraction(data.value)
		UpgradeData.Effect.SPECIAL:
			character.specials.append(data.special_id)
			print("  특별 능력 '%s' 얻음 (동작은 special_abilities.gd)" % data.special_id)
		UpgradeData.Effect.WEAPON:
			character.add_weapon(weapons[data.special_id])
			_show_weapon_gain(character, data)


func _show_weapon_gain(character: CharacterBase, card: UpgradeData) -> void:
	var label := Label.new()
	label.text = "%s  Lv.%d" % [card.title, card.tier]
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", preload("res://assets/fonts/NanumGothic-Bold.ttf"))
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_color", Color("#ffe59c"))
	label.add_theme_color_override("font_outline_color", Color("#522839"))
	label.add_theme_constant_override("outline_size", 6)
	label.z_index = 15
	character.add_child(label)
	label.position = Vector2(-label.get_combined_minimum_size().x / 2, -80 if card.owner == UpgradeData.Owner.PARENT else 28)
	var tween := label.create_tween().set_parallel()
	var rise := -24 if card.owner == UpgradeData.Owner.PARENT else 16
	tween.tween_property(label, "position:y", label.position.y + rise, 1.3).set_trans(Tween.TRANS_SINE)
	tween.tween_property(label, "modulate:a", 0.0, 0.45).set_delay(0.85)
	tween.chain().tween_callback(label.queue_free)


func learned_skills(owner: UpgradeData.Owner, character: CharacterBase) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for value in _learned.get(owner, {}).values():
		entries.append(value)
	for weapon: WeaponData in weapons.values():
		if weapon.weapon_script == null and weapon.owner != owner:
			continue
		var rank := character.get_weapon_level(weapon)
		if rank > 0:
			entries.append({"title": weapon.title, "detail": weapon.at(weapon.descriptions, rank),
				"branch": UpgradeData.Branch.ATTACK, "tier": rank})
	if owner == UpgradeData.Owner.BABY and not GameManager.inherited.is_empty():
		entries.append({"title": "유산 · " + GameManager.inherited, "detail": "부모에게 물려받은 능력",
			"branch": UpgradeData.Branch.GUARD, "tier": 0})
	return entries


## 방향별로 받은 단계 (테스트·화면 표시용). 공격형은 고른 횟수.
func get_taken_tier(owner: UpgradeData.Owner, branch: UpgradeData.Branch) -> int:
	if branch == UpgradeData.Branch.ATTACK:
		return _attack_picks.get(owner, 0)
	return _taken.get(_key(owner, branch), 0)


# ------------------------------------------------------------------
# 유산 (부모가 쓰러지면 부모가 얻은 것 중 1개를 아기가 물려받음)
# ------------------------------------------------------------------

func _on_state_changed(new_state: GameManager.State) -> void:
	if new_state == GameManager.State.BABY_ACTIVE and inheritance_enabled:
		_inherit_pending = true
		call_deferred("_open_next")


func _open_inherit() -> void:
	_inherit_pending = false
	var cards := get_inherit_cards()
	if cards.is_empty():
		print("[유산] 부모가 얻은 것이 없어서 물려받을 것이 없음")
		_open_next()
		return
	var parent_word := "엄마" if GameManager.parent_type == GameManager.ParentType.MOM else "아빠"
	level_up_ui.open_inherit(parent_word, cards)


## 유산 후보 카드들. 원본 카드를 바꾸지 않도록 복사본을 만들고 owner 는 아기로 바꿉니다.
func get_inherit_cards() -> Array[UpgradeData]:
	var cards: Array[UpgradeData] = []
	var parent: CharacterBase = GameManager.parent
	var baby: CharacterBase = GameManager.baby
	if not is_instance_valid(parent) or not is_instance_valid(baby):
		return cards

	# 1) 부모 무기 (그 레벨 그대로)
	for w in weapons.values():
		if w.owner != UpgradeData.Owner.PARENT:
			continue
		var lv := parent.get_weapon_level(w)
		var card := UpgradeData.new()
		card.title = w.title
		card.owner = UpgradeData.Owner.BABY
		card.branch = UpgradeData.Branch.ATTACK
		card.effect = UpgradeData.Effect.WEAPON
		card.special_id = w.id
		card.tier = lv
		if w.weapon_script == null:
			# 기본 공격: 아기보다 높은 레벨일 때만 의미가 있음 → 아기 기본 공격 레벨이 그만큼 오름
			if lv <= baby.shot_level:
				continue
			card.description = "아기의 기본 공격이\nLv %d 로 올라요" % lv
		else:
			if lv == 0:
				continue
			# 레벨별 설명은 "앞 레벨에서 바뀐 점"이라, 지금 레벨의 실제 값으로 보여 줌
			card.description = "Lv %d 그대로 물려받아요\n피해 ×%.1f · %.1f초마다" % [lv, w.at(w.damage_factor, lv), w.at(w.cooldown, lv)]
		card.set_meta("head", "무기 · Lv %d" % lv)
		cards.append(card)

	# 2) 부모가 고른 능력치 카드·호통
	var picks := _parent_picks.duplicate()
	# 카드가 아닌 방법(개발용 8번 키 등)으로 얻은 특별 능력도 후보에 넣음
	for id in parent.specials:
		if picks.any(func(d): return d.special_id == id):
			continue
		for data in _all:
			if data.special_id == id and not data.is_parents_love:
				picks.append(data)
	for pick in picks:
		var card := pick.duplicate() as UpgradeData
		card.owner = UpgradeData.Owner.BABY
		card.set_meta("head", "%s %d단계" % [UpgradeData.branch_name(pick.branch), pick.tier])
		cards.append(card)
	return cards


## 유산 창에서 하나를 고르면 불립니다.
func _on_inherit_chosen(card: UpgradeData) -> void:
	inherit(card)
	call_deferred("_open_next")  # 기다리던 레벨업 창이 있으면 이어서


## 고른 유산을 아기에게 적용 (테스트에서도 직접 부름)
func inherit(card: UpgradeData) -> void:
	var baby: CharacterBase = GameManager.baby
	if not is_instance_valid(baby):
		return
	var label := card.title
	match card.effect:
		UpgradeData.Effect.ADD:
			baby.add_stat(card.stat, card.value)
		UpgradeData.Effect.MULTIPLY:
			baby.multiply_stat(card.stat, card.value)
		UpgradeData.Effect.SPECIAL:
			if not baby.specials.has(card.special_id):
				baby.specials.append(card.special_id)
		UpgradeData.Effect.WEAPON:
			var w: WeaponData = weapons[card.special_id]
			if w.weapon_script == null:
				baby.shot_level = maxi(baby.shot_level, card.tier)
			else:
				while baby.get_weapon_level(w) < card.tier:
					baby.add_weapon(w)
			label = "%s Lv%d" % [card.title, card.tier]
	GameManager.inherited = label
	print("[유산] 아기가 물려받음: %s" % label)

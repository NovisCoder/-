extends Node
## 성장 선택을 관리합니다.
## - 부모: parent_choice_every(5) 레벨마다 체력·공격·방어·속도 방향에서 "다음 단계" 1장씩, 총 4장
## - 아기: baby_choice_every(10) 레벨마다 공격·보호·속도 방향에서 1장씩, 총 3장
## - 같은 레벨에 둘 다 해당하면 한 화면에 함께 보여 줌
## - 쓰러진 쪽의 카드는 나오지 않음 (부모가 쓰러진 뒤에는 아기 카드만)
## - 고른 효과는 각자의 스탯 복사본에 적용되므로 전환 뒤에도 그대로 유지됨
## - "공격형" 칸에는 무기 카드가 나옴: 아직 없는 무기(새 무기) 또는 가진 무기의 다음 레벨 중 무작위 1장
##   (부모는 공격형을 2번 고른 뒤 세 번째에는 유산 "마지막 외침" 카드가 나옴)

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
## 유산 "마지막 외침" (부모 공격형 세 번째 선택)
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


## ExperienceSystem 이 레벨업 때 부릅니다.
func request_choice(new_level: int) -> void:
	if _parent_due(new_level) or _baby_due(new_level):
		_pending_levels.append(new_level)
		# 레벨업은 보석을 줍는 물리 처리 도중에 일어나므로, 창은 한 박자 뒤에 엽니다.
		call_deferred("_open_next")


func _parent_due(lv: int) -> bool:
	return lv % config.parent_choice_every == 0


func _baby_due(lv: int) -> bool:
	return lv % config.baby_choice_every == 0


## 대기 중인 성장 선택을 하나 엽니다.
func _open_next() -> void:
	if level_up_ui == null or level_up_ui.is_open or _pending_levels.is_empty():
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


## 공격형 칸 카드: 부모의 세 번째 공격형 선택이면 유산, 아니면 무작위 무기 카드
func _attack_card(owner: UpgradeData.Owner) -> UpgradeData:
	var character: CharacterBase = GameManager.parent if owner == UpgradeData.Owner.PARENT else GameManager.baby
	if owner == UpgradeData.Owner.PARENT and _attack_picks.get(owner, 0) == 2 and not character.specials.has("legacy_shout"):
		return load(SHOUT_LEGACY)
	var choices: Array[WeaponData] = []
	for w in weapons.values():
		if w.owner == owner and character.get_weapon_level(w) < w.max_level():
			choices.append(w)
	if choices.is_empty():
		return _heal_card(owner, UpgradeData.Branch.ATTACK)
	return make_weapon_card(choices.pick_random(), character)


## 무기 카드 만들기 (다음 레벨의 설명을 보여 줌)
func make_weapon_card(w: WeaponData, character: CharacterBase) -> UpgradeData:
	var next_level := character.get_weapon_level(w) + 1
	var card := UpgradeData.new()
	card.title = w.title
	card.description = w.descriptions[next_level - 1]
	card.owner = w.owner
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


## 방향별로 받은 단계 (테스트·화면 표시용). 공격형은 고른 횟수.
func get_taken_tier(owner: UpgradeData.Owner, branch: UpgradeData.Branch) -> int:
	if branch == UpgradeData.Branch.ATTACK:
		return _attack_picks.get(owner, 0)
	return _taken.get(_key(owner, branch), 0)

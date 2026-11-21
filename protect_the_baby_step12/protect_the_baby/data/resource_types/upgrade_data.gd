class_name UpgradeData
extends Resource
## 성장 능력 하나를 담는 "데이터 틀"입니다.
## "누구에게 / 어떤 방향의 몇 단계이고 / 어떤 수치를 / 얼마나" 바꾸는지만 적습니다.
## 효과를 실제로 적용하는 코드는 scenes/systems/upgrade_manager.gd 한 곳에 있습니다.
##
## 새 능력을 추가하려면:
## 1) data/upgrades/ 의 비슷한 .tres 를 복제해서 값을 바꾸고
## 2) upgrade_manager.gd 맨 위 UPGRADE_FILES 목록에 경로를 한 줄 추가합니다.

## 누구의 성장인가
enum Owner { PARENT, BABY }
## 성장 방향 (부모: 체력·공격·방어·속도 / 아기: 공격·보호·속도)
enum Branch { HEALTH, ATTACK, DEFENSE, GUARD, SPEED }
## 효과 종류
enum Effect {
	ADD,      ## 수치에 더하기 (예: 최대 HP +25)
	MULTIPLY, ## 수치에 곱하기 (예: 공격력 ×1.3)
	HEAL,     ## HP 회복 (value = 최대 HP 대비 비율)
	SPECIAL,  ## 특별한 동작 (부모의 사랑 등). special_id 로 구분
	WEAPON,   ## 무기 얻기 / 무기 레벨 올리기. special_id = 무기 id
}

@export var title: String = ""             ## 카드 제목
@export_multiline var description: String = "" ## 카드 설명
@export var owner: Owner = Owner.PARENT
@export var branch: Branch = Branch.HEALTH
@export var tier: int = 1                  ## 같은 방향 안에서 몇 단계인지 (1부터)
@export var effect: Effect = Effect.ADD
@export var stat: String = ""              ## 바꿀 수치 이름 (CharacterStats 의 변수 이름)
@export var value: float = 0.0             ## 변화량
@export var special_id: String = ""        ## SPECIAL 일 때 어떤 동작인지
@export var is_parents_love: bool = false        ## 부모가 쓰러질 때 발동하는 "부모의 사랑" 카드인가


## 방향 이름 (화면 표시용)
static func branch_name(b: Branch) -> String:
	match b:
		Branch.HEALTH: return "체력형"
		Branch.ATTACK: return "공격형"
		Branch.DEFENSE: return "방어형"
		Branch.GUARD: return "보호형"
		Branch.SPEED: return "속도형"
	return "?"

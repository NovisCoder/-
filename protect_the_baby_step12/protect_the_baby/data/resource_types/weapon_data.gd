class_name WeaponData
extends Resource
## 무기 하나의 데이터입니다. 무기는 Lv 1 ~ 5 까지 오르고, 레벨마다 값이 다릅니다.
## 아래 목록(Packed...Array)의 첫 칸이 Lv 1, 다섯 번째 칸이 Lv 5 입니다.
## 숫자는 data/weapons/*.tres 를 클릭해 인스펙터에서 바꾸세요.
##
## 피해 = 캐릭터 공격력 × damage_factor (그래서 레벨업 자동 상승이 무기에도 적용됩니다)

@export var id: String = ""                ## 코드에서 부르는 이름 (예: "p_fan")
@export var title: String = ""             ## 카드에 보이는 이름
@export var owner: UpgradeData.Owner = UpgradeData.Owner.PARENT
@export var color: Color = Color.WHITE     ## 투사체 색
## 이 무기의 동작 스크립트 (scenes/weapons/). 기본 공격은 비워 둠 (캐릭터가 직접 쏨)
@export var weapon_script: Script

## 레벨별 카드 설명 (Lv 1 = 처음 얻을 때)
@export var descriptions: PackedStringArray = []
## 레벨별 피해 배율 (캐릭터 공격력에 곱함)
@export var damage_factor: PackedFloat32Array = []
## 레벨별 공격 주기 (초)
@export var cooldown: PackedFloat32Array = []
## 레벨별 개수 (발 수, 별 수, 비눗방울 수 등)
@export var count: PackedInt32Array = []
## 레벨별 "세기" (무기마다 뜻이 다름: 관통 수, 튕김 수, 폭발 반지름, 울음 반지름 등)
@export var power: PackedFloat32Array = []


func max_level() -> int:
	return descriptions.size()


## 레벨에 맞는 값 꺼내기 (lv 는 1부터)
func at(list, lv: int):
	if list.is_empty():
		return 0
	return list[clampi(lv, 1, list.size()) - 1]

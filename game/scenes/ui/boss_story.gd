extends RefCounted
## Two sequences per encounter. Roles: 0 narration, 1 parent, 2 baby, 3 Frodo, 4 boss.

const SCENES := {
	"malaria_boss": {
		"key": "mosquito",
		"warning": [
			[0, "바람이 멎었는데도, 물웅덩이 옆 풀잎만 달달 떨렸어요."],
			[2, "으응? [color=#9b5449]아기가 두 귀를 쫑긋 세워요.[/color]"],
			[1, "윙윙 소리가 들리지? 프로도가 바라보는 쪽으로 가 보자."],
		],
		"encounter": [
			[0, "두 장의 날개가 햇빛을 가르며 번쩍 펼쳐졌어요."],
			[4, "윙! 이 풀밭에선 나보다 빠른 친구는 없어."],
			[1, "말라리아 모기다! 정면을 피해서 빈 곳으로 움직이자, 아가야."],
		],
	},
	"hfmd_encounter_boss": {
		"key": "hfmd",
		"warning": [
			[0, "빈 놀이방에서 동그란 장난감 하나가 저절로 데굴데굴 굴러 나왔어요."],
			[3, "멍! [color=#9b5449]프로도가 장난감 너머를 향해 짖어요.[/color]"],
			[1, "장난감은 여기 두고, 남은 발자국을 따라가 보자."],
		],
		"encounter": [
			[2, "아! 저어! [color=#9b5449]아기가 살구색 점이 반짝이는 곳을 가리켜요.[/color]"],
			[4, "내가 먼저 왔으니 이 놀이터는 내 거야!"],
			[1, "수족구 바이러스다. 다가올 때 옆으로 비켜서자."],
		],
	},
	"tobacco_boss": {
		"key": "smoke",
		"warning": [
			[0, "카페 앞 바람개비가 돌아가고, 빈 의자 뒤로 가느다란 연기가 스며들었어요."],
			[2, "으… [color=#9b5449]아기가 얼굴을 찡그리고 부모를 올려다봐요.[/color]"],
			[1, "공기가 답답하구나. 프로도, 연기가 피어나는 곳을 찾자."],
		],
		"encounter": [
			[0, "보랏빛 연기가 가로등을 감싸며 커다란 얼굴을 만들었어요."],
			[4, "후우… 이 골목을 내 연기로 가득 채울 테다."],
			[1, "연기 덩어리가 곧장 날아와. 넓게 돌아서 피하자!"],
		],
	},
	"rsv_boss": {
		"key": "rsv",
		"warning": [
			[0, "등불 사이로 푸른 솜털이 하나씩 날아와 발밑에서 작은 원을 그렸어요."],
			[3, "멍? [color=#9b5449]프로도가 코를 킁킁거리다 길 건너를 바라봐요.[/color]"],
			[1, "솜털이 오는 쪽을 살펴보자. 프로도, 우리 곁에 붙어 있어."],
		],
		"encounter": [
			[0, "푸른 안개 속에서 두 눈이 번쩍 뜨이더니, 솜털이 한 덩어리로 뭉쳤어요."],
			[4, "내 안개 속에서는 너희도 길을 잃을걸."],
			[1, "RSV 바이러스다. 눈을 떼지 말고, 우리 셋이 가까이 움직이자."],
		],
	},
	"pneumonia_boss": {
		"key": "pneumonia",
		"warning": [
			[0, "집으로 가는 길에 등불이 하나씩 어두워지고, 정원 끝에 자줏빛 구름이 내려앉았어요."],
			[2, "아우! [color=#9b5449]아기가 부모 쪽으로 한 걸음 다가와요.[/color]"],
			[1, "집에 가는 길이야. 프로도와 함께 어디서 구름이 오는지 살펴보자."],
		],
		"encounter": [
			[0, "구름이 두 갈래로 갈라지며 뾰족한 왕관과 부릅뜬 눈이 드러났어요."],
			[4, "이 길의 마지막 등불도 내가 삼켜 버리겠다!"],
			[1, "폐렴 바이러스다. 달려들면 비켜서고, 길이 열리는 순간을 노리자."],
		],
	},
}


static func make_beats(art_key: String, boss_name: String, parent_name: String, phase: String) -> Array[Dictionary]:
	var beats: Array[Dictionary] = []
	for line: Array in SCENES[art_key][phase]:
		var role: int = line[0]
		var speakers := ["이야기", parent_name, "아기", "프로도", boss_name]
		var beat := {"speaker": speakers[role], "text": line[1], "voice": mini(role, 3)}
		if role == 3:
			beat["art"] = "frodo_happy"
		elif role == 4:
			beat["art"] = art_key
		beats.append(beat)
	return beats


static func backdrop(art_key: String, phase: String) -> String:
	return "res://assets/art/first/boss_story_%s_%s.jpg" % [SCENES[art_key].key, phase]

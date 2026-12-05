extends RefCounted
## 대화 한 줄(beat)에 맞는 목소리 파일을 찾아 줍니다.
## 대사 글자에서 [color]…[/color] 지문과 꾸밈 태그를 지운 "말한 부분"으로 찾습니다.
## 부모 대사는 아빠(dad_)·엄마(mom_) 목소리를 따로 녹음했습니다.
## 아기·프로도는 말 대신 옹알이·짖는 소리 효과음을 씁니다.
## 대사를 고치면 이 표와 목소리 파일도 함께 바꿔야 합니다 (test_step26 이 빠진 목소리를 찾아 냄).

const VOICE_DIR := "res://assets/audio/voice/"
const SFX_DIR := "res://assets/audio/sfx/"

const NARRATION := {
	"바람이 멎었는데도, 물웅덩이 옆 풀잎만 달달 떨렸어요.": "nr_mosquito_w",
	"두 장의 날개가 햇빛을 가르며 번쩍 펼쳐졌어요.": "nr_mosquito_e",
	"빈 놀이방에서 동그란 장난감 하나가 저절로 데굴데굴 굴러 나왔어요.": "nr_hfmd_w",
	"카페 앞 바람개비가 돌아가고, 빈 의자 뒤로 가느다란 연기가 스며들었어요.": "nr_smoke_w",
	"보랏빛 연기가 가로등을 감싸며 커다란 얼굴을 만들었어요.": "nr_smoke_e",
	"등불 사이로 푸른 솜털이 하나씩 날아와 발밑에서 작은 원을 그렸어요.": "nr_rsv_w",
	"푸른 안개 속에서 두 눈이 번쩍 뜨이더니, 솜털이 한 덩어리로 뭉쳤어요.": "nr_rsv_e",
	"집으로 가는 길에 등불이 하나씩 어두워지고, 정원 끝에 자줏빛 구름이 내려앉았어요.": "nr_pneumonia_w",
	"구름이 두 갈래로 갈라지며 뾰족한 왕관과 부릅뜬 눈이 드러났어요.": "nr_pneumonia_e",
	"그렇게 강아지는 ‘프로도’라는 이름을 얻게 되었어요.": "nr_frodo_name",
}
const PARENT := {
	"왜 그래, 아가야? 어디서 무슨 소리가 들려?": "intro_1",
	"강아지가 도움이 필요한가 봐. 아가야, 같이 가서 구해 줄까?": "intro_2",
	"저기 숨어 있었구나. 얼음 기운을 피해서 강아지에게 길을 열어 주자!": "found_1",
	"강아지야! 어서 이리 와. 우리랑 같이 가자!": "reunion_1",
	"그럼 앞으로 우리 강아지를 뭐라고 불러 줄까? 음… 프로도? 프로도가 좋겠다!": "reunion_2",
	"윙윙 소리가 들리지? 프로도가 바라보는 쪽으로 가 보자.": "mosquito_w",
	"말라리아 모기다! 정면을 피해서 빈 곳으로 움직이자, 아가야.": "mosquito_e",
	"장난감은 여기 두고, 남은 발자국을 따라가 보자.": "hfmd_w",
	"수족구 바이러스다. 다가올 때 옆으로 비켜서자.": "hfmd_e",
	"공기가 답답하구나. 프로도, 연기가 피어나는 곳을 찾자.": "smoke_w",
	"연기 덩어리가 곧장 날아와. 넓게 돌아서 피하자!": "smoke_e",
	"솜털이 오는 쪽을 살펴보자. 프로도, 우리 곁에 붙어 있어.": "rsv_w",
	"RSV 바이러스다. 눈을 떼지 말고, 우리 셋이 가까이 움직이자.": "rsv_e",
	"집에 가는 길이야. 프로도와 함께 어디서 구름이 오는지 살펴보자.": "pneumonia_w",
	"폐렴 바이러스다. 달려들면 비켜서고, 길이 열리는 순간을 노리자.": "pneumonia_e",
}
const BOSS := {
	"어서 와. 내 차가운 바람을 지나갈 수 있을까?": "bs_flu",
	"윙! 이 풀밭에선 나보다 빠른 친구는 없어.": "bs_mosquito",
	"내가 먼저 왔으니 이 놀이터는 내 거야!": "bs_hfmd",
	"후우… 이 골목을 내 연기로 가득 채울 테다.": "bs_smoke",
	"내 안개 속에서는 너희도 길을 잃을걸.": "bs_rsv",
	"이 길의 마지막 등불도 내가 삼켜 버리겠다!": "bs_pneumonia",
}
## 아기 옹알이·프로도 짖음 (효과음 파일)
const SOUNDS := {
	"으… 아부?": "baby_curious",
	"으응?": "baby_curious",
	"아우! 아아!": "baby_happy",
	"아우! 우아!": "baby_happy",
	"아! 저어!": "baby_point",
	"으…": "baby_uneasy",
	"아우!": "baby_startled",
	"…멍! 멍!": "bark_distant",
	"멍! 멍멍…": "bark_distant",
	"멍!": "bark_alert",
	"멍?": "bark_curious",
	"왈! 왈왈!": "bark_happy",
	"끼잉…": "bark_whine",
}


## 화면에 보이는 대사에서 소리 내어 말하는 부분만 남깁니다.
static func spoken(text: String) -> String:
	var regex := RegEx.create_from_string("\\[color[^\\]]*\\].*?\\[/color\\]")
	var plain := regex.sub(text, "", true)
	plain = RegEx.create_from_string("\\[[^\\]]*\\]").sub(plain, "", true)
	return RegEx.create_from_string("\\s+").sub(plain, " ", true).strip_edges()


## beat 에 맞는 소리 파일 경로. 없으면 빈 문자열. is_dad: 부모가 아빠인가
static func path_for(beat: Dictionary, is_dad: bool) -> String:
	if beat.get("silent", false):
		return ""
	var line := spoken(beat.get("text", ""))
	if line.is_empty():
		return ""
	if NARRATION.has(line):
		return VOICE_DIR + NARRATION[line] + ".mp3"
	if PARENT.has(line):
		return VOICE_DIR + ("dad_" if is_dad else "mom_") + PARENT[line] + ".mp3"
	if BOSS.has(line):
		return VOICE_DIR + BOSS[line] + ".mp3"
	if SOUNDS.has(line):
		return SFX_DIR + SOUNDS[line] + ".mp3"
	return ""


## 오프닝 장면 번호(0부터)의 나레이션
static func opening_path(index: int) -> String:
	return VOICE_DIR + "op_%02d.mp3" % (index + 1)

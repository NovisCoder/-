extends RefCounted
## 선택 로비 에셋 자리 (힉스필드 결과물을 받을 경로). 파일을 이 경로에 넣으면 자동으로 쓰고,
## 없으면 자리 표시(이름이 적힌 빈 판)만 보여 줍니다. 임시 그림은 쓰지 않습니다.
## 파일 규격은 game/assets/lobby/README.md 를 참고하세요.

const DIR := "res://assets/lobby/"
const BACKGROUND := "res://assets/art/nursery_reference.jpg"
const PORTRAITS := {
	"dad": DIR + "portrait_dad.png",
	"mom": DIR + "portrait_mom.png",
	"son": DIR + "portrait_son.png",
	"daughter": DIR + "portrait_daughter.png",
}
const CARD_FRAME := DIR + "card_frame.png"
const SELECTED_MARK := DIR + "selected_mark.png"


## 파일이 있고(가져오기 완료) 텍스처로 읽히면 반환, 아니면 null
static func texture(path: String) -> Texture2D:
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


static func file_name(path: String) -> String:
	return path.get_file()

static func appearance_key(role: String, variant: int) -> String:
	return role if variant == 0 else "%s%d" % [role, variant]


static func portrait_path(key: String) -> String:
	return PORTRAITS.get(key, "res://assets/art/first/%s_portrait.png" % key)

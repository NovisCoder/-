extends RefCounted
## 테스트가 실제 플레이 저장 파일(user://save.cfg)을 절대 건드리지 않도록 하는 도우미.
##
## 모든 test_step*.gd 의 _initialize() 첫 줄에서 isolate() 를 부릅니다.
## - 게임 코드가 실행되기 전에 SaveManager.save_path 를 테스트 전용 파일로 바꿉니다.
##   이후 finish_run()·reset_all()·결과 화면 이동이 저장하더라도 모두 테스트 파일에만 씁니다.
## - 테스트 파일을 지우고 다시 불러와, 메모리의 기록 값도 0 으로 시작합니다.
##   (파일이 없으면 SaveManager.load_data() 는 값만 0 으로 바꾸고 디스크에는 쓰지 않음)
## - 실제 저장 파일은 읽지도 쓰지도 지우지도 않습니다.
## 테스트가 중간에 실패하거나 멈춰도, 경로가 이미 바뀐 뒤라 실제 파일은 바뀌지 않습니다.

const REAL_SAVE_PATH := "user://save.cfg"
const TEST_PREFIX := "user://test_save_"


static func isolate(tree: SceneTree, test_name: String) -> String:
	var path := TEST_PREFIX + test_name + ".cfg"
	var sm = tree.root.get_node_or_null("SaveManager")
	if sm == null:
		printerr("SAVE_GUARD: SaveManager 자동 로드를 찾지 못함")
		return ""
	if path == REAL_SAVE_PATH:
		printerr("SAVE_GUARD: 테스트 저장 경로가 실제 저장 파일과 같음")
		return ""
	var abs_path := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(abs_path)
	sm.save_path = path
	sm.load_data()
	return path

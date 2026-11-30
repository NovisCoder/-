# CLAUDE.md — 개발 규칙

이 파일은 개발 방식과 문서 위치만 다룹니다. **게임 규칙·수치는 여기에 쓰지 않습니다.** 기준 문서를 참조하세요.

## 문서 참조 (단일 기준)

| 문서 | 역할 |
| --- | --- |
| `docs/GDD.md` | 게임 설계·규칙·수치의 **단일 기준 문서** (예전 `GAME_DESIGN.md`) |
| `QA_RULES.md` | 확정된 핵심 게임 규칙과 AI 게임 디렉터 평가 기준 (`tools/qa_review.py` 가 읽음) |
| `CHANGELOG.md` | 버전별 변경 기록 (이 파일 하나만 유지) |
| `docs/BOT_METRICS.md` | 자동 플레이 봇 결과 JSON 스키마·재현성 비교 기준 |
| `docs/GAME_STATE.md` | 영역별 현재 구현 상태 (AI 디렉터 입력, main 기준. 브랜치 작업은 완료로 적지 않음) |
| `docs/ROADMAP.md`, `docs/TASKS.json` | 마일스톤, 과제 등록부 (미완료 과제는 재발행 금지) |
| `docs/QUALITY_GATE.md`, `docs/ART_DIRECTION.md` | 영역별 품질 기준, 아트 방향·미확정 사항 |
| `docs/DECISIONS.md`, `docs/AI_BUDGET.md` | 사용자 승인/AI 자율 권한, 비용·자동 실행 제한 |
| `game/README.md` | 단계별 개발 기록 (과거 이력) |

- 기획 내용(`docs/GDD.md`, `QA_RULES.md`의 규칙)은 GPT 게임 디렉터 검토 없이 변경하지 않습니다. 변경이 필요하면 제안으로 보고합니다.
- 실제 코드가 동작의 진실 원천이며, 문서와 코드가 다르면 임의로 맞추지 말고 차이를 보고합니다.

## 역할 분담

| 담당 | 역할 |
| --- | --- |
| Claude Code (이 파일) | 메인 기능 구현, 씬(`.tscn`)·스크립트(`.gd`) 수정, 로컬 실행·테스트, 에러 디버깅 |
| Codex (`AGENTS.md`) | 코드·성능·버그 감사와 리뷰 리포트 (지시 없이 Claude 코드를 덮어쓰지 않음) |
| GPT 게임 디렉터 | 게임성 평가, 기획·명세 (`docs/GDD.md`, `QA_RULES.md`) |
| 사용자 | 최종 결정, Push·PR·병합 승인 |

- Codex 리뷰 지적은 그대로 반영하지 않고 검토한 뒤, 동의하지 않으면 근거를 남깁니다.
- GitHub PR 자동 리뷰는 최종 병합 전 품질 검증용이며, 평소 구현·디버깅은 로컬에서 합니다.

## Godot 작업 원칙

- 노드 구조와 시그널 연결의 무결성을 최우선으로 유지합니다.
  - 노드 이름·경로를 바꾸면 그 노드를 참조하는 `get_node`/`$경로`/`%고유이름`, `.tscn` 의 `[connection]` 항목을 모두 함께 확인합니다.
  - 코드에서 연결한 시그널은 대상이 먼저 사라질 수 있으면 해제하거나 `CONNECT_ONE_SHOT`/노드 수명에 맞춰 연결합니다.
  - `.tscn` 을 직접 편집할 때 `ext_resource` id·`uid`·노드 `parent` 경로가 어긋나지 않게 합니다.
- 코드·씬을 수정한 뒤에는 반드시 컴파일·런타임 에러가 없는지 확인합니다.
  - 최소: `<godot> --headless --path game --editor --quit` 출력에 `SCRIPT ERROR`/`Parse Error` 가 없을 것
  - 기능 변경: 관련 `test_step*.gd` 와 봇 1회 실행 (위 "테스트" 참고). Godot MCP 가 연결되어 있으면 실행·로그 확인에 사용합니다.
  - 확인하지 못했으면 "미검증"으로 보고합니다.
- 바이너리 에셋(이미지·사운드·폰트), `.import`, `game/.godot/`, 빌드 결과물, 임시 파일은 수정하지 않습니다. 스크립트와 씬 위주로 작업합니다.

## 저장소 구조

| 경로 | 내용 |
| --- | --- |
| `game/` | Godot 4.7.2 프로젝트 (`game/project.godot`). 경로는 버전과 무관하게 고정 |
| `game/tests/` | 자동 테스트 `test_step01~15.gd`, 플레이 봇 `bot_playthrough.gd` |
| `tools/run_godot_tests.sh` | CI용 테스트 실행기 (PASS/FAIL·SCRIPT ERROR·시간 초과 판정) |
| `tools/qa_review.py` | AI 게임 디렉터 평가 스크립트 |
| `.github/workflows/godot-qa.yml` | 기본 QA: PR·main push·수동 실행 |
| `.github/workflows/game-ai-review.yml` | AI 평가: 수동 실행과 별도 유료 승인. 기본 QA와 분리 |
| `tools/dev_agent.py`, `tools/task_registry.py`, `tools/run_ledger.py` | 자동 개발 파이프라인 공통 엔진 (게임 고유 값 하드코딩 금지). 과제별 영구 실행 기록은 GitHub Issue(label `studio-task-ledger`) |
| `tools/quality_gate.sh` | 자동 개발 결과 필수 검증: SCRIPT ERROR·전체 테스트·같은 시드 봇 재현성 (기존 QA 재사용) |
| `studio.config.json` | 게임별 설정: 테스트 명령, 허용·보호·규칙 민감 경로, 한도, 실행 정책 |
| `.github/workflows/claude-developer.yml` | 자동 개발: 수동 실행만, 기본 dry-run, 실제 Claude 호출 비활성 |

## 버전 관리

- 버전은 폴더 이름이 아니라 **Git 태그**(`v0.1.0`, `v0.2.0` …)로 관리합니다.
- 배포 빌드(`build/`, `ProtectTheBaby_v*_Windows/`, `*.exe`, `*.pck`)는 커밋하지 않습니다.

## Git 작업 원칙

- `main` 에 직접 커밋하지 않습니다. 작업 브랜치(`feat/…`, `fix/…`, `chore/…`)에서만 수정합니다.
- 로컬 커밋까지만 진행합니다. **Push와 PR 생성은 사용자가 GitHub Desktop에서** 수행합니다.
- 사용자 승인 없이 원격 저장소에 변경사항을 올리지 않습니다.
- 정상 검증(Godot QA 통과)이 끝나기 전에는 `main` 에 반영하지 않습니다.
- API 키·토큰·`.env` 등 비밀정보는 커밋하지 않습니다. 비밀은 GitHub Secrets(`OPENAI_API_KEY`)로만 사용합니다.

## 테스트

- 로컬 (Godot 4.7.2 콘솔 실행 파일 필요), 저장소 루트에서:
  - 전체: `bash tools/run_godot_tests.sh <godot 실행 파일> game`
  - 개별: `<godot> --headless --path game -s res://tests/test_step01.gd`
  - 봇: `<godot> --headless --fixed-fps 60 --path game -s res://tests/bot_playthrough.gd` (환경 변수 `SEED` 로 시드 고정, `BOT_OUT=<절대 경로>.json` 이면 결과 JSON 저장)
  - 봇 결과 검증·집계: `python3 tools/bot_metrics.py finalize|aggregate|compare|repro-summary|selftest`
  - CI: Actions → Godot project QA → Run workflow → `run_bot` 체크, `bot_seeds` (기본 1~10)
  - 재현성: 같은 화면에서 `run_repro` 체크, `repro_seeds` (기본 1,2,3) — 같은 시드 2회 실행 비교
  - 게임 코드에서 실제 시계(`Time.get_ticks_*`)로 게임 동작을 정하거나, 연출에 전역 난수를 쓰지 않습니다 (시드 재현성)
- 도구 전체 테스트(모킹, 네트워크·유료 호출 없음, git 필요): `python3 -m unittest discover -s tools -p "test_*.py"`
- AI 평가(`tools/qa_review.py`): 테스트 `python3 -m unittest discover -s tools -p "test_qa_review.py"`, 비용 없이 입력 확인 `python3 tools/qa_review.py --dry-run --base <커밋>`. 실제 유료 API 호출은 사용자 승인 후에만.
  봇 데이터는 `BOT_RESULTS_DIR`(시드별 JSON + bot-summary.json, 같은 커밋)만 사용하며, 없거나 실패·커밋 불일치면 API 를 부르지 않습니다 (`tools/review_bot_data.py`).
- 처음 실행 전 한 번: `<godot> --headless --path game --editor --import --quit`
- 기존 테스트는 FAIL이 있어도 종료 코드 0이므로, 결과는 반드시 출력의 `PASS`/`FAIL` 줄로 판단합니다.
- 테스트를 실행하지 못했으면 통과했다고 보고하지 않습니다. "미검증"으로 표시합니다.
- 새 `test_step*.gd` 는 `_initialize()` 첫 줄에서 `SaveGuard.isolate(self, "<이름>")` 를 불러 실제 저장 파일(`user://save.cfg`)과 분리합니다 (`game/tests/test_save_guard.gd`).

## 작업 범위

- 요청된 작업만 수행합니다. 게임 기능·콘텐츠 추가는 별도 요청이 있을 때만 합니다.
- 파일 이동 시 Godot 리소스 경로(`res://`, `uid://`)가 깨지지 않도록 `.uid`·`.import` 파일을 함께 옮깁니다.

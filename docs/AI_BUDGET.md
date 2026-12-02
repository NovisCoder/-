# AI_BUDGET — 비용과 자동 실행 제한

| 항목 | 현재 정책 |
| --- | --- |
| OpenAI 호출 | 1회 실행당 최대 1번, 자동 재시도 없음, 같은 커밋 평가 Issue 있으면 생략(`--force` 시 기존 Issue 갱신) |
| 입력/출력 | 입력 30,000자(지시 포함) / 출력 2,500토큰. 배정 순서: 봇 요약(≤6,000) → 상태 문서(≤7,000) → 코드 diff(나머지) |
| 실행 시점 | 수동 실행만. 기본 dry-run. 유료 디렉터 호출은 저장소 소유자가 기본 브랜치에서 새로 실행하고 `approve_paid_call`을 체크한 경우에만 허용 |
| 봇 측정 | 같은 커밋 결과 재사용, 없으면 시드 1,2,3. dry-run·이미 평가된 커밋은 측정 안 함 (GitHub Actions 시간만 사용) |
| 사용량 기록 | 실제 입력·출력 토큰을 실행 요약과 Issue 에 기록 |
| 비활성 | 자동 반복 실행, Claude API 호출, 자동 병합 (AUTO-04~05 예정) |
| 월 예산 상한 | **미정 — 사용자 결정 필요** (`DECISIONS.md` `budget_change`) |

### 개발 과제 승인

1. `Autonomous Developer (AUTO-04)`를 기본 브랜치에서 `dry_run`으로 실행한다. 계획 실행 ID를 입력한다.
2. 계획 실행의 `director-task` 결과물에서 과제 ID, 변경 범위와 완료 조건을 검토한다. dry-run Summary에 표시된 기준 커밋과 승인 코드를 확인한다.
3. 저장소 소유자가 같은 기본 브랜치에서 새 실행을 시작하고 같은 계획 실행 ID와 에이전트를 선택한다. 승인 코드를 입력하고 `dry_run`을 해제한다. 사용자 승인과 예산 조건이 갖춰지기 전에는 실제 Claude가 차단된다.

승인 코드는 저장소, 기준 커밋, 과제 명세, 에이전트를 묶는다. 조건이 바뀌면 새 계획과 승인이 필요하다. 실행 기록에 과제가 등록되면 품질 검증이 실패한 경우에도 다시 사용할 수 없다.

GitHub Actions의 `Task approval integration (no paid calls)`에서 테스트 과제로 승인 코드 발급, 1회 실행, 재사용 거절을 확인할 수 있다. 임시 Git 저장소와 모의 에이전트·GitHub를 사용하며, 모델 키나 계획 실행 ID를 요구하지 않는다. 관련 파일의 PR에서 자동 실행되며 Actions 화면에서 수동 실행할 수도 있다.

### 모델 호출 없이 과제 등록

1. 저장소 소유자가 **Actions → Register development task (no model calls) → Run workflow**를 열고 기본 브랜치 `main`을 고른다.
2. `task_json`에 검토할 명세 한 건을 입력한다. 아래 예시의 ID, 목표, 범위, 검증 조건을 실제 과제에 맞게 수정한다.
3. 실행이 성공하면 실행 URL 끝의 숫자를 복사한다. **Autonomous Developer (AUTO-04) → Run workflow**에서 `main`, `agent: mock`, `dry_run: true`를 선택하고 그 번호를 `plan_run_id`에 넣는다. Summary의 기준 커밋과 승인 코드는 앞 절의 절차로 검토한다.

등록은 과제 결과물만 저장한다. 실행 기록과 변경 요청은 승인 이후의 별도 단계다. 핵심 규칙 변경으로 분류된 과제는 `approval_pending`에 머무른다. `requires_user_approval`은 핵심 결정의 검토 필요 여부이며, 모든 실행에 필요한 과제별 승인 코드는 별도로 적용된다.

```json
{
  "task_id": "GD-UX-901",
  "area": "UI/UX",
  "problem_evidence": ["HUD 도움말 문구가 길어 읽기 어렵다"],
  "goal": "HUD 도움말 문구를 짧고 명확하게 다듬는다",
  "priority": "P2",
  "player_experience": "도움말을 빠르게 읽을 수 있다",
  "scope": ["HUD 도움말 문구 편집"],
  "out_of_scope": ["전투 수치와 캐릭터 동작"],
  "done_criteria": ["도움말 문구를 확인할 수 있다"],
  "verification": ["Godot 씬 검사와 자동 테스트"],
  "prerequisites": [],
  "requires_user_approval": false,
  "decision_category": "ui_ux",
  "submission": "PR",
  "allowed_paths": ["game/scenes/ui/"],
  "forbidden_paths": []
}
```

### 무과금 로컬 아트 인계

`tools/art_handoff.py <manifest.json> <run-dir> --godot <Godot 콘솔 실행 파일>`은 완료된 결과물을 검수용 Godot ZIP으로 묶는다.

- 매니페스트의 `repo`와 `claude_repo`는 로컬 Git 저장소 경로다. `base`와 `claude_commit`은 적용 대상과 완료된 Claude 작업의 전체 SHA다.
- `assets`의 각 항목에 로컬 `source`, `game/assets/` 아래의 `target`, 힉스필드 `generation_id`, `reference_ids`, 파일 `sha256`을 적는다. `tests`에는 `test_step19`처럼 실행할 테스트 이름을 적는다.
- 별도 복사본에 완료 커밋을 적용한 뒤 에셋을 결합한다. 저장 파일이 분리된 폴더에서 Godot 가져오기와 테스트를 실행한다. 통과한 후보만 `review.zip`으로 전달한다.
- 같은 작업 폴더와 입력으로 다시 실행하면 `state.json` 및 ZIP 해시를 검사해 이전에 통과한 단계를 재사용한다. `--assemble-only`로 조립 후에 멈추고 재개를 시험할 수 있다. 입력을 바꾸면 새 작업 폴더를 사용한다.
- 이 단계의 입력은 이미 생성하거나 구현한 결과다. Claude Code 시작과 힉스필드 생성은 기존 승인 경로를 이용한다. GitHub 검수는 검수 PR에 올린 뒤 별도로 실행된다.

`tools/art_submission_ledger.py`는 아트 견적서의 파일 해시와 크레딧 한도를 승인 기록에 묶는다. 견적서는 `max_credits`와 `jobs`를 포함하며, 각 작업에 `quote_ref`, `credits`, `reference_ids`를 적는다. 운영자는 사용자 승인 후에만 견적서 해시로 `approve`한다. 실행 전에 `reserve`로 슬롯을 기록하고, 성공 응답의 작업 ID는 `record`로 저장한다. 응답이 불명확하면 기존 예약을 확인하며 같은 작업을 자동 제출하지 않는다. 원장은 외부 서비스 호출이나 결제를 실행하지 않는다.

검수 PR까지 진행하는 작업에서는 매니페스트의 `publication`에 `repository`, `base_branch`, `title`을 지정한다. 검수 브랜치 게시가 허용된 환경에서 `--publish`를 붙이면, 로컬 검수를 통과한 번들로 새 검수 브랜치를 만들고 draft PR을 연다. Git 푸시 인증과 PR 쓰기·Actions 조회 권한이 필요하다. 토큰 환경 변수를 우선 사용하고, 없으면 기존 Git 자격 증명 도우미에서 읽는다. 해당 커밋의 Godot QA가 끝날 때까지 기다리며, 시간 초과 후 재실행하면 이미 생성한 PR을 재사용한다.

비용 승인 원장을 연결하는 작업은 매니페스트의 `submission.plan`, `submission.ledger`에 파일 위치를 지정하고 에셋마다 `job_key`를 적는다. 인계 실행기는 기록된 생성 ID와 참조 ID가 일치하는 에셋만 가져온다.

통합 검증에서 승인된 짧은 Claude 작업을 직접 실행하려면 매니페스트에 `claude_task`의 `executable`, `target`, `prompt`를 지정하고 `--allow-claude`로 시작한다. 검증 모드는 Claude 구독으로 한 번만 호출하고, 도구를 끈 상태에서 받은 텍스트를 별도 Git 복사본의 에셋 문서로 적용한다. 응답 기록을 저장하면 재개 시 실제 모델 호출을 건너뛴다. 게임 파일 구현 작업에는 `target` 대신 `paths`로 수정 가능한 파일을 최대 12개 지정한다. Claude가 해당 파일 내용만 제안하고, 목록 밖의 변경을 차단한 뒤 자동으로 커밋한다. 이미 완료된 Claude 커밋도 입력으로 사용할 수 있다.

완료된 힉스필드 결과의 HTTPS 주소를 에셋의 `result_url`에 적으면 로컬 파일 복사 대신 직접 내려받아 생성 ID와 해시를 확인한다. 신규 이미지 요청과 재생성은 비용 승인 원장에 남긴다. 실행 로그로 Claude 프로세스, 다운로드, Godot 검수, 검수 PR 및 GitHub QA를 연결해 확인할 수 있다.

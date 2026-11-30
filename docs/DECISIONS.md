# DECISIONS — 승인 사항과 AI 의사결정 권한

## AI 자율 결정 가능 (과제 자동 발행 대상)
`bug_fix` 버그 수정 · `content_in_scope` 기존 기획 범위 내 콘텐츠 · `balance_tuning` 일반 밸런스 조정 · `ui_ux` UI/UX 개선 · `art_sound_draft` 아트·사운드 초안 기획 · `test_performance` 테스트·성능 개선

## 사용자 승인 필요 (자동 구현 대상 아님 → 별도 승인 요청)
`core_philosophy` 핵심 게임 철학 변경 · `core_rule_change` 주요 게임 규칙 변경 · `final_art_style` 최종 아트 스타일 확정 · `budget_change` 개발 예산 변경 · `paid_service` 유료 서비스 추가 · `release` 정식 출시

## 분류 원칙 (AUTO-03)
- GPT 가 반환한 `decision_category`·`requires_user_approval` 만으로 개발 권한을 주지 않는다.
- 자동 구현 후보 = AI 자율 분류 **이고** 승인 불필요 **이고** 목표·범위에 핵심 기획 충돌 신호(규칙·게임 오버 조건·핵심 기획·기준 문서·출시·유료·예산·최종 아트)가 없을 때만. 그 밖에 불명확하면 **승인 대기**.
- 자동 구현 후보도 현재는 **실행 권한 없음**(`execution_permitted: false`). 사용자가 직접 Claude 에게 전달한다.

## AUTO-04 요구사항 (실행 전 독립 검증)
- 과제 명세의 분류를 믿지 않고, 실제 브랜치 diff 로 변경 범위를 독립 검증한다: 변경 경로가 `scope` 안에 있고 `out_of_scope`·보호 경로(`QA_RULES.md`, `docs/GDD.md`, `docs/DECISIONS.md`, `docs/AI_BUDGET.md`, `.github/workflows/`, 비밀값·결제 관련)를 건드리지 않는지 확인.
- 게임 규칙 수치·상태 전환·게임 오버 조건 변경이 diff 에 보이면 승인 대기로 되돌린다.
- 테스트 전체 통과·실제 `save.cfg` 불변·봇 재현성(`QUALITY_GATE.md`) 확인 전에는 병합 후보로 올리지 않는다. 병합은 사용자 승인 사항.

## 승인 기록
| 날짜 | 결정 | 승인 |
| --- | --- | --- |
| 2026-11-21 | 프로젝트 경로 `game/`, 버전은 Git 태그 | 사용자·GPT |
| 2026-11-21 | 동행형 실시간 스왑을 핵심 방향으로 채택(구현은 검수 대기) | GPT 디렉터 |
| 2026-11-29 | AI 평가: 입력 30,000자·출력 2,500토큰, 수동 실행 기본 dry-run, 자동 재시도 없음 | GPT 디렉터 |
| 2026-11-29 | 자동 반복 실행·Claude API 호출·자동 병합은 비활성 (AUTO-04~05에서 결정) | GPT 디렉터 |
| 2026-11-30 | 게임 오버 조건: 아기 HP 0이면 부모 생존과 관계없이 즉시 게임 오버 (확정, "둘 다 쓰러져야 게임 오버" 폐기) | 사용자 |
| 2026-11-30 | 기준 문서 통합: 채팅 인수인계 문서(`GAME_DESIGN.md`)를 `docs/GDD.md`에 합쳐 단일 기준으로 유지. 루트 `GAME_DESIGN.md`는 안내 파일 (브랜치 `chore/docs-gdd-merge`) | 사용자 |
| 2026-11-30 | 작업 도구 이전: 채팅 대신 Claude Code(구현·테스트, `CLAUDE.md`)와 Codex(코드 감사·리뷰, `AGENTS.md`)로 개발. GPT는 디렉터 역할 유지 | 사용자 |
| 2026-11-30 | 공유 원칙: 어느 AI 채팅에서 내린 결정이든 저장소 문서(`docs/GDD.md`, 이 파일)에 기록해야 효력이 있음. 채팅 기록은 공유되지 않음 | 사용자 |

## 운영 원칙
- main 직접 커밋 금지, Push/PR/병합은 사용자가 GitHub Desktop·웹에서 수행.
- 문서와 코드가 다르면 코드가 진실이며 차이를 보고한다.

# DECISIONS — 승인 사항과 AI 의사결정 권한

## AI 자율 결정 가능 (과제 자동 발행 대상)
`bug_fix` 버그 수정 · `content_in_scope` 기존 기획 범위 내 콘텐츠 · `balance_tuning` 일반 밸런스 조정 · `ui_ux` UI/UX 개선 · `art_sound_draft` 아트·사운드 초안 기획 · `test_performance` 테스트·성능 개선

## 사용자 승인 필요 (자동 구현 대상 아님 → 별도 승인 요청)
`core_philosophy` 핵심 게임 철학 변경 · `core_rule_change` 주요 게임 규칙 변경 · `final_art_style` 최종 아트 스타일 확정 · `budget_change` 개발 예산 변경 · `paid_service` 유료 서비스 추가 · `release` 정식 출시

## 승인 기록
| 날짜 | 결정 | 승인 |
| --- | --- | --- |
| 2026-11-21 | 프로젝트 경로 `game/`, 버전은 Git 태그 | 사용자·GPT |
| 2026-11-21 | 동행형 실시간 스왑을 핵심 방향으로 채택(구현은 검수 대기) | GPT 디렉터 |
| 2026-11-29 | AI 평가: 입력 30,000자·출력 2,500토큰, 수동 실행 기본 dry-run, 자동 재시도 없음 | GPT 디렉터 |
| 2026-11-29 | 자동 반복 실행·Claude API 호출·자동 병합은 비활성 (AUTO-04~05에서 결정) | GPT 디렉터 |

## 운영 원칙
- main 직접 커밋 금지, Push/PR/병합은 사용자가 GitHub Desktop·웹에서 수행.
- 문서와 코드가 다르면 코드가 진실이며 차이를 보고한다.

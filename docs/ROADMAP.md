# ROADMAP — 개발 목표와 마일스톤

## 비전
AI Autonomous Game Studio. 사용자(Executive Producer)는 비전과 중요 결정만, GPT(총괄 게임 디렉터)는 평가·과제 선정, Claude(리드 개발자)는 구현. 재미·콘텐츠 깊이·그래픽·사운드·UX까지 개발 대상. 권한은 `DECISIONS.md`, 비용은 `AI_BUDGET.md`.

## 완료 (main 반영)
| 단계 | 내용 |
| --- | --- |
| Milestone 01 | `game/` 경로 고정, Godot QA CI, 테스트 자동 실행 |
| Milestone 02-A/B | 봇 JSON 측정(스키마 v2), 시드 재현성, 저장 파일 보호 |
| AUTO-01 | AI 평가 비용 최적화 (diff 입력, 30,000자/2,500토큰, 중복·dry-run) |
| AUTO-02 | 같은 커밋 봇 측정 연동 (PR #5, 병합 승인됨) |

## 진행 중 / 검수 대기
- 과제 등록부: `docs/TASKS.json` (미완료 과제와 중복 발행 금지)
- `feat/companion-swap`: 동행형 스왑 MVP — GPT 검수 대기 (완료 아님)
- AUTO-03: 자율 게임 디렉터 (상태 문서 + 과제 명세 1건 선정)

## 다음 (예정, 순서 변경 가능)
| 단계 | 내용 | 상태 |
| --- | --- | --- |
| AUTO-04 | 선정 과제를 Claude 작업으로 전달하는 흐름 | 📝 미구현 (자동 반복·Claude API 비활성) |
| AUTO-05 | 구현→평가→수정→재평가 반복, 자동 병합 정책 | 📝 미구현 |
| 게임 | 아기 단계 생존성, 성장 다양성, 정예·보스, 아트·사운드 초안 | 💡 GPT 과제 선정에 따름 |

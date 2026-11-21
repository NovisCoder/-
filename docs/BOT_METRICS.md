# 자동 플레이 봇 측정 — 결과 JSON 스키마 v2

봇(`game/tests/bot_playthrough.gd`)이 `BOT_OUT` 경로에 1회 실행당 JSON 1개를 씁니다.
검증·집계·재현성 비교는 `tools/bot_metrics.py` 가 합니다. 게임 규칙·수치는 `docs/GDD.md` 를 보세요.

## 공통 원칙
- **시간 기준:** 모든 `*_sec` 는 GameManager 게임 시계(`parent_time + baby_time`, 초). 일시정지(레벨업·슬픔 알림·유산 창)는 빠지고, 전환 슬로모션은 느려진 만큼 반영. 0.001초 단위로 기록.
- **측정할 수 없으면 null.** 0 과 null 은 다릅니다 (예: 한 번도 맞지 않음 → `time_to_first_baby_damage_sec = null`).
- **측정 코드는 게임 상태를 읽기만 하고 난수를 쓰지 않습니다.**
- **종료 원인:** `game_over` / `timeout`(43,200 물리 프레임) / `error`. `error` 실행은 모든 집계에서 제외.

## 필드

| 필드 | 형식 | 의미 |
| --- | --- | --- |
| `schema_version` | int | **2** |
| `run_id`, `seed`, `git_commit`, `godot_version` | | 실행 메타데이터 |
| `termination_reason` | str | game_over / timeout / error |
| `parent_survival_sec`, `baby_survival_sec`, `total_survival_sec` | num/null | 부모·아기·합계 생존 시간. 전환이 없으면 아기 = null |
| `parent_level_at_transition`, `final_level`, `kills` | int/null | |
| `inheritance` | str/null | 물려받은 유산 이름 (없거나 전환 없음 = null) |
| `baby_hp_at_transition` | num/null | 조작권 전환 순간 아기 HP (슬픔·부모의 사랑 적용 후) |
| `nearby_enemies_at_transition` | int/null | 전환 순간 아기 반경 300 안 살아 있는 적 수 |
| `time_to_first_baby_damage_sec` | num/null | 전환 → 첫 피격 |
| `error_message` | str/null | error 일 때만 |
| `grace_end_expected_sec` | num/null | **v2.** 설정값으로 계산한 예상 무적 종료 = 전환 시각 + `GameManager.transition_grace_time`(1.5) |
| `grace_end_observed_sec` | num/null | **v2.** 실제 관측한 무적 종료. 관측 못 하면 null (아래 참고) |
| `grace_end_observed_via` | str/null | `invincibility_zero` (무적 0 을 직접 봄) / `first_hit` (무적이 끝난 프레임에 바로 맞음) |
| `hit_at_grace_end` | bool/null | **v2.** 첫 피격이 예상 무적 종료 ±1 물리 프레임(+0.001초) 안. 판정 구간이 지나도록 안 맞으면 false, 그 전에 실행이 끝나면 null |
| `first_damage_after_grace_sec` | num/null | 첫 피격 − 예상 무적 종료 |
| `nearby_enemies_at_grace_end` | int/null | 게임 시계가 예상 무적 종료를 처음 넘긴 관측 프레임의 반경 300 적 수 |
| `weapons` | object | **v2.** `{"parent": [{"id","level"}…], "baby": […]}`. 첫 항목은 기본 공격(`p_shot`/`b_shot` = shot_level), 이후 얻은 순서 |
| `fixed_fps` | int/null | **v2.** 실행 시 지정한 FPS (`BOT_FIXED_FPS` 환경 변수. 워크플로가 `--fixed-fps` 에도 같은 값 사용) |
| `process_delta_fixed` | bool/null | **v2.** 실제 프레임 간격 검증 결과 (아래 참고) |
| `process_delta` | object | `samples`, `skipped`, `min`, `max` (시간 배율을 뺀 실제 process delta) |
| `events` | object | `parent_down_sec`, `control_transfer_sec`, `first_baby_damage_sec`, `baby_death_sec` |
| `frames`, `max_frames` | int | 봇이 처리한 물리 프레임 수 (일시정지 프레임 포함) |

v1 → v2 변경: `events.grace_end_sec` 삭제 (무적이 끝난 프레임에 바로 맞으면 관측되지 않아 대부분 null 이던 값). 예상/관측으로 분리. `fixed_fps` 는 명령줄 해석(엔진이 처리한 인자는 스크립트에 전달되지 않아 항상 null 이었음) 대신 환경 변수 사용. validator 는 v2 만 허용.

## 무적 종료 관측 방식
`CharacterBase._physics_process` 는 한 함수 안에서 무적을 줄이고 → 바로 접촉 피해를 확인합니다. 무적이 끝난 그 프레임에 적과 겹쳐 있으면 즉시 맞고 무적이 다시 걸리므로, 프레임 시작에 무적 값을 보는 것만으로는 0 을 볼 수 없습니다.
- 봇은 매 프레임(일시정지 아님) 시작에 무적이 0 이하인지 봅니다 → 보이면 `invincibility_zero`.
- 첫 피격 신호가 오면, 피해는 무적이 0 이하일 때만 들어가므로 그 프레임에 무적이 끝난 것 → `first_hit`.
- 둘 다 없으면(예: 무적이 끝나기 전에 시간 초과) null. 설정값으로 채우지 않습니다.

## 프레임 간격 검증 (`process_delta_fixed`)
설정값을 다시 읽는 것이 아니라, 엔진이 매 프레임 봇의 `_process(delta)` 에 실제로 넘긴 값을 측정합니다.
- 엔진은 프레임 시작 때의 `Engine.time_scale` 로 process delta 를 계산하므로 `delta / 배율` 이 실제 프레임 간격입니다.
- 배율이 프레임 도중 바뀐 프레임(전환 연출 시작·끝)과 엔진 첫 프레임은 제외(`skipped`).
- true = 표본 2개 이상, 모든 간격이 같고(차이 ≤ 1e-6초), `fixed_fps` 가 있으면 1/fixed_fps 와 같음(±1e-6초).
- CI 는 `finalize --require-fixed-delta` 로 true 가 아닌 실행을 error 로 처리합니다.

## 재현성 비교 (`compare`)
같은 시드로 2회 실행한 결과에서 비교하는 항목: 시드, 종료 원인, 부모·아기·합계 생존 시간, 레벨, 전환 시 레벨, 처치 수, 유산, 무기 목록, 부모 쓰러짐·전환·무적 종료 시 주변 적 수, 전환 시 아기 HP·최대 HP, 첫 피격 시각·피해량, 무적 종료(예상·관측·방법), `hit_at_grace_end`, 주요 이벤트 시각, 프레임 수.

비교하지 않는 항목: `run_id`, `git_commit`, `godot_version`, `finalize`, `process_delta`, `fixed_fps`, 파일 경로, CI 실행 ID.

**허용 오차와 근거:** 시간·실수는 **±0.002초**, 정수·문자열·불리언·무기 목록은 완전 일치.
- 봇은 시간을 0.001초 단위로 기록하므로, 결정적인 실행이면 값이 정확히 같습니다. 0.002초는 반올림 단위 하나만 흡수합니다.
- 한 물리 프레임이라도 어긋나면 시간이 1/60초(0.0167초), 슬로모션에서도 1/240초(0.0042초) 이상 달라지므로 0.002초 허용 오차로는 숨겨지지 않습니다.
- 어느 쪽이든 error 실행이면 재현 실패로 처리합니다.

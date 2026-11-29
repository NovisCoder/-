#!/usr/bin/env bash
# 자동 개발 결과용 필수 품질 검증 (AUTO-04). 기존 Godot QA 단계를 그대로 재사용합니다.
#   사용: bash tools/quality_gate.sh validate|tests|repro
#   환경 변수: GODOT (기본 godot), PROJECT_DIR (기본 game), REPRO_SEEDS (기본 "1"), BOT_FIXED_FPS (기본 60)
#
# validate : 리소스 가져오기 + SCRIPT ERROR/Parse Error/Failed to load script 검사 (godot-qa.yml 과 같은 판정)
# tests    : tools/run_godot_tests.sh (PASS/FAIL·SCRIPT ERROR·시간 초과 판정)
# repro    : 같은 시드로 봇 2회 실행 → tools/bot_metrics.py finalize/compare (godot-qa.yml repro-run 과 같은 절차)
#            봇은 게임 오버 때 user://save.cfg 를 쓰므로, 실제 저장 파일을 건드리지 않게
#            실행마다 임시 XDG_DATA_HOME 을 사용합니다 (Linux 러너 기준).
# 실패하면 0 이 아닌 종료 코드로 끝나며, 호출자(tools/dev_agent.py)는 PR 을 만들지 않습니다.
set -u

GODOT="${GODOT:-godot}"
PROJECT_DIR="${PROJECT_DIR:-game}"
FPS="${BOT_FIXED_FPS:-60}"
OUT_DIR="${GATE_OUT_DIR:-gate-results}"
export GIT_COMMIT="${GIT_COMMIT:-$(git rev-parse HEAD 2>/dev/null)}"
mkdir -p "$OUT_DIR"

if ! command -v "$GODOT" > /dev/null 2>&1 && [ ! -x "$GODOT" ]; then
  echo "FAIL gate: Godot 실행 파일을 찾지 못함 ($GODOT) → 미검증, 통과로 보지 않음"
  exit 2
fi

case "${1:-}" in
  validate)
    "$GODOT" --headless --path "$PROJECT_DIR" --editor --import --quit > "$OUT_DIR/import.log" 2>&1
    "$GODOT" --headless --path "$PROJECT_DIR" --editor --quit --verbose > "$OUT_DIR/validate.log" 2>&1
    if grep -Eiq 'SCRIPT ERROR|Parse Error|Failed to load script' "$OUT_DIR/validate.log"; then
      grep -Ei 'SCRIPT ERROR|Parse Error|Failed to load script' "$OUT_DIR/validate.log" | head -n 40
      echo "FAIL gate validate: 스크립트 파싱/로드 오류"
      exit 1
    fi
    echo "PASS gate validate"
    ;;
  tests)
    LOG_DIR="$OUT_DIR/test-logs" bash tools/run_godot_tests.sh "$GODOT" "$PROJECT_DIR"
    ;;
  repro)
    status=0
    for seed in ${REPRO_SEEDS:-1}; do
      for run in a b; do
        json="$OUT_DIR/seed-$seed-$run.json"
        log="$OUT_DIR/seed-$seed-$run.log"
        data_home="$(mktemp -d)"
        XDG_DATA_HOME="$data_home" SEED="$seed" BOT_OUT="$PWD/$json" BOT_RUN_ID="gate-$seed-$run" \
          timeout --kill-after=10 1200 "$GODOT" --headless --fixed-fps "$FPS" --path "$PROJECT_DIR" \
          -s res://tests/bot_playthrough.gd > "$log" 2>&1
        code=$?
        rm -rf "$data_home"
        python3 tools/bot_metrics.py finalize --json "$json" --log "$log" --exit-code "$code" \
          --seed "$seed" --run-id "gate-$seed-$run" --require-fixed-delta || status=1
      done
      python3 tools/bot_metrics.py compare --seed "$seed" --a "$OUT_DIR/seed-$seed-a.json" \
        --b "$OUT_DIR/seed-$seed-b.json" --out "$OUT_DIR/repro-seed-$seed.json" || status=1
    done
    if [ "$status" -ne 0 ]; then
      echo "FAIL gate repro: 같은 시드 2회 결과 불일치 또는 결과 검증 실패"
      exit 1
    fi
    echo "PASS gate repro"
    ;;
  *)
    echo "사용: bash tools/quality_gate.sh validate|tests|repro"
    exit 2
    ;;
esac

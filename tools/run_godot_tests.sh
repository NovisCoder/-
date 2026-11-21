#!/usr/bin/env bash
# CI용 Godot 자동 테스트 실행기.
#   사용: bash tools/run_godot_tests.sh [godot 실행 파일] [프로젝트 폴더]
#   예:   bash tools/run_godot_tests.sh godot game
#
# 기존 tests/test_step*.gd 는 SceneTree 스크립트이며 FAIL 이 있어도 종료 코드 0 으로 끝납니다.
# 그래서 이 스크립트가 출력의 PASS/FAIL 줄과 SCRIPT ERROR, 시간 초과를 직접 판정합니다.
# (game/tests/run_all.sh 는 사람이 보는 요약용으로 그대로 둡니다.)
set -u

GODOT="${1:-godot}"
PROJECT_DIR="${2:-game}"
PER_TEST_TIMEOUT="${PER_TEST_TIMEOUT:-300}"
LOG_DIR="${LOG_DIR:-test-logs}"
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"

mkdir -p "$LOG_DIR"
shopt -s nullglob
tests=("$PROJECT_DIR"/tests/test_step*.gd)
if [ "${#tests[@]}" -eq 0 ]; then
  echo "::error::$PROJECT_DIR/tests/test_step*.gd 를 찾지 못했습니다"
  exit 1
fi

total_pass=0
total_fail=0
broken=0

{
  echo "## Godot 자동 테스트"
  echo ""
  echo "| 테스트 | PASS | FAIL | 상태 |"
  echo "| --- | ---: | ---: | --- |"
} >> "$SUMMARY"

for t in "${tests[@]}"; do
  name="$(basename "$t")"
  log="$LOG_DIR/${name%.gd}.log"
  timeout --kill-after=10 "$PER_TEST_TIMEOUT" \
    "$GODOT" --headless --path "$PROJECT_DIR" -s "res://tests/$name" > "$log" 2>&1
  code=$?

  pass=$(grep -c '^PASS' "$log" || true)
  fail=$(grep -c '^FAIL' "$log" || true)
  errs=$(grep -c 'SCRIPT ERROR' "$log" || true)

  status="ok"
  if [ "$code" -eq 124 ] || [ "$code" -eq 137 ]; then
    status="timeout (${PER_TEST_TIMEOUT}s)"
  elif [ "$code" -ne 0 ]; then
    status="exit code $code"
  elif [ "$fail" -gt 0 ]; then
    status="FAIL"
  elif [ "$errs" -gt 0 ]; then
    status="SCRIPT ERROR x$errs"
  elif [ "$pass" -eq 0 ]; then
    status="결과 줄 없음"
  fi

  total_pass=$((total_pass + pass))
  total_fail=$((total_fail + fail))
  echo "$name: PASS $pass / FAIL $fail / $status"
  echo "| $name | $pass | $fail | $status |" >> "$SUMMARY"

  if [ "$status" != "ok" ]; then
    broken=$((broken + 1))
    echo "::error title=$name::$status"
    grep -E '^FAIL|SCRIPT ERROR|ERROR:' "$log" | head -n 20 || true
  fi
done

{
  echo ""
  echo "**합계:** 파일 ${#tests[@]}개, PASS $total_pass, FAIL $total_fail, 문제 있는 파일 $broken개"
} >> "$SUMMARY"
echo "TOTAL files=${#tests[@]} pass=$total_pass fail=$total_fail broken=$broken"

[ "$broken" -eq 0 ]

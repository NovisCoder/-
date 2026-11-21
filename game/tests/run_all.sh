#!/bin/sh
# 모든 자동 테스트 실행 (프로젝트 폴더에서):  sh tests/run_all.sh /경로/Godot실행파일
# Windows: Godot_v4.7.2-stable_win64_console.exe --headless --path . -s res://tests/test_step01.gd
GODOT="${1:-godot}"
for t in tests/test_step*.gd; do
  out=$("$GODOT" --headless --path . -s "res://$t" 2>&1)
  pass=$(echo "$out" | grep -c '^PASS'); fail=$(echo "$out" | grep -c '^FAIL')
  echo "$t: PASS $pass / FAIL $fail"
  echo "$out" | grep "^FAIL" || true
done

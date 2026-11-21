#!/usr/bin/env python3
"""Bot playtest result tools (schema validation, finalize, aggregate, reproducibility).

Commands
  finalize  --json P --log L --exit-code N [--seed S] [--run-id R] [--require-fixed-delta]
      Check one bot run. If the JSON is missing, invalid, or the process/log shows an
      error, the file is (re)written as termination_reason="error" so a failed run is
      never counted as a normal play result. With --require-fixed-delta a run whose
      measured process delta was not fixed (process_delta_fixed != true) is an error.
      Exit 0 only for game_over / timeout.
  aggregate --dir D [--expected N] [--out summary.json]
      Validate every *.json in D and write counts + medians to the step summary.
      Exit 1 if any run failed, any expected run is missing, or no run exists.
  compare   --a A.json --b B.json [--out result.json]
      Reproducibility check: same seed, two runs. Exit 1 and list fields on mismatch.
  repro-summary --dir D [--expected N]
      Summarise compare results (repro-*.json). Exit 1 on any mismatch or missing seed.
  selftest
      Built-in checks (run in CI before using real results).

Schema: docs/BOT_METRICS.md. Only the Python standard library is used.
"""
import argparse
import glob
import json
import os
import re
import statistics
import sys
import tempfile

SCHEMA_VERSION = 2
OK_REASONS = ("game_over", "timeout")
ALL_REASONS = OK_REASONS + ("error",)
NUM, INT, STR, BOOL, DICT = "num", "int", "str", "bool", "dict"
PHYSICS_STEP = 1.0 / 60.0

# field -> (type, nullable)
REQUIRED = {
    "schema_version": (INT, False),
    "run_id": (STR, False),
    "seed": (INT, True),
    "git_commit": (STR, True),
    "godot_version": (STR, True),
    "termination_reason": (STR, False),
    "parent_survival_sec": (NUM, True),
    "baby_survival_sec": (NUM, True),
    "total_survival_sec": (NUM, True),
    "parent_level_at_transition": (INT, True),
    "final_level": (INT, True),
    "kills": (INT, True),
    "inheritance": (STR, True),
    "baby_hp_at_transition": (NUM, True),
    "nearby_enemies_at_transition": (INT, True),
    "time_to_first_baby_damage_sec": (NUM, True),
    "error_message": (STR, True),
    # v2
    "grace_end_expected_sec": (NUM, True),
    "grace_end_observed_sec": (NUM, True),
    "hit_at_grace_end": (BOOL, True),
    "fixed_fps": (INT, True),
    "process_delta_fixed": (BOOL, True),
    "weapons": (DICT, True),
    # Always written by the v2 bot and used by compare(); required so a run that lacks
    # them fails validation instead of silently becoming "not comparable".
    "baby_max_hp_at_transition": (NUM, True),
    "first_baby_damage_amount": (NUM, True),
    "nearby_enemies_at_parent_down": (INT, True),
    "nearby_enemies_at_grace_end": (INT, True),
    "grace_end_observed_via": (STR, True),
    "events": (DICT, True),
    "frames": (INT, True),
}
EVENT_KEYS = ("parent_down_sec", "control_transfer_sec", "first_baby_damage_sec", "baby_death_sec")
OBSERVED_VIA = ("invincibility_zero", "first_hit")
TRANSITION_FIELDS = (
    "baby_survival_sec",
    "parent_level_at_transition",
    "baby_hp_at_transition",
    "baby_max_hp_at_transition",
    "nearby_enemies_at_transition",
    "grace_end_expected_sec",
)
NULL_WITHOUT_TRANSITION = TRANSITION_FIELDS + (
    "time_to_first_baby_damage_sec", "first_baby_damage_amount", "inheritance",
    "grace_end_observed_sec", "grace_end_observed_via", "hit_at_grace_end",
    "nearby_enemies_at_grace_end",
)

# Reproducibility comparison -------------------------------------------------
# Times are snapped to 0.001 s by the bot. A deterministic run reproduces them exactly;
# a divergence of even one physics frame changes a time by >= 1/60 s (0.0167 s) at normal
# speed or 1/240 s (0.0042 s) in slow motion. TIME_TOL = 0.002 s absorbs only the 0.001 s
# snapping step and is smaller than any one-frame difference, so frame-level divergence
# is always reported. Integers, strings, booleans and weapon lists must match exactly.
TIME_TOL = 0.002
COMPARE_FIELDS = (
    "seed", "termination_reason",
    "parent_survival_sec", "baby_survival_sec", "total_survival_sec",
    "final_level", "parent_level_at_transition", "kills",
    "inheritance", "weapons",
    "nearby_enemies_at_parent_down", "nearby_enemies_at_transition", "nearby_enemies_at_grace_end",
    "baby_hp_at_transition", "baby_max_hp_at_transition",
    "time_to_first_baby_damage_sec", "first_baby_damage_amount",
    "grace_end_expected_sec", "grace_end_observed_sec", "grace_end_observed_via", "hit_at_grace_end",
    "events.parent_down_sec", "events.control_transfer_sec",
    "events.first_baby_damage_sec", "events.baby_death_sec",
    "frames",
)
# Not compared (metadata): run_id, git_commit, godot_version, finalize, process_delta, fixed_fps,
# raw_result, file paths, CI run ids.

# Lines that make a run invalid even if the bot itself reported success
HARD_ERROR_RE = re.compile(r"SCRIPT ERROR|Parse Error|BOT_ERROR|BOT_JSON_ERROR")
# Other engine error lines are recorded as warnings (not failures)
SOFT_ERROR_RE = re.compile(r"^\s*ERROR:")


def _is_type(value, kind):
    if kind == BOOL:
        return isinstance(value, bool)
    if isinstance(value, bool):
        return False
    if kind == NUM:
        return isinstance(value, (int, float))
    if kind == INT:
        return isinstance(value, int) or (isinstance(value, float) and value.is_integer())
    if kind == STR:
        return isinstance(value, str)
    if kind == DICT:
        return isinstance(value, dict)
    return False


def _weapons_problems(weapons):
    problems = []
    for side in ("parent", "baby"):
        items = weapons.get(side)
        if not isinstance(items, list) or not items:
            problems.append("weapons.%s must be a non-empty list" % side)
            continue
        for item in items:
            if not (isinstance(item, dict) and isinstance(item.get("id"), str)
                    and _is_type(item.get("level"), INT) and item.get("level") >= 0):
                problems.append("weapons.%s has an invalid item: %r" % (side, item))
                break
    return problems


def validate(data):
    """Return a list of problems. Empty list = valid schema and consistent values."""
    if not isinstance(data, dict):
        return ["top-level JSON is not an object"]
    problems = []
    for field, (kind, nullable) in REQUIRED.items():
        if field not in data:
            problems.append("missing field: " + field)
            continue
        value = data[field]
        if value is None:
            if not nullable:
                problems.append("null not allowed: " + field)
        elif not _is_type(value, kind):
            problems.append("wrong type for %s: %r" % (field, value))
    if problems:
        return problems

    if data["schema_version"] != SCHEMA_VERSION:
        problems.append("unsupported schema_version %r (expected %d)" % (data["schema_version"], SCHEMA_VERSION))
    reason = data["termination_reason"]
    if reason not in ALL_REASONS:
        problems.append("unknown termination_reason %r" % reason)
        return problems

    if reason == "error":
        if not data["error_message"]:
            problems.append("error run must have error_message")
        return problems  # partial values are allowed for error runs

    if data["error_message"] is not None:
        problems.append("error_message must be null for " + reason)
    for field in ("seed", "parent_survival_sec", "total_survival_sec", "final_level", "kills", "weapons",
                  "events", "frames"):
        if data[field] is None:
            problems.append("%s must not be null for %s" % (field, reason))
    if data["weapons"] is not None:
        problems += _weapons_problems(data["weapons"])
    if data["events"] is not None:
        for key in EVENT_KEYS:
            if key not in data["events"]:
                problems.append("events.%s missing" % key)
            elif data["events"][key] is not None and not _is_type(data["events"][key], NUM):
                problems.append("wrong type for events.%s: %r" % (key, data["events"][key]))
    via = data["grace_end_observed_via"]
    if via is not None and via not in OBSERVED_VIA:
        problems.append("unknown grace_end_observed_via %r" % via)
    if (via is None) != (data["grace_end_observed_sec"] is None):
        problems.append("grace_end_observed_via and grace_end_observed_sec must be both set or both null")
    if (data["first_baby_damage_amount"] is None) != (data["time_to_first_baby_damage_sec"] is None):
        problems.append("first_baby_damage_amount and time_to_first_baby_damage_sec must be both set or both null")

    transitioned = data["baby_survival_sec"] is not None
    if transitioned:
        for field in TRANSITION_FIELDS:
            if data[field] is None:
                problems.append("%s must not be null after a transition" % field)
    else:
        for field in NULL_WITHOUT_TRANSITION:
            if data[field] is not None:
                problems.append("%s must be null when the parent never fell" % field)

    if reason == "game_over":
        if not transitioned:
            problems.append("game_over requires a parent -> baby transition")
        if data["time_to_first_baby_damage_sec"] is None:
            problems.append("game_over requires time_to_first_baby_damage_sec (baby must be hit to die)")
        if data["grace_end_observed_sec"] is None:
            problems.append("game_over requires grace_end_observed_sec (the first hit proves grace ended)")
        if data["hit_at_grace_end"] is None:
            problems.append("game_over requires hit_at_grace_end")

    if data["hit_at_grace_end"] is True and data["time_to_first_baby_damage_sec"] is None:
        problems.append("hit_at_grace_end=true requires a first hit")
    expected, observed = data["grace_end_expected_sec"], data["grace_end_observed_sec"]
    if observed is not None:
        if expected is None:
            problems.append("grace_end_observed_sec requires grace_end_expected_sec")
        elif observed < expected - 2 * PHYSICS_STEP - 0.002:
            problems.append("grace_end_observed_sec is earlier than expected by more than 2 frames")

    for field in ("parent_survival_sec", "baby_survival_sec", "total_survival_sec",
                  "time_to_first_baby_damage_sec", "nearby_enemies_at_transition", "kills"):
        value = data[field]
        if value is not None and value < 0:
            problems.append("%s must be >= 0" % field)

    if data["parent_survival_sec"] is not None and data["total_survival_sec"] is not None:
        total = data["parent_survival_sec"] + (data["baby_survival_sec"] or 0.0)
        if abs(total - data["total_survival_sec"]) > 0.01:
            problems.append("total_survival_sec != parent + baby")
    return problems


def _read_text(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def _stub(seed, run_id, message):
    data = {field: None for field in REQUIRED}
    data.update({
        "schema_version": SCHEMA_VERSION,
        "run_id": run_id or ("seed-%s" % seed),
        "seed": seed,
        "git_commit": os.environ.get("GIT_COMMIT") or None,
        "termination_reason": "error",
        "error_message": message,
    })
    return data


def finalize(json_path, log_path, exit_code, seed=None, run_id=None, require_fixed_delta=False):
    """Return (final_data, ok)."""
    log = _read_text(log_path) if log_path else ""
    lines = log.splitlines()
    hard = [ln.strip() for ln in lines if HARD_ERROR_RE.search(ln)]
    soft = [ln.strip() for ln in lines if SOFT_ERROR_RE.search(ln) and not HARD_ERROR_RE.search(ln)]

    problems = []
    if exit_code in (124, 137):
        problems.append("bot process killed by CI timeout (exit %d)" % exit_code)
    elif exit_code != 0:
        problems.append("bot exited with code %d" % exit_code)
    if hard:
        problems.append("log errors: " + " | ".join(hard[:3]))

    data = None
    if os.path.exists(json_path):
        try:
            with open(json_path, encoding="utf-8") as f:
                data = json.load(f)
        except (OSError, ValueError) as error:
            problems.append("result JSON unreadable: %s" % error)
            data = None
    else:
        problems.append("result JSON missing")

    if data is not None:
        schema_problems = validate(data)
        if not schema_problems and require_fixed_delta and data["termination_reason"] != "error" \
                and data.get("process_delta_fixed") is not True:
            problems.append("frame interval not verified as fixed (process_delta_fixed=%r, process_delta=%r)"
                            % (data.get("process_delta_fixed"), data.get("process_delta")))
        if schema_problems:
            raw = data
            data = _stub(seed, run_id, "schema validation failed: " + "; ".join(schema_problems[:5]))
            data["raw_result"] = raw
        elif problems and data["termination_reason"] != "error":
            data["bot_reported_termination"] = data["termination_reason"]
            data["termination_reason"] = "error"
            data["error_message"] = "; ".join(problems)
        elif problems and data["termination_reason"] == "error":
            data["error_message"] = (data["error_message"] or "") + " | " + "; ".join(problems)
    else:
        data = _stub(seed, run_id, "; ".join(problems) or "unknown failure")

    data["finalize"] = {
        "tool": "tools/bot_metrics.py",
        "process_exit_code": exit_code,
        "require_fixed_delta": require_fixed_delta,
        "log_warnings": soft[:10],
    }
    out_dir = os.path.dirname(json_path)
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)
    with open(json_path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
        f.write("\n")
    ok = data["termination_reason"] in OK_REASONS and not validate(data)
    return data, ok


def _median(values):
    values = [v for v in values if v is not None]
    return round(statistics.median(values), 3) if values else None


def _load_json(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f), None
    except (OSError, ValueError) as error:
        return None, "unreadable: %s" % error


def aggregate(directory, expected=None):
    files = sorted(p for p in glob.glob(os.path.join(directory, "**", "*.json"), recursive=True)
                   if os.path.basename(p) != "summary.json" and not os.path.basename(p).startswith("repro-"))
    runs = []
    for path in files:
        data, err = _load_json(path)
        if err:
            runs.append({"file": path, "ok": False, "problems": [err], "data": {}})
            continue
        problems = validate(data)
        reason = data.get("termination_reason") if isinstance(data, dict) else None
        ok = not problems and reason in OK_REASONS
        if not ok and not problems:
            problems = [data.get("error_message") or "error run"]
        runs.append({"file": path, "ok": ok, "problems": problems, "data": data if isinstance(data, dict) else {}})

    good = [r["data"] for r in runs if r["ok"]]
    game_over = [d for d in good if d["termination_reason"] == "game_over"]
    timeouts = [d for d in good if d["termination_reason"] == "timeout"]
    transitioned = [d for d in good if d["baby_survival_sec"] is not None]
    baby_short = [d for d in transitioned if d["baby_survival_sec"] <= 2.0]
    judged = [d for d in transitioned if d["hit_at_grace_end"] is not None]
    hit_at_grace = [d for d in judged if d["hit_at_grace_end"]]
    missing = max(0, expected - len(runs)) if expected else 0

    summary = {
        "expected_runs": expected,
        "total_runs": len(runs),
        "successful_runs": len(good),
        "failed_runs": len(runs) - len(good),
        "missing_runs": missing,
        "game_over_runs": len(game_over),
        "timeout_runs": len(timeouts),
        "timeout_ratio": round(len(timeouts) / len(good), 3) if good else None,
        "median_parent_survival_sec_game_over": _median(d["parent_survival_sec"] for d in game_over),
        "median_baby_survival_sec_game_over": _median(d["baby_survival_sec"] for d in game_over),
        "baby_survival_le_2s_ratio": round(len(baby_short) / len(transitioned), 3) if transitioned else None,
        "baby_survival_le_2s_count": len(baby_short),
        "transitioned_runs": len(transitioned),
        "hit_at_grace_end_ratio": round(len(hit_at_grace) / len(judged), 3) if judged else None,
        "hit_at_grace_end_count": len(hit_at_grace),
        "hit_at_grace_end_judged": len(judged),
        "median_time_to_first_baby_damage_sec": _median(d["time_to_first_baby_damage_sec"] for d in transitioned),
        "median_nearby_enemies_at_transition": _median(d["nearby_enemies_at_transition"] for d in transitioned),
        "runs": [
            {
                "file": os.path.basename(r["file"]),
                "seed": r["data"].get("seed"),
                "ok": r["ok"],
                "termination_reason": r["data"].get("termination_reason"),
                "parent_survival_sec": r["data"].get("parent_survival_sec"),
                "baby_survival_sec": r["data"].get("baby_survival_sec"),
                "time_to_first_baby_damage_sec": r["data"].get("time_to_first_baby_damage_sec"),
                "hit_at_grace_end": r["data"].get("hit_at_grace_end"),
                "nearby_enemies_at_transition": r["data"].get("nearby_enemies_at_transition"),
                "problems": r["problems"][:3],
            }
            for r in runs
        ],
    }
    passed = summary["failed_runs"] == 0 and missing == 0 and len(runs) > 0
    summary["passed"] = passed
    return summary, passed


def _fmt(value):
    return "null" if value is None else str(value)


def summary_markdown(s):
    out = ["## 자동 플레이 봇 측정 결과", ""]
    out.append("| 항목 | 값 |")
    out.append("| --- | --- |")
    rows = [
        ("예정 실행 수", s["expected_runs"]),
        ("전체 실행 수 (JSON 수)", s["total_runs"]),
        ("성공 (game_over / timeout)", s["successful_runs"]),
        ("실패 (error·스키마 오류)", s["failed_runs"]),
        ("누락 (JSON 없음)", s["missing_runs"]),
        ("game_over / timeout", "%d / %d" % (s["game_over_runs"], s["timeout_runs"])),
        ("시간 초과 비율 (성공 실행 중)", s["timeout_ratio"]),
        ("부모 생존 중앙값 (game_over, 초)", s["median_parent_survival_sec_game_over"]),
        ("아기 생존 중앙값 (game_over, 초)", s["median_baby_survival_sec_game_over"]),
        ("아기 생존 2초 이하 비율 (전환된 성공 실행 중)",
         "%s (%d/%d)" % (_fmt(s["baby_survival_le_2s_ratio"]), s["baby_survival_le_2s_count"], s["transitioned_runs"])),
        ("무적 종료 직후(±1프레임) 첫 피격 비율",
         "%s (%d/%d)" % (_fmt(s["hit_at_grace_end_ratio"]), s["hit_at_grace_end_count"], s["hit_at_grace_end_judged"])),
        ("전환→첫 피격 중앙값 (초)", s["median_time_to_first_baby_damage_sec"]),
        ("전환 시 반경 300 적 수 중앙값", s["median_nearby_enemies_at_transition"]),
    ]
    for label, value in rows:
        out.append("| %s | %s |" % (label, _fmt(value)))
    out += ["", "| 파일 | seed | 결과 | 부모(초) | 아기(초) | 첫 피격(초) | 무적 직후 피격 | 주변 적 | 문제 |",
            "| --- | ---: | --- | ---: | ---: | ---: | --- | ---: | --- |"]
    for r in s["runs"]:
        status = (r["termination_reason"] or "-") + ("" if r["ok"] else " ❌")
        problems = "; ".join(str(p) for p in r["problems"]).replace("|", "/")[:200]
        out.append("| %s | %s | %s | %s | %s | %s | %s | %s | %s |" % (
            r["file"], _fmt(r["seed"]), status, _fmt(r["parent_survival_sec"]), _fmt(r["baby_survival_sec"]),
            _fmt(r["time_to_first_baby_damage_sec"]), _fmt(r["hit_at_grace_end"]),
            _fmt(r["nearby_enemies_at_transition"]), problems))
    out += ["", "중앙값은 game_over 실행만 사용 (timeout 은 생존 시간이 잘린 값이라 제외). "
            "실패한 실행은 모든 집계에서 제외.", ""]
    out.append("**판정:** " + ("통과" if s["passed"] else "실패 — 실패/누락 실행 있음"))
    return "\n".join(out) + "\n"


# ----------------------------------------------------------------------------
# reproducibility
# ----------------------------------------------------------------------------

_MISSING = object()


def _get(data, dotted):
    value = data
    for part in dotted.split("."):
        if not isinstance(value, dict) or part not in value:
            return _MISSING
        value = value[part]
    return value


def _values_match(a, b):
    if a is _MISSING or b is _MISSING:
        return False
    if isinstance(a, bool) or isinstance(b, bool) or a is None or b is None:
        return a is b or a == b and type(a) is type(b)
    if isinstance(a, (int, float)) and isinstance(b, (int, float)):
        if isinstance(a, float) or isinstance(b, float):
            return abs(a - b) <= TIME_TOL
        return a == b
    return a == b


def compare(a, b):
    """Return (match, diffs). Both runs must be valid successful runs."""
    diffs = []
    for name, data in (("A", a), ("B", b)):
        if not isinstance(data, dict):
            diffs.append({"field": "(run %s)" % name, "a": None, "b": None, "note": "result missing or unreadable"})
            continue
        problems = validate(data)
        if problems or data.get("termination_reason") not in OK_REASONS:
            note = "; ".join(problems[:3]) or str(data.get("error_message"))
            diffs.append({"field": "(run %s)" % name, "a": None, "b": None, "note": "run not usable: " + note})
    if diffs:
        return False, diffs
    for field in COMPARE_FIELDS:
        va, vb = _get(a, field), _get(b, field)
        if not _values_match(va, vb):
            diffs.append({
                "field": field,
                "a": None if va is _MISSING else va,
                "b": None if vb is _MISSING else vb,
                "note": "missing" if (va is _MISSING or vb is _MISSING) else "",
            })
    return not diffs, diffs


def repro_markdown(results, expected):
    out = ["## 시드 재현성 검사 (같은 시드 2회 실행)", "",
           "허용 오차: 시간·실수 %.3f 초 (봇이 0.001 초 단위로 기록, 1물리 프레임 차이 ≥ 0.004 초는 항상 검출). "
           "정수·문자열·무기 목록은 완전히 같아야 함." % TIME_TOL, "",
           "| seed | 결과 | 다른 필드 (A → B) |", "| ---: | --- | --- |"]
    for r in results:
        detail = "; ".join("%s: %s → %s%s" % (d["field"], _fmt(d["a"]), _fmt(d["b"]),
                                               (" (" + d["note"] + ")") if d["note"] else "")
                           for d in r["diffs"][:8]).replace("|", "/")[:400]
        out.append("| %s | %s | %s |" % (_fmt(r.get("seed")), "일치" if r["match"] else "불일치 ❌", detail or "-"))
    missing = max(0, (expected or 0) - len(results))
    matched = sum(1 for r in results if r["match"])
    out += ["", "**판정:** 시드 %d개 중 일치 %d, 불일치 %d, 누락 %d" % (
        expected or len(results), matched, len(results) - matched, missing)]
    return "\n".join(out) + "\n", missing


def _write_summary(text):
    path = os.environ.get("GITHUB_STEP_SUMMARY")
    if path:
        with open(path, "a", encoding="utf-8") as f:
            f.write(text)
    print(text)


# ----------------------------------------------------------------------------
# selftest
# ----------------------------------------------------------------------------

FIXTURE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "testdata", "bot_result_v2_seed1.json")


def _sample(reason="game_over", **over):
    """A complete v2 result shaped like real bot output (every field the bot writes)."""
    data = {
        "schema_version": 2, "run_id": "t", "seed": 1, "git_commit": None, "godot_version": "4.7.2",
        "termination_reason": reason, "parent_survival_sec": 300.0, "baby_survival_sec": 2.5,
        "total_survival_sec": 302.5, "parent_level_at_transition": 9, "final_level": 9, "kills": 120,
        "inheritance": None, "baby_hp_at_transition": 32.0, "nearby_enemies_at_transition": 14,
        "time_to_first_baby_damage_sec": 1.5, "error_message": None,
        "time_basis": "game_clock_sec", "nearby_radius": 300.0,
        "baby_max_hp_at_transition": 32.0, "first_baby_damage_amount": 43.2,
        "nearby_enemies_at_parent_down": 12, "nearby_enemies_at_grace_end": 15,
        "grace_end_expected_sec": 301.5, "grace_end_observed_sec": 301.5, "grace_end_observed_via": "first_hit",
        "hit_at_grace_end": True, "first_damage_after_grace_sec": 0.0,
        "events": {"parent_down_sec": 299.7, "control_transfer_sec": 300.0,
                   "first_baby_damage_sec": 301.5, "baby_death_sec": 302.5},
        "weapons": {"parent": [{"id": "p_shot", "level": 2}, {"id": "p_fan", "level": 1}],
                    "baby": [{"id": "b_shot", "level": 1}]},
        "frames": 20000, "max_frames": 43200,
        "fixed_fps": 60, "process_delta_fixed": True,
        "process_delta": {"samples": 19990, "skipped": 2, "min": 0.0166667, "max": 0.0166667},
    }
    data.update(over)
    return data


# A run where the parent never fell (timeout in the parent phase): every transition value is null.
NO_TRANSITION = dict(
    baby_survival_sec=None, total_survival_sec=300.0, parent_level_at_transition=None,
    baby_hp_at_transition=None, baby_max_hp_at_transition=None, nearby_enemies_at_transition=None,
    time_to_first_baby_damage_sec=None, first_baby_damage_amount=None, first_damage_after_grace_sec=None,
    grace_end_expected_sec=None, grace_end_observed_sec=None, grace_end_observed_via=None,
    hit_at_grace_end=None, nearby_enemies_at_grace_end=None, nearby_enemies_at_parent_down=None,
    events={"parent_down_sec": None, "control_transfer_sec": None,
            "first_baby_damage_sec": None, "baby_death_sec": None},
)


def selftest():
    failures = []

    def check(name, cond, expected=None, actual=None):
        """Print PASS/FAIL; on FAIL also print what was expected and what was observed."""
        print(("PASS " if cond else "FAIL ") + name)
        if not cond:
            if expected is not None or actual is not None:
                print("     expected: %r" % (expected,))
                print("     actual:   %r" % (actual,))
            failures.append(name)

    def check_valid(name, data):
        problems = validate(data)
        check(name, problems == [], expected=[], actual=problems)

    def check_invalid(name, data, must_mention=None):
        problems = validate(data)
        ok = bool(problems) and (must_mention is None or any(must_mention in p for p in problems))
        check(name, ok, expected="problems mentioning %r" % (must_mention or "anything"), actual=problems)

    def diff_fields(a, b):
        match, diffs = compare(a, b)
        return match, [d["field"] for d in diffs], diffs

    def check_diff(name, a, b, expected_fields):
        """compare(a, b) must report exactly expected_fields (empty list = must match)."""
        match, fields, diffs = diff_fields(a, b)
        ok = fields == list(expected_fields) and match == (not expected_fields)
        check(name, ok, expected={"match": not expected_fields, "fields": list(expected_fields)},
              actual={"match": match, "fields": fields, "diffs": diffs[:5]})

    # --- schema / compare consistency (prevents the "field compared but never required" gap) ---
    sample = _sample()
    unresolved = [f for f in COMPARE_FIELDS if _get(sample, f) is _MISSING]
    check("every COMPARE_FIELDS path exists in a complete sample", not unresolved, expected=[], actual=unresolved)
    top_level = {f.split(".")[0] for f in COMPARE_FIELDS}
    not_required = sorted(top_level - set(REQUIRED))
    check("every compared top-level field is required by the schema", not not_required,
          expected=[], actual=not_required)

    # --- validate ---
    check_valid("valid game_over", _sample())
    check_valid("valid timeout without transition", _sample("timeout", **NO_TRANSITION))
    check_invalid("no transition but transition value -> invalid",
                  _sample("timeout", **dict(NO_TRANSITION, nearby_enemies_at_transition=3)), "nearby_enemies_at_transition")
    check_invalid("no transition but grace observed -> invalid",
                  _sample("timeout", **dict(NO_TRANSITION, grace_end_observed_sec=5.0,
                                            grace_end_observed_via="invincibility_zero")), "grace_end_observed_sec")
    check_invalid("game_over without first damage -> invalid",
                  _sample(time_to_first_baby_damage_sec=None, first_baby_damage_amount=None), "time_to_first_baby_damage_sec")
    check_invalid("game_over without observed grace end -> invalid",
                  _sample(grace_end_observed_sec=None, grace_end_observed_via=None), "grace_end_observed_sec")
    check_invalid("game_over without hit_at_grace_end -> invalid", _sample(hit_at_grace_end=None), "hit_at_grace_end")
    check_invalid("game_over without transition -> invalid", _sample(**NO_TRANSITION), "transition")
    check_valid("first damage 0 is allowed (not confused with null)", _sample(time_to_first_baby_damage_sec=0.0))
    check_valid("timeout after transition, never hit: hit_at_grace_end false ok",
                _sample("timeout", time_to_first_baby_damage_sec=None, first_baby_damage_amount=None,
                        grace_end_observed_sec=301.5, grace_end_observed_via="invincibility_zero",
                        hit_at_grace_end=False))
    check_invalid("hit_at_grace_end true without hit -> invalid",
                  _sample("timeout", time_to_first_baby_damage_sec=None, first_baby_damage_amount=None,
                          hit_at_grace_end=True), "hit_at_grace_end")
    check_invalid("observed much earlier than expected -> invalid", _sample(grace_end_observed_sec=300.0), "earlier")
    check_invalid("observed time without method -> invalid", _sample(grace_end_observed_via=None), "both set")
    check_invalid("unknown observation method -> invalid", _sample(grace_end_observed_via="guess"), "grace_end_observed_via")
    check_invalid("damage amount without first-hit time -> invalid",
                  _sample("timeout", time_to_first_baby_damage_sec=None, hit_at_grace_end=False), "first_baby_damage_amount")
    check_invalid("hit_at_grace_end must be bool", _sample(hit_at_grace_end=1), "hit_at_grace_end")
    check_invalid("process_delta_fixed must be bool", _sample(process_delta_fixed="yes"), "process_delta_fixed")
    check_invalid("weapons must be object", _sample(weapons=[]), "weapons")
    check_invalid("weapons item needs id+level",
                  _sample(weapons={"parent": [{"id": "p_shot"}], "baby": [{"id": "b_shot", "level": 1}]}), "weapons")
    check_invalid("weapons null on success -> invalid", _sample(weapons=None), "weapons")
    check_invalid("events missing -> invalid", {k: v for k, v in _sample().items() if k != "events"}, "events")
    check_invalid("events key missing -> invalid",
                  _sample(events={"parent_down_sec": 1.0, "control_transfer_sec": 2.0, "first_baby_damage_sec": 3.0}),
                  "baby_death_sec")
    check_invalid("frames null on success -> invalid", _sample(frames=None), "frames")
    for field in ("nearby_enemies_at_parent_down", "nearby_enemies_at_grace_end",
                  "baby_max_hp_at_transition", "first_baby_damage_amount"):
        check_invalid("missing %s -> invalid" % field, {k: v for k, v in _sample().items() if k != field}, field)
    check_invalid("schema v1 rejected", _sample(schema_version=1), "schema_version")
    check_valid("valid error run", _sample("error", error_message="boom"))
    check_invalid("error without message -> invalid", _sample("error"), "error_message")
    check_invalid("unknown reason -> invalid", _sample("crash"), "termination_reason")
    check_invalid("missing field -> invalid", {k: v for k, v in _sample().items() if k != "kills"}, "kills")
    check_invalid("string kills -> invalid", _sample(kills="120"), "kills")
    check_invalid("bool kills -> invalid", _sample(kills=True), "kills")
    check_valid("integral float level accepted", _sample(final_level=9.0))
    check_invalid("negative time invalid", _sample(time_to_first_baby_damage_sec=-0.1), ">= 0")
    check_invalid("total mismatch invalid", _sample(total_survival_sec=999.0), "total_survival_sec")
    check_invalid("error_message on success invalid", _sample(error_message="x"), "error_message")

    # --- compare (exact sets of differing fields) ---
    check_diff("compare: identical runs match", _sample(), _sample(), [])
    check_diff("compare: metadata differences ignored", _sample(),
               _sample(run_id="other", git_commit="abc", godot_version="4.7.3",
                       process_delta={"samples": 3, "skipped": 0, "min": 0.02, "max": 0.03}, fixed_fps=30), [])
    check_diff("compare: 0.001 s snapping noise tolerated", _sample(),
               _sample(parent_survival_sec=300.001, total_survival_sec=302.501), [])
    check_diff("compare: one-frame (1/60 s) difference detected", _sample(),
               _sample(parent_survival_sec=300.017, total_survival_sec=302.517),
               ["parent_survival_sec", "total_survival_sec"])
    check_diff("compare: slow-motion frame (1/240 s) difference detected", _sample(),
               _sample(events=dict(_sample()["events"], parent_down_sec=299.7042)), ["events.parent_down_sec"])
    check_diff("compare: integer difference detected", _sample(), _sample(kills=121), ["kills"])
    check_diff("compare: weapon list difference detected", _sample(),
               _sample(weapons={"parent": [{"id": "p_shot", "level": 3}], "baby": [{"id": "b_shot", "level": 1}]}),
               ["weapons"])
    check_diff("compare: inheritance difference detected", _sample(), _sample(inheritance="단단한 품"), ["inheritance"])
    check_diff("compare: bool difference detected", _sample(), _sample(hit_at_grace_end=False), ["hit_at_grace_end"])
    check_diff("compare: nested event difference detected", _sample(),
               _sample(events=dict(_sample()["events"], baby_death_sec=302.6)), ["events.baby_death_sec"])
    check_diff("compare: nearby-enemy count difference detected", _sample(),
               _sample(nearby_enemies_at_grace_end=16), ["nearby_enemies_at_grace_end"])
    check("compare: bool True is not int 1", not _values_match(True, 1), expected=False, actual=_values_match(True, 1))
    check("compare: bool False is not int 0", not _values_match(False, 0), expected=False, actual=_values_match(False, 0))
    check("compare: None vs 0.0 is a difference", not _values_match(None, 0.0),
          expected=False, actual=_values_match(None, 0.0))
    check("compare: field missing on both sides is a difference (never silently passes)",
          not _values_match(_MISSING, _MISSING), expected=False, actual=_values_match(_MISSING, _MISSING))
    match, fields, diffs = diff_fields(_sample(), _sample("error", error_message="boom"))
    check("compare: error run never counts as reproduced", (not match) and fields == ["(run B)"]
          and "not usable" in diffs[0]["note"], expected="(run B) not usable", actual=diffs)
    match, fields, _ = diff_fields(_sample(), None)
    check("compare: missing result fails", (not match) and fields == ["(run B)"], expected=["(run B)"], actual=fields)

    # --- real v2 bot output (Godot 4.7.2, seed 1, captured locally) ---
    fixture, err = _load_json(FIXTURE)
    check("fixture: real bot JSON loads", fixture is not None, expected="loaded", actual=err)
    if fixture is not None:
        check_valid("fixture: real bot JSON validates", fixture)
        check_diff("fixture: real bot JSON matches itself", fixture, json.loads(json.dumps(fixture)), [])
        moved = json.loads(json.dumps(fixture))
        moved["events"]["baby_death_sec"] = round(moved["events"]["baby_death_sec"] + 1.0 / 60.0, 3)
        check_diff("fixture: one-frame shift of a real event detected", fixture, moved, ["events.baby_death_sec"])

    # --- finalize / aggregate ---
    with tempfile.TemporaryDirectory() as tmp:
        def write(name, payload, log_text=""):
            jp = os.path.join(tmp, name + ".json")
            lp = os.path.join(tmp, name + ".log")
            if payload is not None:
                with open(jp, "w", encoding="utf-8") as f:
                    json.dump(payload, f)
            with open(lp, "w", encoding="utf-8") as f:
                f.write(log_text)
            return jp, lp

        jp, lp = write("ok", _sample(), "RUN parent=300s\n")
        data, ok = finalize(jp, lp, 0, 1, require_fixed_delta=True)
        check("finalize keeps valid game_over", ok and data["termination_reason"] == "game_over",
              expected="game_over", actual=(ok, data.get("termination_reason"), data.get("error_message")))

        jp, lp = write("missing", None, "segfault\n")
        data, ok = finalize(jp, lp, 139, 2, "r2")
        check("finalize: missing JSON -> error stub written", (not ok) and data["termination_reason"] == "error"
              and os.path.exists(jp) and data["seed"] == 2, expected="error stub", actual=data.get("error_message"))

        jp, lp = write("scripterr", _sample(seed=3), "SCRIPT ERROR: Invalid get index\n")
        data, ok = finalize(jp, lp, 0, 3)
        check("finalize: SCRIPT ERROR in log -> error", (not ok) and data["termination_reason"] == "error"
              and data.get("bot_reported_termination") == "game_over", expected="error",
              actual=data.get("termination_reason"))

        jp, lp = write("killed", _sample(seed=4), "")
        data, ok = finalize(jp, lp, 124, 4)
        check("finalize: CI timeout -> error", (not ok) and data["termination_reason"] == "error",
              expected="error", actual=data.get("termination_reason"))

        jp, lp = write("badschema", {"schema_version": 2}, "")
        data, ok = finalize(jp, lp, 0, 5)
        check("finalize: bad schema -> error stub with raw", (not ok) and "raw_result" in data,
              expected="raw_result present", actual=sorted(data))

        jp, lp = write("soft", _sample(seed=6), "ERROR: some engine warning\n")
        data, ok = finalize(jp, lp, 0, 6)
        check("finalize: plain ERROR line is a warning only", ok and bool(data["finalize"]["log_warnings"]),
              expected="ok with warning", actual=(ok, data.get("error_message")))

        jp, lp = write("notfixed", _sample(seed=8, process_delta_fixed=False), "")
        data, ok = finalize(jp, lp, 0, 8, require_fixed_delta=True)
        check("finalize: --require-fixed-delta rejects unfixed frame interval",
              (not ok) and data["termination_reason"] == "error", expected="error",
              actual=data.get("termination_reason"))

        jp, lp = write("timeout", _sample("timeout", seed=7, **NO_TRANSITION), "")
        data, ok = finalize(jp, lp, 0, 7)
        check("finalize: timeout without transition stays ok", ok, expected=True,
              actual=(ok, data.get("error_message")))

        summary, passed = aggregate(tmp, expected=9)
        check("aggregate counts total", summary["total_runs"] == 8, expected=8, actual=summary["total_runs"])
        check("aggregate counts failures", summary["failed_runs"] == 5, expected=5, actual=summary["failed_runs"])
        check("aggregate counts missing", summary["missing_runs"] == 1, expected=1, actual=summary["missing_runs"])
        check("aggregate fails when failures exist", passed is False, expected=False, actual=passed)
        check("aggregate timeout ratio", summary["timeout_ratio"] == round(1 / 3, 3),
              expected=round(1 / 3, 3), actual=summary["timeout_ratio"])
        check("aggregate baby <= 2s ratio", summary["baby_survival_le_2s_ratio"] == 0.0,
              expected=0.0, actual=summary["baby_survival_le_2s_ratio"])
        check("aggregate hit_at_grace_end ratio", summary["hit_at_grace_end_ratio"] == 1.0,
              expected=1.0, actual=summary["hit_at_grace_end_ratio"])
        check("markdown renders", "자동 플레이 봇" in summary_markdown(summary))

    with tempfile.TemporaryDirectory() as empty:
        summary, passed = aggregate(empty, expected=None)
        check("aggregate with no JSON fails", passed is False and summary["total_runs"] == 0,
              expected=(False, 0), actual=(passed, summary["total_runs"]))

    text, missing = repro_markdown([{"seed": 1, "match": True, "diffs": []},
                                    {"seed": 2, "match": False, "diffs": [{"field": "kills", "a": 1, "b": 2, "note": ""}]}], 3)
    check("repro markdown lists differing field and missing seed", "kills: 1 → 2" in text and missing == 1,
          expected=("kills: 1 → 2", 1), actual=(text, missing))

    print("SELFTEST %s (%d failures)" % ("OK" if not failures else "FAILED", len(failures)))
    if failures:
        print("Failed checks:")
        for name in failures:
            print("  - " + name)
    return 0 if not failures else 1


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="cmd", required=True)
    p_fin = sub.add_parser("finalize")
    p_fin.add_argument("--json", required=True)
    p_fin.add_argument("--log", default="")
    p_fin.add_argument("--exit-code", type=int, required=True)
    p_fin.add_argument("--seed", type=int, default=None)
    p_fin.add_argument("--run-id", default=None)
    p_fin.add_argument("--require-fixed-delta", action="store_true")
    p_agg = sub.add_parser("aggregate")
    p_agg.add_argument("--dir", required=True)
    p_agg.add_argument("--expected", type=int, default=None)
    p_agg.add_argument("--out", default="")
    p_cmp = sub.add_parser("compare")
    p_cmp.add_argument("--a", required=True)
    p_cmp.add_argument("--b", required=True)
    p_cmp.add_argument("--seed", type=int, default=None)
    p_cmp.add_argument("--out", default="")
    p_rep = sub.add_parser("repro-summary")
    p_rep.add_argument("--dir", required=True)
    p_rep.add_argument("--expected", type=int, default=None)
    sub.add_parser("selftest")
    args = parser.parse_args(argv)

    if args.cmd == "selftest":
        return selftest()
    if args.cmd == "finalize":
        data, ok = finalize(args.json, args.log, args.exit_code, args.seed, args.run_id, args.require_fixed_delta)
        print("FINALIZE %s seed=%s termination=%s%s" % (
            "OK" if ok else "FAILED", data.get("seed"), data.get("termination_reason"),
            "" if ok else " error=" + str(data.get("error_message"))[:300]))
        return 0 if ok else 1
    if args.cmd == "compare":
        a, _ = _load_json(args.a)
        b, _ = _load_json(args.b)
        match, diffs = compare(a, b)
        result = {"seed": args.seed, "match": match, "diffs": diffs, "tolerance_sec": TIME_TOL}
        if args.out:
            with open(args.out, "w", encoding="utf-8") as f:
                json.dump(result, f, ensure_ascii=False, indent=2)
        for d in diffs:
            print("DIFF %s: %r -> %r %s" % (d["field"], d["a"], d["b"], d["note"]))
        print("REPRO %s seed=%s (%d differing fields)" % ("MATCH" if match else "MISMATCH", args.seed, len(diffs)))
        return 0 if match else 1
    if args.cmd == "repro-summary":
        results = []
        for path in sorted(glob.glob(os.path.join(args.dir, "**", "repro-*.json"), recursive=True)):
            data, err = _load_json(path)
            if err or not isinstance(data, dict) or "match" not in data:
                results.append({"seed": None, "match": False,
                                "diffs": [{"field": os.path.basename(path), "a": None, "b": None, "note": err or "bad file"}]})
            else:
                results.append(data)
        text, missing = repro_markdown(results, args.expected)
        _write_summary(text)
        ok = results and all(r["match"] for r in results) and missing == 0
        return 0 if ok else 1
    summary, passed = aggregate(args.dir, args.expected)
    if args.out:
        with open(args.out, "w", encoding="utf-8") as f:
            json.dump(summary, f, ensure_ascii=False, indent=2)
    _write_summary(summary_markdown(summary))
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())

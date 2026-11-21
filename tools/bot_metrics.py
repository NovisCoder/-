#!/usr/bin/env python3
"""Bot playtest result tools (schema validation, finalize, aggregate).

Commands
  finalize  --json P --log L --exit-code N [--seed S] [--run-id R]
      Check one bot run. If the JSON is missing, invalid, or the process/log shows an
      error, the file is (re)written as termination_reason="error" so a failed run is
      never counted as a normal play result. Exit 0 only for game_over / timeout.
  aggregate --dir D [--expected N] [--out summary.json]
      Validate every *.json in D and write counts + medians to the step summary.
      Exit 1 if any run failed, any expected run is missing, or no run exists.
  selftest
      Built-in checks for the validator (run in CI before using real results).

Only the Python standard library is used. Nothing here calls external services.
"""
import argparse
import glob
import json
import os
import re
import statistics
import sys
import tempfile

SCHEMA_VERSION = 1
OK_REASONS = ("game_over", "timeout")
ALL_REASONS = OK_REASONS + ("error",)
NUM = "num"
INT = "int"
STR = "str"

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
}
TRANSITION_FIELDS = (
    "baby_survival_sec",
    "parent_level_at_transition",
    "baby_hp_at_transition",
    "nearby_enemies_at_transition",
)
# Lines that make a run invalid even if the bot itself reported success
HARD_ERROR_RE = re.compile(r"SCRIPT ERROR|Parse Error|BOT_ERROR|BOT_JSON_ERROR")
# Other engine error lines are recorded as warnings (not failures)
SOFT_ERROR_RE = re.compile(r"^\s*ERROR:")


def _is_type(value, kind):
    if isinstance(value, bool):
        return False
    if kind == NUM:
        return isinstance(value, (int, float))
    if kind == INT:
        return isinstance(value, int) or (isinstance(value, float) and value.is_integer())
    if kind == STR:
        return isinstance(value, str)
    return False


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
        problems.append("unsupported schema_version %r" % data["schema_version"])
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
    for field in ("seed", "parent_survival_sec", "total_survival_sec", "final_level", "kills"):
        if data[field] is None:
            problems.append("%s must not be null for %s" % (field, reason))

    transitioned = data["baby_survival_sec"] is not None
    if transitioned:
        for field in TRANSITION_FIELDS:
            if data[field] is None:
                problems.append("%s must not be null after a transition" % field)
    else:
        for field in TRANSITION_FIELDS + ("time_to_first_baby_damage_sec", "inheritance"):
            if data[field] is not None:
                problems.append("%s must be null when the parent never fell" % field)

    if reason == "game_over":
        if not transitioned:
            problems.append("game_over requires a parent -> baby transition")
        if data["time_to_first_baby_damage_sec"] is None:
            problems.append("game_over requires time_to_first_baby_damage_sec (baby must be hit to die)")

    for field in ("parent_survival_sec", "baby_survival_sec", "total_survival_sec",
                  "time_to_first_baby_damage_sec", "nearby_enemies_at_transition", "kills"):
        value = data[field]
        if value is not None and value < 0:
            problems.append("%s must be >= 0" % field)

    if data["parent_survival_sec"] is not None and data["total_survival_sec"] is not None:
        expected = data["parent_survival_sec"] + (data["baby_survival_sec"] or 0.0)
        if abs(expected - data["total_survival_sec"]) > 0.01:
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


def finalize(json_path, log_path, exit_code, seed=None, run_id=None):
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


def aggregate(directory, expected=None):
    files = sorted(p for p in glob.glob(os.path.join(directory, "**", "*.json"), recursive=True)
                   if os.path.basename(p) != "summary.json")
    runs = []
    for path in files:
        try:
            with open(path, encoding="utf-8") as f:
                data = json.load(f)
        except (OSError, ValueError) as error:
            runs.append({"file": path, "ok": False, "problems": ["unreadable: %s" % error], "data": {}})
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
        ("전환→첫 피격 중앙값 (초)", s["median_time_to_first_baby_damage_sec"]),
        ("전환 시 반경 300 적 수 중앙값", s["median_nearby_enemies_at_transition"]),
    ]
    for label, value in rows:
        out.append("| %s | %s |" % (label, _fmt(value)))
    out += ["", "| 파일 | seed | 결과 | 부모(초) | 아기(초) | 첫 피격(초) | 주변 적 | 문제 |",
            "| --- | ---: | --- | ---: | ---: | ---: | ---: | --- |"]
    for r in s["runs"]:
        status = (r["termination_reason"] or "-") + ("" if r["ok"] else " ❌")
        problems = "; ".join(str(p) for p in r["problems"]).replace("|", "/")[:200]
        out.append("| %s | %s | %s | %s | %s | %s | %s | %s |" % (
            r["file"], _fmt(r["seed"]), status, _fmt(r["parent_survival_sec"]), _fmt(r["baby_survival_sec"]),
            _fmt(r["time_to_first_baby_damage_sec"]), _fmt(r["nearby_enemies_at_transition"]), problems))
    out += ["", "중앙값은 game_over 실행만 사용 (timeout 은 생존 시간이 잘린 값이라 제외). "
            "실패한 실행은 모든 집계에서 제외.", ""]
    out.append("**판정:** " + ("통과" if s["passed"] else "실패 — 실패/누락 실행 있음"))
    return "\n".join(out) + "\n"


def _write_summary(text):
    path = os.environ.get("GITHUB_STEP_SUMMARY")
    if path:
        with open(path, "a", encoding="utf-8") as f:
            f.write(text)
    print(text)


# ----------------------------------------------------------------------------
# selftest
# ----------------------------------------------------------------------------

def _sample(reason="game_over", **over):
    data = {
        "schema_version": 1, "run_id": "t", "seed": 1, "git_commit": None, "godot_version": "4.7.2",
        "termination_reason": reason, "parent_survival_sec": 300.0, "baby_survival_sec": 2.5,
        "total_survival_sec": 302.5, "parent_level_at_transition": 9, "final_level": 9, "kills": 120,
        "inheritance": None, "baby_hp_at_transition": 32.0, "nearby_enemies_at_transition": 14,
        "time_to_first_baby_damage_sec": 1.6, "error_message": None,
    }
    data.update(over)
    return data


def selftest():
    failures = []

    def check(name, cond):
        print(("PASS " if cond else "FAIL ") + name)
        if not cond:
            failures.append(name)

    check("valid game_over", validate(_sample()) == [])
    no_transition = dict(baby_survival_sec=None, total_survival_sec=300.0, parent_level_at_transition=None,
                         baby_hp_at_transition=None, nearby_enemies_at_transition=None,
                         time_to_first_baby_damage_sec=None)
    check("valid timeout without transition", validate(_sample("timeout", **no_transition)) == [])
    check("timeout without transition but with transition value is invalid",
          validate(_sample("timeout", **dict(no_transition, nearby_enemies_at_transition=3))) != [])
    check("game_over without first damage is invalid",
          validate(_sample(time_to_first_baby_damage_sec=None)) != [])
    check("game_over without transition is invalid", validate(_sample(**no_transition)) != [])
    check("first damage 0 is allowed (not confused with null)", validate(_sample(time_to_first_baby_damage_sec=0.0)) == [])
    check("valid error run", validate(_sample("error", error_message="boom")) == [])
    check("error without message is invalid", validate(_sample("error")) != [])
    check("unknown reason is invalid", validate(_sample("crash")) != [])
    check("missing field is invalid", validate({k: v for k, v in _sample().items() if k != "kills"}) != [])
    check("string kills is invalid", validate(_sample(kills="120")) != [])
    check("bool kills is invalid", validate(_sample(kills=True)) != [])
    check("integral float level accepted", validate(_sample(final_level=9.0)) == [])
    check("negative time invalid", validate(_sample(time_to_first_baby_damage_sec=-0.1)) != [])
    check("total mismatch invalid", validate(_sample(total_survival_sec=999.0)) != [])
    check("error_message on success invalid", validate(_sample(error_message="x")) != [])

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
        data, ok = finalize(jp, lp, 0, 1)
        check("finalize keeps valid game_over", ok and data["termination_reason"] == "game_over")

        jp, lp = write("missing", None, "segfault\n")
        data, ok = finalize(jp, lp, 139, 2, "r2")
        check("finalize: missing JSON -> error stub written", (not ok) and data["termination_reason"] == "error"
              and os.path.exists(jp) and data["seed"] == 2)

        jp, lp = write("scripterr", _sample(seed=3), "SCRIPT ERROR: Invalid get index\n")
        data, ok = finalize(jp, lp, 0, 3)
        check("finalize: SCRIPT ERROR in log -> error", (not ok) and data["termination_reason"] == "error"
              and data["bot_reported_termination"] == "game_over")

        jp, lp = write("killed", _sample(seed=4), "")
        data, ok = finalize(jp, lp, 124, 4)
        check("finalize: CI timeout -> error", (not ok) and data["termination_reason"] == "error")

        jp, lp = write("badschema", {"schema_version": 1}, "")
        data, ok = finalize(jp, lp, 0, 5)
        check("finalize: bad schema -> error stub with raw", (not ok) and "raw_result" in data)

        jp, lp = write("soft", _sample(seed=6), "ERROR: some engine warning\n")
        data, ok = finalize(jp, lp, 0, 6)
        check("finalize: plain ERROR line is a warning only", ok and data["finalize"]["log_warnings"])

        jp, lp = write("timeout", _sample("timeout", seed=7, **no_transition), "")
        finalize(jp, lp, 0, 7)

        summary, passed = aggregate(tmp, expected=8)
        check("aggregate counts total", summary["total_runs"] == 7)
        check("aggregate counts failures", summary["failed_runs"] == 4)
        check("aggregate counts missing", summary["missing_runs"] == 1)
        check("aggregate fails when failures exist", passed is False)
        check("aggregate timeout ratio", summary["timeout_ratio"] == round(1 / 3, 3))
        check("aggregate baby <= 2s ratio", summary["baby_survival_le_2s_ratio"] == 0.0)
        check("markdown renders", "자동 플레이 봇" in summary_markdown(summary))

    with tempfile.TemporaryDirectory() as empty:
        summary, passed = aggregate(empty, expected=None)
        check("aggregate with no JSON fails", passed is False and summary["total_runs"] == 0)

    print("SELFTEST %s (%d failures)" % ("OK" if not failures else "FAILED", len(failures)))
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
    p_agg = sub.add_parser("aggregate")
    p_agg.add_argument("--dir", required=True)
    p_agg.add_argument("--expected", type=int, default=None)
    p_agg.add_argument("--out", default="")
    sub.add_parser("selftest")
    args = parser.parse_args(argv)

    if args.cmd == "selftest":
        return selftest()
    if args.cmd == "finalize":
        data, ok = finalize(args.json, args.log, args.exit_code, args.seed, args.run_id)
        print("FINALIZE %s seed=%s termination=%s%s" % (
            "OK" if ok else "FAILED", data.get("seed"), data.get("termination_reason"),
            "" if ok else " error=" + str(data.get("error_message"))[:300]))
        return 0 if ok else 1
    summary, passed = aggregate(args.dir, args.expected)
    if args.out:
        with open(args.out, "w", encoding="utf-8") as f:
            json.dump(summary, f, ensure_ascii=False, indent=2)
    _write_summary(summary_markdown(summary))
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())

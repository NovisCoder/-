#!/usr/bin/env python3
"""Bot playtest data for the AI game-director review (AUTO-02).

- Reuses the existing bot outputs: per-seed result JSON (schema v2, docs/BOT_METRICS.md) and
  bot-summary.json from `tools/bot_metrics.py aggregate`.
- load_bot_results(): accepts the data only if every run is valid, every run belongs to the
  reviewed commit, the expected seeds are all present and the aggregate summary passed.
  Anything else is "not a normal measurement" -> the caller skips the paid API call.
- bot_section(): compact text for the review input built ONLY from schema fields
  (no invented metrics). Means/medians/min/max are plain arithmetic over those fields.
- find_bot_artifact(): newest non-expired `bot-playtest-results` artifact whose workflow
  run was for the same commit (GitHub API only, no OpenAI cost).

CLI (used by .github/workflows/game-ai-review.yml):
  python3 tools/review_bot_data.py find-artifact --sha SHA   -> prints run_id=<id or empty>
"""
import argparse
import glob
import json
import os
import statistics
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bot_metrics  # noqa: E402

ARTIFACT_NAME = "bot-playtest-results"
DEFAULT_SEEDS = (1, 2, 3)
BOT_SECTION_MAX_CHARS = 6000

# (label, field) — all fields exist in bot result schema v2
NUMERIC_FIELDS = (
    ("부모 생존 시간(초)", "parent_survival_sec"),
    ("아기 생존 시간(초, 전환된 판)", "baby_survival_sec"),
    ("총 생존 시간(초)", "total_survival_sec"),
    ("최종 레벨", "final_level"),
    ("부모 사망 시 레벨", "parent_level_at_transition"),
    ("처치 수", "kills"),
    ("부모 쓰러짐 순간 아기 반경 300 적 수", "nearby_enemies_at_parent_down"),
    ("조작권 전환 순간 아기 반경 300 적 수", "nearby_enemies_at_transition"),
    ("예상 무적 종료 시점 아기 반경 300 적 수", "nearby_enemies_at_grace_end"),
    ("전환 시 아기 HP", "baby_hp_at_transition"),
    ("전환 시 아기 최대 HP", "baby_max_hp_at_transition"),
    ("전환→아기 첫 피격(초)", "time_to_first_baby_damage_sec"),
    ("예상 무적 종료→첫 피격(초)", "first_damage_after_grace_sec"),
    ("아기 첫 피격 피해량", "first_baby_damage_amount"),
)


def sha_matches(run_sha, head):
    """Full or abbreviated (>= 7 chars) SHA equality."""
    if not run_sha or not head:
        return False
    a, b = str(run_sha).lower(), str(head).lower()
    n = min(len(a), len(b))
    return n >= 7 and a[:n] == b[:n]


def _load(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f), None
    except (OSError, ValueError) as error:
        return None, "%s 를 읽을 수 없음: %s" % (os.path.basename(path), error)


def load_bot_results(directory, head, expected_seeds=None):
    """Return (ok, data, problems). data = {"runs": [...], "summary": {...} or None}."""
    problems = []
    if not directory or not os.path.isdir(directory):
        return False, None, ["봇 측정 결과 폴더가 없음 (%s)" % (directory or "미지정")]
    summary, err = None, None
    summary_paths = glob.glob(os.path.join(directory, "**", "bot-summary.json"), recursive=True)
    if summary_paths:
        summary, err = _load(summary_paths[0])
        if err:
            problems.append(err)
    else:
        problems.append("bot-summary.json 없음 (집계 단계 누락)")
    runs = []
    for path in sorted(glob.glob(os.path.join(directory, "**", "*.json"), recursive=True)):
        name = os.path.basename(path)
        if name in ("bot-summary.json", "summary.json") or name.startswith("repro-"):
            continue
        data, err = _load(path)
        if err:
            problems.append(err)
            continue
        schema = bot_metrics.validate(data)
        if schema:
            problems.append("%s 스키마 오류: %s" % (name, "; ".join(schema[:2])))
            continue
        if data["termination_reason"] not in bot_metrics.OK_REASONS:
            problems.append("%s 측정 실패 (seed %s): %s" % (name, data.get("seed"), (data.get("error_message") or "")[:160]))
            continue
        if not sha_matches(data.get("git_commit"), head):
            problems.append("%s 커밋 불일치: 측정 %s ≠ 평가 대상 %s" % (name, data.get("git_commit"), head))
            continue
        runs.append(data)
    # Seed composition: no seed may appear twice, and the set must match exactly what was planned
    seed_list = [r.get("seed") for r in runs]
    duplicates = sorted({s for s in seed_list if seed_list.count(s) > 1}, key=str)
    if duplicates:
        problems.append("중복 시드 결과: %s (같은 시드가 여러 번 들어 있음)" % duplicates)
    seeds = set(seed_list)
    if expected_seeds:
        expected = set(expected_seeds)
        missing = sorted(expected - seeds, key=str)
        extra = sorted(seeds - expected, key=str)
        for seed in missing:
            problems.append("시드 %s 결과 없음" % seed)
        if extra:
            problems.append("예정에 없는 시드 결과: %s (예정 %s)" % (extra, sorted(expected, key=str)))
    if summary is not None:
        if not summary.get("passed"):
            problems.append("bot-summary.json 판정 실패 (실패 %s, 누락 %s)" % (summary.get("failed_runs"), summary.get("missing_runs")))
        if summary.get("expected_runs") and summary.get("total_runs") != summary.get("expected_runs"):
            problems.append("bot-summary.json 실행 수 불일치 (%s/%s)" % (summary.get("total_runs"), summary.get("expected_runs")))
        # The summary must describe exactly these result files (guards reused/mixed artifacts)
        summary_seeds = [r.get("seed") for r in summary.get("runs", []) if isinstance(r, dict)]
        if summary_seeds and sorted(summary_seeds, key=str) != sorted(seed_list, key=str):
            problems.append("시드 구성 불일치: bot-summary.json %s ≠ 결과 파일 %s"
                            % (sorted(summary_seeds, key=str), sorted(seed_list, key=str)))
        elif summary.get("total_runs") is not None and summary.get("total_runs") != len(seed_list):
            problems.append("결과 파일 수 불일치: bot-summary.json %s개 ≠ 유효 결과 %d개" % (summary.get("total_runs"), len(seed_list)))
    if not runs:
        problems.append("유효한 봇 측정 결과가 하나도 없음")
    return not problems, {"runs": runs, "summary": summary}, problems


def _stats(values):
    values = [v for v in values if isinstance(v, (int, float)) and not isinstance(v, bool)]
    if not values:
        return None
    return {"n": len(values), "mean": round(sum(values) / len(values), 2),
            "median": round(statistics.median(values), 2), "min": min(values), "max": max(values)}


def _counts(values):
    out = {}
    for v in values:
        key = "없음" if v is None else str(v)
        out[key] = out.get(key, 0) + 1
    return ", ".join("%s %d" % (k, n) for k, n in sorted(out.items(), key=lambda kv: -kv[1]))


def bot_stats(runs):
    """Aggregates computed only from schema fields."""
    stats = {field: _stats([r.get(field) for r in runs]) for _, field in NUMERIC_FIELDS}
    judged = [r["hit_at_grace_end"] for r in runs if r.get("hit_at_grace_end") is not None]
    weapon_rows = []
    for r in runs:
        w = r.get("weapons") or {}
        parent, baby = w.get("parent") or [], w.get("baby") or []
        weapon_rows.append("seed %s: 부모 %s / 아기 %s" % (
            r.get("seed"),
            ", ".join("%s Lv%s" % (i.get("id"), i.get("level")) for i in parent) or "-",
            ", ".join("%s Lv%s" % (i.get("id"), i.get("level")) for i in baby) or "-"))
    return {
        "numeric": stats,
        "termination": _counts([r.get("termination_reason") for r in runs]),
        "inheritance": _counts([r.get("inheritance") for r in runs]),
        "hit_at_grace_end": "%d/%d" % (sum(1 for v in judged if v), len(judged)),
        "weapons": weapon_rows,
    }


def bot_section(data, head, max_chars=BOT_SECTION_MAX_CHARS):
    """Text block for the review input (bounded by max_chars)."""
    runs = data["runs"]
    s = bot_stats(runs)
    seeds = sorted(r.get("seed") for r in runs)
    lines = [
        "봇 측정 데이터 (커밋 %s, 시드 %s, 유효 %d판) — 단순 규칙 봇(적 회피·보석 수집, 카드 무작위 선택)의 "
        "헤드리스 측정값이며 사람 플레이가 아님. timeout 판의 생존 시간은 잘린 값." % (head[:12], seeds, len(runs)),
        "지표: 평균 / 중앙값 / 최소 / 최대 (n)",
    ]
    for label, field in NUMERIC_FIELDS:
        st = s["numeric"][field]
        if st:
            lines.append("- %s: %s / %s / %s / %s (n=%d)" % (label, st["mean"], st["median"], st["min"], st["max"], st["n"]))
        else:
            lines.append("- %s: 측정값 없음" % label)
    lines += [
        "- 종료 원인: " + s["termination"],
        "- 아기 첫 피격이 무적 종료 ±1프레임 안: " + s["hit_at_grace_end"],
        "- 물려받은 유산: " + s["inheritance"],
        "- 최종 무기 (성장 지표):",
    ] + ["  " + row for row in s["weapons"]]
    text = "\n".join(lines)
    if len(text) > max_chars:
        text = text[:max_chars - 30] + "\n…(봇 요약 일부 생략)"
    return text


def find_bot_artifact(repo, sha, token, http):
    """workflow run id of the newest non-expired bot-playtest-results artifact for this commit, or ""."""
    url = "https://api.github.com/repos/%s/actions/artifacts?name=%s&per_page=100" % (repo, ARTIFACT_NAME)
    result = http(url, token=token)
    candidates = []
    for art in result.get("artifacts", []):
        run = art.get("workflow_run") or {}
        if art.get("expired") or not sha_matches(run.get("head_sha"), sha):
            continue
        candidates.append((art.get("created_at") or "", run.get("id")))
    if not candidates:
        return ""
    candidates.sort(reverse=True)
    return str(candidates[0][1] or "")


def precheck(repo, sha, token, http, force=False, find_issue=None, mode="review"):
    """Decide before any bot measurement (GitHub API only, no OpenAI cost).

    Returns {"reviewed": bool, "issue_url": str, "run_id": str}.
    reviewed=True (an Issue for this commit exists and not forced) -> the workflow skips measuring.
    """
    if find_issue is None:
        import qa_review
        find_issue = qa_review.find_existing_issue
    if not (repo and token):
        return {"reviewed": False, "issue_url": "", "run_id": ""}  # nothing to query without credentials
    existing = find_issue(sha, repo, token, http, mode)  # per-mode dedup (review / plan)
    if existing and not force:
        return {"reviewed": True, "issue_url": existing["html_url"], "run_id": ""}
    return {"reviewed": False, "issue_url": existing["html_url"] if existing else "",
            "run_id": find_bot_artifact(repo, sha, token, http)}


def main(argv=None):
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("find-artifact")
    p.add_argument("--sha", required=True)
    pc = sub.add_parser("precheck", help="already-reviewed check + reusable bot artifact, as GITHUB_OUTPUT lines")
    pc.add_argument("--sha", required=True)
    pc.add_argument("--force", default="false")
    pc.add_argument("--mode", default="review", choices=("review", "plan"))
    args = parser.parse_args(argv)
    import qa_review  # lazy: request_json + redaction
    repo, token = os.environ.get("GITHUB_REPOSITORY", ""), os.environ.get("GH_TOKEN", "")
    if args.cmd == "precheck":
        try:
            result = precheck(repo, args.sha, token, qa_review.request_json,
                              force=str(args.force).lower() == "true", mode=args.mode)
        except Exception as error:
            # Cannot tell whether it was reviewed: do not measure; the review step re-checks and reports.
            print("precheck failed: " + qa_review.redact(str(error))[:300], file=sys.stderr)
            result = {"reviewed": False, "issue_url": "", "run_id": "", "error": True}
        print("reviewed=" + ("true" if result["reviewed"] else "false"))
        print("issue_url=" + result["issue_url"])
        print("run_id=" + result["run_id"])
        print("precheck_failed=" + ("true" if result.get("error") else "false"))
        return 0
    try:
        run_id = find_bot_artifact(repo, args.sha, token, qa_review.request_json)
    except Exception as error:  # lookup failure -> measure fresh instead of guessing
        print("artifact lookup failed: " + qa_review.redact(str(error))[:300], file=sys.stderr)
        run_id = ""
    print("run_id=" + run_id)
    return 0


if __name__ == "__main__":
    sys.exit(main())

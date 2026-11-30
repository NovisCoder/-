#!/usr/bin/env python3
"""Tests for tools/qa_review.py with a mocked GitHub/OpenAI HTTP layer and a fake git.

No network access and no paid API calls. Run: python3 -m unittest discover -s tools -p "test_qa_review.py"
"""
import contextlib
import io
import json
import os
import re
import shutil
import sys
import tempfile
import unittest
import urllib.error
from email.message import Message

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bot_metrics  # noqa: E402
import qa_review as qr  # noqa: E402
import review_bot_data as rbd  # noqa: E402

HEAD = "a" * 40
BASE = "b" * 40
REPO = "owner/repo"
FIXTURE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "testdata", "bot_result_v2_seed1.json")
_TMP_DIRS = []


def make_bot_dir(head=HEAD, seeds=(1, 2, 3), mutate=None, summary=True):
    """Bot results like the CI artifact: per-seed JSON (real v2 bot output) + bot-summary.json."""
    d = tempfile.mkdtemp(prefix="botdata-")
    _TMP_DIRS.append(d)
    with open(FIXTURE, encoding="utf-8") as f:
        base_run = json.load(f)
    for i, seed in enumerate(seeds):
        run = json.loads(json.dumps(base_run))
        run["seed"] = seed
        run["git_commit"] = head
        run["kills"] = base_run["kills"] + i * 10
        run["parent_survival_sec"] = round(base_run["parent_survival_sec"] + i * 30, 3)
        run["total_survival_sec"] = round(run["parent_survival_sec"] + run["baby_survival_sec"], 3)
        if mutate:
            mutate(seed, run)
        with open(os.path.join(d, "seed-%d.json" % seed), "w", encoding="utf-8") as f:
            json.dump(run, f, ensure_ascii=False)
    if summary:
        with contextlib.redirect_stdout(io.StringIO()):
            s, _ = bot_metrics.aggregate(d, expected=len(seeds))
        with open(os.path.join(d, "bot-summary.json"), "w", encoding="utf-8") as f:
            json.dump(s, f, ensure_ascii=False)
    return d


def tearDownModule():
    for d in _TMP_DIRS:
        shutil.rmtree(d, ignore_errors=True)


GOOD_BOT_DIR = None


def setUpModule():
    global GOOD_BOT_DIR
    GOOD_BOT_DIR = make_bot_dir()


class FakeHttp:
    """Records every request. GitHub issue list/create and OpenAI responses are scripted."""

    def __init__(self, issues=None, openai_error=None, usage=None, review_text="## 평가\n좋음"):
        self.calls = []
        self.issues = issues or []
        self.openai_error = openai_error
        self.usage = usage or {"input_tokens": 1234, "output_tokens": 567, "total_tokens": 1801}
        self.review_text = review_text

    def __call__(self, url, payload=None, token=None, method=None):
        self.calls.append({"url": url, "payload": payload, "method": method or ("POST" if payload is not None else "GET")})
        if "api.openai.com" in url:
            if self.openai_error:
                raise self.openai_error
            return {"output_text": self.review_text, "usage": self.usage}
        if "/issues" in url and payload is None:
            m = re.search(r"[?&]page=(\d+)", url)
            page = int(m.group(1)) if m else 1
            return self.issues[(page - 1) * 100: page * 100]
        if method == "PATCH":
            return {"html_url": "https://github.com/%s/issues/%s" % (REPO, url.rsplit("/", 1)[1])}
        if "/issues" in url:
            return {"html_url": "https://github.com/%s/issues/99" % REPO}
        raise AssertionError("unexpected url " + url)

    def openai_calls(self):
        return [c for c in self.calls if "api.openai.com" in c["url"]]

    def issue_creates(self):
        return [c for c in self.calls if "/issues" in c["url"] and c["method"] == "POST"]

    def issue_patches(self):
        return [c for c in self.calls if "/issues" in c["url"] and c["method"] == "PATCH"]


class FakeGit:
    """Answers the git commands qa_review uses from a scripted change set."""

    def __init__(self, files=None, diff_size=200, base_exists=True, prev_tag="", has_parent=True):
        self.files = files if files is not None else [("M", "game/scenes/a.gd"), ("A", "game/data/b.tres")]
        self.diff_size = diff_size
        self.base_exists = base_exists
        self.prev_tag = prev_tag
        self.has_parent = has_parent
        self.calls = []

    def __call__(self, args):
        self.calls.append(list(args))
        if args[:2] == ["rev-parse", "HEAD"]:
            return 0, HEAD + "\n"
        if args[:2] == ["rev-parse", "--verify"] and args[-1] == HEAD + "^":
            return (0, BASE + "\n") if self.has_parent else (1, "")
        if args[:2] == ["rev-parse", "--verify"]:
            return (0, "") if self.base_exists else (1, "")
        if args[0] == "describe":
            return (0, self.prev_tag + "\n") if self.prev_tag else (128, "")
        if args[:2] == ["diff", "--name-status"]:
            return 0, "".join("%s\t%s\n" % f for f in self.files)
        if args[0] == "diff":
            path = args[-1]
            return 0, ("+ changed line in %s\n" % path) * max(1, self.diff_size // 30)
        raise AssertionError("unexpected git " + str(args))


def env(**over):
    base = {"GITHUB_SHA": HEAD, "GITHUB_REPOSITORY": REPO, "GH_TOKEN": "ghs_" + "x" * 30,
            "OPENAI_API_KEY": "sk-" + "y" * 40, "BEFORE_SHA": BASE,
            "BOT_RESULTS_DIR": GOOD_BOT_DIR, "BOT_EXPECTED_SEEDS": "1,2,3"}
    base.update(over)
    return base


def run(argv=None, e=None, http=None, git=None):
    lines = []
    http = http or FakeHttp()
    git = git or FakeGit()
    stdout = io.StringIO()
    old = sys.stdout
    sys.stdout = stdout
    try:
        code = qr.run(argv or [], e or env(), http, git, lines.append)
    finally:
        sys.stdout = old
    return code, "\n".join(lines), stdout.getvalue(), http, git


class DuplicateGuard(unittest.TestCase):
    def test_existing_issue_skips_api_and_issue_creation(self):
        marker = "<!-- game-director-commit:%s -->" % HEAD
        http = FakeHttp(issues=[{"number": 1, "body": marker, "html_url": "https://x/1"}])
        code, summary, _, http, git = run(http=http)
        self.assertEqual(code, 0)
        self.assertEqual(http.openai_calls(), [])
        self.assertEqual(http.issue_creates(), [])
        self.assertIn("이미 평가된 커밋", summary)
        self.assertFalse(any(c[0] == "diff" for c in git.calls), "diff should not even be computed")

    def test_marker_found_on_second_page(self):
        marker = "<!-- game-director-commit:%s -->" % HEAD
        issues = [{"body": "other", "html_url": "u%d" % i} for i in range(100)] + [{"body": marker, "html_url": "found"}]
        code, summary, _, http, _ = run(http=FakeHttp(issues=issues))
        self.assertEqual(http.openai_calls(), [])
        self.assertIn("found", summary)

    def test_pull_requests_are_not_counted(self):
        marker = "<!-- game-director-commit:%s -->" % HEAD
        http = FakeHttp(issues=[{"body": marker, "html_url": "pr", "pull_request": {}}])
        run(http=http)
        self.assertEqual(len(http.openai_calls()), 1)

    def test_force_reviews_again_once_and_updates_existing_issue(self):
        marker = "<!-- game-director-commit:%s -->" % HEAD
        http = FakeHttp(issues=[{"number": 7, "body": marker, "html_url": "https://x/7"}])
        code, summary, _, http, _ = run(["--force"], http=http)
        self.assertEqual(code, 0)
        self.assertEqual(len(http.openai_calls()), 1)
        self.assertEqual(http.issue_creates(), [], "force must not create a duplicate Issue")
        patches = http.issue_patches()
        self.assertEqual(len(patches), 1)
        self.assertTrue(patches[0]["url"].endswith("/issues/7"))
        self.assertIn(marker, patches[0]["payload"]["body"])
        self.assertIn("기존 Issue 갱신", summary)

    def test_new_commit_creates_issue_with_post_only(self):
        code, summary, _, http, _ = run()
        self.assertEqual(len(http.issue_creates()), 1)
        self.assertEqual(http.issue_patches(), [])
        self.assertIn("새 Issue", summary)

    def test_missing_github_token_refuses_api_call(self):
        http = FakeHttp()
        with self.assertRaises(RuntimeError):
            run(e=env(GH_TOKEN=""), http=http)
        self.assertEqual(http.openai_calls(), [])


class InputScope(unittest.TestCase):
    def payload(self, http):
        calls = http.openai_calls()
        self.assertEqual(len(calls), 1)
        return calls[0]["payload"]

    def test_input_and_output_caps(self):
        files = [("M", "game/scenes/f%02d.gd" % i) for i in range(40)]
        code, _, _, http, _ = run(git=FakeGit(files=files, diff_size=20000))
        p = self.payload(http)
        self.assertLessEqual(len(p["instructions"]) + len(p["input"]), 30000)
        self.assertEqual(p["max_output_tokens"], 2500)

    def test_cap_holds_even_with_huge_file_list(self):
        files = [("M", "game/scenes/very/long/path/name_%04d.gd" % i) for i in range(3000)]
        _, _, _, http, _ = run(git=FakeGit(files=files, diff_size=50))
        p = self.payload(http)
        self.assertLessEqual(len(p["instructions"]) + len(p["input"]), 30000)

    def test_only_changed_files_are_sent(self):
        _, _, _, http, _ = run()
        text = self.payload(http)["input"]
        self.assertIn("game/scenes/a.gd", text)
        self.assertIn("game/data/b.tres", text)
        self.assertNotIn("FILE: game/autoload/game_manager.gd", text)  # unchanged file never sent
        self.assertIn("전체 코드 아님", text)

    def test_noise_files_excluded(self):
        files = [("M", "game/scenes/a.gd"), ("M", "game/assets/fonts/x.ttf.import"), ("A", "game/scenes/a.gd.uid")]
        _, _, stdout, _, _ = run(["--dry-run"], git=FakeGit(files=files))
        report = json.loads(stdout.split("REVIEW_INPUT ")[1].splitlines()[0])
        self.assertEqual(report["files_changed"], 1)

    def test_no_base_skips_without_sending_code(self):
        # Root commit (no parent) and no BASE_REF/BEFORE_SHA/previous tag -> explicit skip
        for e in (env(BEFORE_SHA="0" * 40), env(BEFORE_SHA=""), env(BEFORE_SHA="", GITHUB_REF_TYPE="tag")):
            code, summary, _, http, git = run(e=e, git=FakeGit(prev_tag="", has_parent=False))
            self.assertEqual(code, 0)
            self.assertEqual(http.openai_calls(), [])
            self.assertIn("비교 기준 없음", summary)
            self.assertIn("전체 코드를 대신 보내지 않습니다", summary)

    def test_manual_run_with_empty_base_uses_parent_commit(self):
        # workflow_dispatch with the default empty base_ref: BASE_REF="" and no push "before" SHA
        for e in (env(BASE_REF="", BEFORE_SHA=""), env(BASE_REF="", BEFORE_SHA="0" * 40)):
            code, _, stdout, http, git = run(e=e, git=FakeGit(has_parent=True))
            self.assertEqual(code, 0)
            self.assertEqual(len(http.openai_calls()), 1)
            self.assertIn("직전 커밋", self.payload(http)["input"])
            report = json.loads(stdout.split("REVIEW_INPUT ")[1].splitlines()[0])
            self.assertEqual(report["base"], BASE)
            self.assertTrue(any(c[-1] == HEAD + "^" for c in git.calls))

    def test_tag_run_without_previous_tag_falls_back_to_parent(self):
        _, _, _, http, _ = run(e=env(BEFORE_SHA="0" * 40, GITHUB_REF_TYPE="tag"), git=FakeGit(prev_tag=""))
        self.assertIn("직전 커밋", self.payload(http)["input"])

    def test_explicit_base_wins_over_parent(self):
        _, _, stdout, _, git = run(["--dry-run"], env(BEFORE_SHA=""), git=FakeGit())
        self.assertIn('"base_label": "직전 커밋', stdout)
        _, _, stdout, _, git = run(["--dry-run", "--base", "c" * 40], env(BEFORE_SHA=""), git=FakeGit())
        self.assertIn('"base": "%s"' % ("c" * 40), stdout)
        self.assertFalse(any(c[-1] == HEAD + "^" for c in git.calls))

    def test_unknown_base_commit_skips(self):
        code, summary, _, http, _ = run(git=FakeGit(base_exists=False))
        self.assertEqual(http.openai_calls(), [])
        self.assertIn("찾을 수 없음", summary)

    def test_previous_tag_used_on_tag_runs(self):
        _, _, _, http, git = run(e=env(BEFORE_SHA="0" * 40, GITHUB_REF_TYPE="tag"), git=FakeGit(prev_tag="v0.1.0"))
        self.assertIn("이전 태그 v0.1.0", self.payload(http)["input"])

    def test_no_reviewable_changes_skips(self):
        code, summary, _, http, _ = run(git=FakeGit(files=[]))
        self.assertEqual(http.openai_calls(), [])
        self.assertIn("평가 대상 변경이 없습니다", summary)


class PartialInputTransparency(unittest.TestCase):
    def test_partial_input_lists_every_cut_file_and_limits(self):
        files = [("M", "game/scenes/f%02d.gd" % i) for i in range(40)]
        _, summary, stdout, http, _ = run(git=FakeGit(files=files, diff_size=20000))
        report = json.loads(stdout.split("REVIEW_INPUT ")[1].splitlines()[0])
        self.assertTrue(report["files_truncated"] and report["files_omitted"])
        body = http.issue_creates()[0]["payload"]["body"]
        self.assertIn("분석 한계", body)
        self.assertIn("미검토", body)
        for path in report["files_truncated"] + report["files_omitted"]:
            self.assertIn("`%s`" % path, body)
            self.assertIn(path, summary)
        text = http.openai_calls()[0]["payload"]["input"]
        self.assertIn("[목록] M %s" % report["files_omitted"][0], text)
        self.assertIn("[일부] M %s" % report["files_truncated"][0], text)
        self.assertIn("확정적으로 평가하지 말고 '미검토'", text)
        self.assertIn("[일부]·[목록]", http.openai_calls()[0]["payload"]["instructions"])
        p = http.openai_calls()[0]["payload"]
        self.assertLessEqual(len(p["instructions"]) + len(p["input"]), 30000)

    def test_full_input_says_everything_was_included(self):
        _, _, _, http, _ = run()
        body = http.issue_creates()[0]["payload"]["body"]
        self.assertIn("모든 변경 파일의 diff 를 입력에 포함", body)
        self.assertNotIn("분석 한계", body)
        text = http.openai_calls()[0]["payload"]["input"]
        self.assertIn("[전체] M game/scenes/a.gd", text)
        self.assertNotIn("[목록]", text.split("변경 내용")[0])


class BotDataIntegration(unittest.TestCase):
    def test_valid_bot_data_goes_into_input_and_issue(self):
        code, summary, stdout, http, _ = run()
        self.assertEqual(code, 0)
        text = http.openai_calls()[0]["payload"]["input"]
        for needle in ("봇 측정 데이터", "부모 생존 시간(초)", "아기 생존 시간", "최종 레벨", "처치 수",
                       "부모 쓰러짐 순간 아기 반경 300 적 수", "전환→아기 첫 피격", "종료 원인", "최종 무기"):
            self.assertIn(needle, text)
        # bot block comes before the code diff
        self.assertLess(text.index("봇 측정 데이터"), text.index("변경 내용"))
        report = json.loads(stdout.split("REVIEW_INPUT ")[1].splitlines()[0])
        self.assertTrue(report["bot_ok"])
        self.assertGreater(report["chars_bot"], 0)
        self.assertIn("봇 측정 요약", http.issue_creates()[0]["payload"]["body"])
        self.assertIn("[봇 데이터]", http.openai_calls()[0]["payload"]["instructions"])

    def test_stats_are_plain_arithmetic_over_schema_fields(self):
        ok, data, problems = rbd.load_bot_results(GOOD_BOT_DIR, HEAD, [1, 2, 3])
        self.assertTrue(ok, problems)
        s = rbd.bot_stats(data["runs"])["numeric"]
        parents = sorted(r["parent_survival_sec"] for r in data["runs"])
        self.assertEqual(s["parent_survival_sec"]["min"], parents[0])
        self.assertEqual(s["parent_survival_sec"]["max"], parents[-1])
        self.assertEqual(s["parent_survival_sec"]["median"], round(parents[1], 2))
        self.assertEqual(s["kills"]["n"], 3)
        text = rbd.bot_section(data, HEAD)
        self.assertNotIn("end_reason", text)  # not in the bot schema -> never invented
        self.assertLessEqual(len(text), rbd.BOT_SECTION_MAX_CHARS)

    def assert_blocked(self, bot_dir, reason, expected="1,2,3", head=HEAD):
        http = FakeHttp()
        code, summary, stdout, http, _ = run(e=env(BOT_RESULTS_DIR=bot_dir, BOT_EXPECTED_SEEDS=expected, GITHUB_SHA=head), http=http)
        self.assertEqual(code, 1)
        self.assertEqual(http.openai_calls(), [], "paid API must be skipped")
        self.assertEqual(http.issue_creates(), [])
        self.assertIn("유료 API 호출 생략", summary)
        self.assertIn(reason, summary)

    def test_commit_mismatch_blocks(self):
        self.assert_blocked(make_bot_dir(head="c" * 40), "커밋 불일치")

    def test_missing_results_block(self):
        self.assert_blocked("", "봇 측정 결과 폴더가 없음")
        self.assert_blocked(os.path.join(GOOD_BOT_DIR, "nope"), "봇 측정 결과 폴더가 없음")

    def test_missing_seed_blocks(self):
        self.assert_blocked(make_bot_dir(seeds=(1, 2)), "시드 3 결과 없음")

    def test_failed_run_blocks(self):
        def fail(seed, run):
            if seed == 2:
                run.update({k: None for k in bot_metrics.REQUIRED if k not in ("schema_version", "run_id")})
                run.update({"termination_reason": "error", "error_message": "SCRIPT ERROR in bot", "seed": 2})
        self.assert_blocked(make_bot_dir(mutate=fail), "측정 실패")

    def test_summary_failure_or_absence_blocks(self):
        d = make_bot_dir()
        with open(os.path.join(d, "bot-summary.json"), "w", encoding="utf-8") as f:
            json.dump({"passed": False, "failed_runs": 1, "missing_runs": 0, "expected_runs": 3, "total_runs": 3}, f)
        self.assert_blocked(d, "판정 실패")
        self.assert_blocked(make_bot_dir(summary=False), "bot-summary.json 없음")

    def test_reused_results_validated_by_summary_count(self):
        # Reused artifact (e.g. 10-seed run): no explicit seed list, summary must agree
        code, _, _, http, _ = run(e=env(BOT_RESULTS_DIR=make_bot_dir(seeds=(1, 2, 3, 4)), BOT_EXPECTED_SEEDS=""))
        self.assertEqual(code, 0)
        self.assertEqual(len(http.openai_calls()), 1)

    def test_abbreviated_sha_matches(self):
        self.assertTrue(rbd.sha_matches(HEAD, HEAD[:7]))
        self.assertFalse(rbd.sha_matches(HEAD, HEAD[:6]))
        self.assertFalse(rbd.sha_matches(HEAD, "c" * 40))

    def test_dry_run_with_invalid_bot_data_has_zero_api_calls(self):
        code, summary, _, http, _ = run(["--dry-run"], env(BOT_RESULTS_DIR=""))
        self.assertEqual(code, 0)
        self.assertEqual(http.openai_calls(), [])
        self.assertIn("봇 측정 데이터 사용 불가", summary)

    def test_cap_kept_with_bot_data_first(self):
        files = [("M", "game/scenes/f%02d.gd" % i) for i in range(40)]
        _, _, stdout, http, _ = run(git=FakeGit(files=files, diff_size=20000))
        p = http.openai_calls()[0]["payload"]
        self.assertLessEqual(len(p["instructions"]) + len(p["input"]), 30000)
        self.assertIn("최종 무기", p["input"])  # bot block kept whole
        report = json.loads(stdout.split("REVIEW_INPUT ")[1].splitlines()[0])
        self.assertTrue(report["files_omitted"])  # diff got only the remaining budget

    def test_find_bot_artifact_picks_newest_valid_for_commit(self):
        arts = {"artifacts": [
            {"expired": False, "created_at": "2026-11-01T00:00:00Z", "workflow_run": {"id": 1, "head_sha": HEAD}},
            {"expired": False, "created_at": "2026-11-03T00:00:00Z", "workflow_run": {"id": 3, "head_sha": HEAD}},
            {"expired": True, "created_at": "2026-11-05T00:00:00Z", "workflow_run": {"id": 5, "head_sha": HEAD}},
            {"expired": False, "created_at": "2026-11-06T00:00:00Z", "workflow_run": {"id": 6, "head_sha": "c" * 40}},
        ]}
        calls = []
        http = lambda url, token=None: calls.append(url) or arts  # noqa: E731
        self.assertEqual(rbd.find_bot_artifact(REPO, HEAD, "t", http), "3")
        self.assertIn("name=bot-playtest-results", calls[0])
        self.assertEqual(rbd.find_bot_artifact(REPO, "d" * 40, "t", http), "")


class SeedCompositionAndPrecheck(unittest.TestCase):
    """PR #5 review: duplicate/mismatched seeds, pre-measurement review check, dry-run without measuring."""

    def blocked(self, bot_dir, reason, expected=""):
        http = FakeHttp()
        code, summary, _, http, _ = run(e=env(BOT_RESULTS_DIR=bot_dir, BOT_EXPECTED_SEEDS=expected), http=http)
        self.assertEqual(code, 1)
        self.assertEqual(http.openai_calls(), [])
        self.assertIn(reason, summary)

    def test_duplicate_seed_in_reused_data_blocks(self):
        d = make_bot_dir(seeds=(1, 2, 3))
        shutil.copy(os.path.join(d, "seed-1.json"), os.path.join(d, "seed-1-again.json"))
        self.blocked(d, "중복 시드")
        self.blocked(d, "중복 시드", expected="1,2,3")

    def test_unplanned_extra_seed_blocks_fresh_measurement(self):
        self.blocked(make_bot_dir(seeds=(1, 2, 3, 4)), "예정에 없는 시드", expected="1,2,3")

    def test_summary_seed_set_must_match_result_files(self):
        d = make_bot_dir(seeds=(1, 2, 3))
        other = make_bot_dir(seeds=(1, 2, 5))
        shutil.copy(os.path.join(other, "bot-summary.json"), os.path.join(d, "bot-summary.json"))
        self.blocked(d, "시드 구성 불일치")

    def test_summary_run_count_must_match_valid_files(self):
        d = make_bot_dir(seeds=(1, 2, 3))
        with open(os.path.join(d, "bot-summary.json"), encoding="utf-8") as f:
            s = json.load(f)
        s.pop("runs")
        s["total_runs"] = s["expected_runs"] = 4
        with open(os.path.join(d, "bot-summary.json"), "w", encoding="utf-8") as f:
            json.dump(s, f)
        self.blocked(d, "결과 파일 수 불일치")

    def test_consistent_reused_data_still_accepted(self):
        ok, _, problems = rbd.load_bot_results(make_bot_dir(seeds=(2, 5, 9)), HEAD, None)
        self.assertTrue(ok, problems)

    def precheck_http(self, issues):
        arts = {"artifacts": [{"expired": False, "created_at": "2026-11-03T00:00:00Z",
                               "workflow_run": {"id": 42, "head_sha": HEAD}}]}
        fake = FakeHttp(issues=issues)

        def http(url, payload=None, token=None, method=None):
            if "/actions/artifacts" in url:
                fake.calls.append({"url": url, "payload": None, "method": "GET"})
                return arts
            return fake(url, payload, token, method)
        return http, fake

    def test_precheck_reviewed_commit_skips_measurement_lookup(self):
        marker = "<!-- game-director-commit:%s -->" % HEAD
        http, fake = self.precheck_http([{"number": 3, "body": marker, "html_url": "https://x/3"}])
        result = rbd.precheck(REPO, HEAD, "t", http)
        self.assertEqual(result, {"reviewed": True, "issue_url": "https://x/3", "run_id": ""})
        self.assertFalse(any("/actions/artifacts" in c["url"] for c in fake.calls))
        self.assertEqual(fake.openai_calls(), [])

    def test_precheck_force_or_new_commit_returns_reusable_run(self):
        marker = "<!-- game-director-commit:%s -->" % HEAD
        http, _ = self.precheck_http([{"number": 3, "body": marker, "html_url": "https://x/3"}])
        forced = rbd.precheck(REPO, HEAD, "t", http, force=True)
        self.assertFalse(forced["reviewed"])
        self.assertEqual(forced["run_id"], "42")
        http, _ = self.precheck_http([])
        fresh = rbd.precheck(REPO, HEAD, "t", http)
        self.assertEqual((fresh["reviewed"], fresh["run_id"]), (False, "42"))

    def test_workflow_gates_new_measurement(self):
        path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".github", "workflows", "game-ai-review.yml")
        with open(path, encoding="utf-8") as f:
            text = f.read()
        gate = text.split("bot-measure:")[1].split("uses:")[0]
        self.assertIn("inputs.dry_run", gate)               # 1) no new measurement on dry-run
        self.assertIn("outputs.reviewed != 'true'", gate)   # 2) reviewed commit -> no measurement
        self.assertIn("outputs.run_id == ''", gate)         #    reusable results -> no measurement
        self.assertIn("precheck_failed != 'true'", gate)
        self.assertIn("review_bot_data.py precheck", text)
        triggers = text.split("\non:\n", 1)[1].split("\npermissions:", 1)[0]
        self.assertIn("workflow_dispatch:", triggers)
        self.assertNotIn("\n  push:", triggers)
        for key in ("OPENAI_API_KEY:", "DRY_RUN:"):
            setting = next(line for line in text.splitlines() if line.strip().startswith(key))
            for condition in ("workflow_dispatch", "inputs.approve_paid_call", "repository.owner.id",
                              "repository.default_branch", "github.run_attempt == 1"):
                self.assertIn(condition, setting)


import director  # noqa: E402


def task(**over):
    t = {
        "task_id": "GD-FB-001", "area": "전투와 타격감",
        "problem_evidence": ["피해 숫자·히트스톱 없음 (enemy.gd _flash 만 존재)"],
        "goal": "적 피격 시 피해 숫자와 짧은 히트스톱 추가",
        "priority": "P1", "player_experience": "공격이 맞는 순간이 분명히 느껴짐",
        "scope": ["enemy.gd 피격 표시", "새 테스트"], "out_of_scope": ["무기 수치", "게임 규칙"],
        "done_criteria": ["피격 시 숫자 표시", "기존 테스트 통과"], "verification": ["Godot 테스트", "봇 재현성"],
        "prerequisites": [], "requires_user_approval": False, "decision_category": "ui_ux",
        "submission": "feat/GD-FB-001 브랜치 로컬 커밋, Push/PR 은 사용자",
    }
    t.update(over)
    return t


def review_with(t):
    return "## 12개 영역 평가\n- 전투와 타격감: 부족\n\n```json\n%s\n```" % json.dumps({"task": t}, ensure_ascii=False)


class DirectorTasks(unittest.TestCase):
    OPEN = [{"task_id": "GD-02A-SWAP", "area": "핵심 게임 루프 및 조작", "status": "in_review",
             "goal": "부모·아기 동행형 실시간 스왑 MVP (Q 교대, 동행 면역·피해 30%)"},
            {"task_id": "GD-OLD-001", "area": "전투와 타격감", "status": "done", "goal": "적 피격 시 피해 숫자 추가"}]

    def test_valid_spec_is_auto_candidate_and_written(self):
        out = os.path.join(tempfile.mkdtemp(prefix="dt-"), "director-task.json")
        _TMP_DIRS.append(os.path.dirname(out))
        http = FakeHttp(review_text=review_with(task()))
        code, summary, stdout, http, _ = run(e=env(DIRECTOR_TASK_OUT=out, DIRECTOR_MODE="plan"), http=http)
        self.assertEqual(code, 0)
        body = http.issue_creates()[0]["payload"]["body"]
        self.assertIn("자동 구현 후보: GD-FB-001", body)
        for label in ("개발 영역", "우선순위", "완료 조건", "검증 방법", "변경 금지 범위", "결과물 제출 방식"):
            self.assertIn(label, body)
        with open(out, encoding="utf-8") as f:
            rec = json.load(f)
        self.assertEqual((rec["status"], rec["route"], rec["commit"]), ("ok", "auto_candidate", HEAD))
        self.assertTrue(rec["issue"].startswith("https://github.com/"))
        self.assertIn('"task_id": "GD-FB-001"', stdout)

    def test_format_validation(self):
        self.assertEqual(director.validate_task(task()), [])
        bad = [task(task_id="fb1"), task(area="그래픽"), task(priority="High"), task(done_criteria=[]),
               task(requires_user_approval="no"), task(decision_category="whatever")]
        for t in bad:
            self.assertTrue(director.validate_task(t), t)
        missing = task()
        missing.pop("verification")
        self.assertIn("필드 없음: verification", director.validate_task(missing))

    def test_invalid_or_missing_spec_is_not_issued(self):
        for text, status in ((review_with(task(priority="High")), "invalid"), ("## 평가만 있음", "missing"),
                             ("```json\n{broken\n```", "missing")):
            r = director.process_review(text, self.OPEN)
            self.assertEqual(r["status"], status)
            self.assertIn("발행하지 않음", director.result_md(r))

    def test_approval_categories_are_routed_to_user(self):
        for cat in director.APPROVAL_CATEGORIES:
            r = director.process_review(review_with(task(decision_category=cat, requires_user_approval=False)), [])
            self.assertEqual(r["route"], "approval_pending", cat)
            self.assertTrue(r["notes"])
            self.assertIn("🔒 사용자 승인 요청", director.result_md(r))
        r = director.process_review(review_with(task(requires_user_approval=True)), [])
        self.assertEqual(r["route"], "approval_pending")
        for cat in director.AUTONOMOUS_CATEGORIES:
            self.assertEqual(director.process_review(review_with(task(decision_category=cat)), [])["route"], "auto_candidate")

    def test_duplicate_of_open_task_is_not_issued(self):
        r = director.process_review(review_with(task(task_id="GD-02A-SWAP")), self.OPEN)
        self.assertEqual((r["status"], r["duplicate_of"]), ("duplicate", "GD-02A-SWAP"))
        same_goal = task(task_id="GD-LOOP-009", area="핵심 게임 루프 및 조작",
                         goal="부모 아기 동행형 실시간 스왑 MVP 구현 (Q 교대)")
        self.assertEqual(director.process_review(review_with(same_goal), self.OPEN)["status"], "duplicate")
        # done tasks do not block; a different goal in the same area is fine
        self.assertEqual(director.process_review(review_with(task()), [t for t in self.OPEN if t["status"] != "done"])["status"], "ok")
        other = task(task_id="GD-LOOP-010", area="핵심 게임 루프 및 조작", goal="튜토리얼 첫 30초 안내 추가")
        self.assertEqual(director.process_review(review_with(other), self.OPEN)["status"], "ok")

    def test_registry_marks_unmerged_swap_as_not_done(self):
        ids = {t["task_id"]: t["status"] for t in director.open_tasks()}
        self.assertEqual(ids.get("GD-02A-SWAP"), "in_review")
        ctx, _ = director.load_context()
        self.assertIn("완료 아님", ctx)

    def test_context_priority_truncation_and_missing_docs(self):
        text, rep = director.load_context()
        self.assertEqual(rep["docs_included"][0], "docs/GAME_STATE.md")
        self.assertLessEqual(len(text), director.CONTEXT_MAX_CHARS)
        small, rep2 = director.load_context(max_chars=2500)
        self.assertLessEqual(len(small), 2500)
        self.assertTrue(rep2["docs_truncated"])
        self.assertIn("근거 부족", small)
        _, rep3 = director.load_context(read=lambda p: None if p == "docs/ART_DIRECTION.md" else "x")
        self.assertEqual(rep3["docs_missing"], ["docs/ART_DIRECTION.md"])

    def test_input_cap_with_bot_context_and_huge_diff(self):
        files = [("M", "game/scenes/f%02d.gd" % i) for i in range(40)]
        _, _, stdout, http, _ = run(git=FakeGit(files=files, diff_size=20000))
        p = http.openai_calls()[0]["payload"]
        self.assertLessEqual(len(p["instructions"]) + len(p["input"]), 30000)
        text = p["input"]
        self.assertLess(text.index("봇 측정 데이터"), text.index("프로젝트 상태 문서"))
        self.assertLess(text.index("프로젝트 상태 문서"), text.index("변경 내용"))
        report = json.loads(stdout.split("REVIEW_INPUT ")[1].splitlines()[0])
        self.assertGreater(report["chars_context"], 0)
        self.assertNotIn("{\"task\"", p["instructions"])  # review mode issues no task (plan mode does)

    def test_dry_run_with_director_context_makes_zero_calls(self):
        code, summary, stdout, http, _ = run(["--dry-run"])
        self.assertEqual(code, 0)
        self.assertEqual(http.openai_calls(), [])
        self.assertIn("상태 문서 (2순위)", summary)


def write_registry(content):
    d = tempfile.mkdtemp(prefix="reg-")
    _TMP_DIRS.append(d)
    path = os.path.join(d, "TASKS.json")
    if content is not None:
        with open(path, "w", encoding="utf-8") as f:
            f.write(content if isinstance(content, str) else json.dumps(content, ensure_ascii=False))
    return path


PLAN_NO_CHANGES = dict(DIRECTOR_MODE="plan", BASE_REF="", BEFORE_SHA="", BOT_RESULTS_DIR="", BOT_EXPECTED_SEEDS="")


class PlanMode(unittest.TestCase):
    """PR #6 review: review/plan separation, approval policy, registry safety."""

    def test_plan_runs_without_code_changes_base_or_bot_data(self):
        http = FakeHttp(review_text=review_with(task()))
        code, summary, stdout, http, git = run(e=env(**PLAN_NO_CHANGES), http=http, git=FakeGit(files=[], has_parent=False))
        self.assertEqual(code, 0)
        calls = http.openai_calls()
        self.assertEqual(len(calls), 1)
        p = calls[0]["payload"]
        self.assertIn("[plan 모드]", p["instructions"])
        self.assertIn("'미검증'", p["instructions"])
        self.assertIn("프로젝트 상태 문서", p["input"])
        self.assertIn("봇 측정 데이터: 없음", p["input"])
        self.assertNotIn("변경 내용 (git diff", p["input"])
        self.assertLessEqual(len(p["instructions"]) + len(p["input"]), 30000)
        self.assertFalse(any(c[0] == "diff" for c in git.calls), "plan mode never reads the code diff")
        issue = http.issue_creates()[0]["payload"]
        self.assertIn("<!-- game-director-plan:%s -->" % HEAD, issue["body"])
        self.assertIn("plan", issue["title"])
        self.assertIn("자동 구현 후보: GD-FB-001", issue["body"])

    def test_plan_uses_same_commit_bot_data_when_available(self):
        http = FakeHttp(review_text=review_with(task()))
        run(e=env(DIRECTOR_MODE="plan"), http=http)
        self.assertIn("봇 측정 데이터 (커밋", http.openai_calls()[0]["payload"]["input"])

    def test_dedup_is_per_mode(self):
        plan_marker = "<!-- game-director-plan:%s -->" % HEAD
        review_marker = "<!-- game-director-commit:%s -->" % HEAD
        http = FakeHttp(issues=[{"number": 1, "body": plan_marker, "html_url": "p"}], review_text=review_with(task()))
        code, summary, _, http, _ = run(e=env(**PLAN_NO_CHANGES), http=http)
        self.assertEqual(http.openai_calls(), [])                       # plan already done
        http = FakeHttp(issues=[{"number": 1, "body": plan_marker, "html_url": "p"}])
        run(http=http)
        self.assertEqual(len(http.openai_calls()), 1)                    # review not blocked by plan
        http = FakeHttp(issues=[{"number": 2, "body": review_marker, "html_url": "r"}], review_text=review_with(task()))
        run(e=env(**PLAN_NO_CHANGES), http=http)
        self.assertEqual(len(http.openai_calls()), 1)                    # plan not blocked by review

    def test_review_mode_issues_no_task(self):
        out = os.path.join(tempfile.mkdtemp(prefix="dt-"), "t.json")
        _TMP_DIRS.append(os.path.dirname(out))
        http = FakeHttp(review_text=review_with(task()))
        _, summary, stdout, http, _ = run(e=env(DIRECTOR_TASK_OUT=out), http=http)
        self.assertNotIn("DIRECTOR_TASK", stdout)
        self.assertFalse(os.path.exists(out))
        self.assertIn("[review 모드]", http.openai_calls()[0]["payload"]["instructions"])

    def test_plan_dry_run_zero_calls(self):
        code, summary, stdout, http, _ = run(["--dry-run", "--mode", "plan"], env(BASE_REF="", BEFORE_SHA="", BOT_RESULTS_DIR=""),
                                             git=FakeGit(files=[], has_parent=False))
        self.assertEqual(code, 0)
        self.assertEqual(http.openai_calls(), [])
        self.assertIn("평가 입력 (plan)", summary)

    # --- approval policy ---
    def test_conflicting_or_unclear_tasks_wait_for_approval(self):
        conflicts = (task(goal="게임 오버 조건을 부모 사망으로 바꾼다"),
                     task(scope=["QA_RULES.md 규칙 수정", "enemy.gd"]),
                     task(goal="최종 아트 스타일 확정 후 전체 교체"),
                     task(goal="상점 결제 기능 추가", decision_category="content_in_scope"),
                     task(goal="핵심 규칙을 변경해 아기 무적 제거"))
        for t in conflicts:
            r = director.process_review(review_with(t), [])
            self.assertEqual(r["route"], "approval_pending", t["goal"])
            self.assertFalse(r["execution_permitted"])
        evidence_only = task(problem_evidence=["GDD.md 3-4 에 따르면 피격 피드백 부족"])
        self.assertEqual(director.process_review(review_with(evidence_only), [])["route"], "auto_candidate")

    def test_model_classification_never_grants_execution(self):
        out = os.path.join(tempfile.mkdtemp(prefix="dt-"), "t.json")
        _TMP_DIRS.append(os.path.dirname(out))
        run(e=env(DIRECTOR_TASK_OUT=out, **PLAN_NO_CHANGES), http=FakeHttp(review_text=review_with(task())),
            git=FakeGit(files=[], has_parent=False))
        with open(out, encoding="utf-8") as f:
            rec = json.load(f)
        self.assertEqual(rec["route"], "auto_candidate")
        self.assertIs(rec["execution_permitted"], False)
        self.assertTrue(any("실행 권한 없음" in n for n in rec["notes"]))
        with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "docs", "DECISIONS.md"), encoding="utf-8") as f:
            self.assertIn("AUTO-04 요구사항", f.read())

    # --- registry safety ---
    def test_registry_errors_stop_issuance(self):
        cases = {
            "missing": write_registry(None),
            "bad json": write_registry("{not json"),
            "no tasks array": write_registry({"items": []}),
            "item missing field": write_registry({"tasks": [{"task_id": "GD-X-1", "area": "UI/UX", "status": "open"}]}),
            "bad status": write_registry({"tasks": [{"task_id": "GD-X-1", "area": "UI/UX", "goal": "g", "status": "maybe"}]}),
            "duplicate id": write_registry({"tasks": [{"task_id": "GD-X-1", "area": "UI/UX", "goal": "g", "status": "open"}] * 2}),
        }
        for name, path in cases.items():
            http = FakeHttp(review_text=review_with(task()))
            code, summary, stdout, http, _ = run(e=env(DIRECTOR_TASKS_PATH=path, **PLAN_NO_CHANGES), http=http,
                                                 git=FakeGit(files=[], has_parent=False))
            self.assertEqual(code, 1, name)
            self.assertEqual(http.openai_calls(), [], name)
            self.assertEqual(http.issue_creates(), [], name)
            self.assertIn("과제 등록부 오류", summary, name)
        self.assertEqual(director.process_review(review_with(task()), [], "과제 등록부 없음")["status"], "registry_error")

    def test_unreadable_registry_is_an_error_not_empty(self):
        d = tempfile.mkdtemp(prefix="reg-")
        _TMP_DIRS.append(d)
        tasks, err = director.load_registry(path=d)  # a directory: exists but is not a readable file
        self.assertEqual(tasks, [])
        self.assertIsNotNone(err)

    def test_empty_registry_is_valid_and_issues(self):
        path = write_registry({"tasks": []})
        self.assertEqual(director.load_registry(path=path), ([], None))
        http = FakeHttp(review_text=review_with(task()))
        code, _, _, http, _ = run(e=env(DIRECTOR_TASKS_PATH=path, **PLAN_NO_CHANGES), http=http,
                                  git=FakeGit(files=[], has_parent=False))
        self.assertEqual(code, 0)
        self.assertIn("자동 구현 후보", http.issue_creates()[0]["payload"]["body"])

    def test_workflow_plan_mode_never_measures(self):
        path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".github", "workflows", "game-ai-review.yml")
        with open(path, encoding="utf-8") as f:
            text = f.read()
        gate = text.split("bot-measure:")[1].split("uses:")[0]
        self.assertIn("!= 'plan'", gate)
        self.assertIn('--mode "$MODE"', text)
        self.assertIn("DIRECTOR_MODE:", text)


class DryRunAndUsage(unittest.TestCase):
    def test_dry_run_makes_no_api_call_and_no_issue(self):
        for argv, e in ((["--dry-run"], env()), ([], env(DRY_RUN="true"))):
            code, summary, stdout, http, _ = run(argv, e)
            self.assertEqual(code, 0)
            self.assertEqual(http.openai_calls(), [])
            self.assertEqual(http.issue_creates(), [])
            self.assertIn("REVIEW_INPUT", stdout)
            self.assertIn("dry-run", summary)

    def test_dry_run_works_without_any_secret(self):
        code, summary, _, http, _ = run(["--dry-run"], env(GH_TOKEN="", OPENAI_API_KEY=""))
        self.assertEqual(code, 0)
        self.assertEqual(http.calls, [])
        self.assertIn("중복 평가 확인 생략", summary)

    def test_usage_recorded_in_summary_issue_and_stdout(self):
        code, summary, stdout, http, _ = run()
        self.assertEqual(code, 0)
        self.assertIn("입력 토큰 1234", summary)
        self.assertIn("출력 토큰 567", summary)
        self.assertIn('"input_tokens": 1234', stdout)
        body = http.issue_creates()[0]["payload"]["body"]
        self.assertIn("<!-- game-director-commit:%s -->" % HEAD, body)
        self.assertIn("입력 토큰 1234", body)


class NoRetryAndSecrets(unittest.TestCase):
    def http_error(self, code, body):
        headers = Message()
        headers["x-request-id"] = "req_1"
        return urllib.error.HTTPError("https://api.openai.com/v1/responses", code, "err", headers,
                                      io.BytesIO(json.dumps(body).encode()))

    def test_429_is_not_retried_and_is_classified(self):
        err = qr.ApiError(qr.describe_http_error("OpenAI", self.http_error(
            429, {"error": {"type": "insufficient_quota", "code": "insufficient_quota", "message": "quota"}})))
        http = FakeHttp(openai_error=err)
        with self.assertRaises(qr.ApiError) as ctx:
            run(http=http)
        self.assertEqual(len(http.openai_calls()), 1)
        self.assertIn("QUOTA_EXHAUSTED", str(ctx.exception))
        self.assertEqual(http.issue_creates(), [])

    def test_main_reports_failure_without_retry(self):
        err = qr.ApiError("OpenAI HTTP 429: RATE_LIMIT")
        http = FakeHttp(openai_error=err)
        lines = []
        old_run, old_append = qr.run, qr.append
        try:
            qr.run = lambda: old_run([], env(), http, FakeGit(), lines.append)
            qr.append = lines.append
            code = qr.main()
        finally:
            qr.run, qr.append = old_run, old_append
        self.assertEqual(code, 1)
        self.assertEqual(len(http.openai_calls()), 1)
        self.assertIn("자동 재시도 없음", "\n".join(lines))

    def test_secrets_are_redacted(self):
        key = "sk-" + "z" * 40
        old = os.environ.get("OPENAI_API_KEY")
        os.environ["OPENAI_API_KEY"] = key
        try:
            text = qr.redact("boom " + key + " Bearer abcdefghijklmnop ghp_" + "q" * 20)
        finally:
            if old is None:
                os.environ.pop("OPENAI_API_KEY", None)
            else:
                os.environ["OPENAI_API_KEY"] = old
        self.assertNotIn(key, text)
        self.assertNotIn("abcdefghijklmnop", text)
        self.assertNotIn("ghp_" + "q" * 20, text)


if __name__ == "__main__":
    unittest.main()

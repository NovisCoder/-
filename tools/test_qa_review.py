#!/usr/bin/env python3
"""Tests for tools/qa_review.py with a mocked GitHub/OpenAI HTTP layer and a fake git.

No network access and no paid API calls. Run: python3 -m unittest discover -s tools -p "test_qa_review.py"
"""
import io
import json
import os
import re
import sys
import unittest
import urllib.error
from email.message import Message

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import qa_review as qr  # noqa: E402

HEAD = "a" * 40
BASE = "b" * 40
REPO = "owner/repo"


class FakeHttp:
    """Records every request. GitHub issue list/create and OpenAI responses are scripted."""

    def __init__(self, issues=None, openai_error=None, usage=None):
        self.calls = []
        self.issues = issues or []
        self.openai_error = openai_error
        self.usage = usage or {"input_tokens": 1234, "output_tokens": 567, "total_tokens": 1801}

    def __call__(self, url, payload=None, token=None, method=None):
        self.calls.append({"url": url, "payload": payload})
        if "api.openai.com" in url:
            if self.openai_error:
                raise self.openai_error
            return {"output_text": "## 평가\n좋음", "usage": self.usage}
        if "/issues" in url and payload is None:
            m = re.search(r"[?&]page=(\d+)", url)
            page = int(m.group(1)) if m else 1
            return self.issues[(page - 1) * 100: page * 100]
        if "/issues" in url:
            return {"html_url": "https://github.com/%s/issues/99" % REPO}
        raise AssertionError("unexpected url " + url)

    def openai_calls(self):
        return [c for c in self.calls if "api.openai.com" in c["url"]]

    def issue_creates(self):
        return [c for c in self.calls if "/issues" in c["url"] and c["payload"] is not None]


class FakeGit:
    """Answers the git commands qa_review uses from a scripted change set."""

    def __init__(self, files=None, diff_size=200, base_exists=True, prev_tag=""):
        self.files = files if files is not None else [("M", "game/scenes/a.gd"), ("A", "game/data/b.tres")]
        self.diff_size = diff_size
        self.base_exists = base_exists
        self.prev_tag = prev_tag
        self.calls = []

    def __call__(self, args):
        self.calls.append(list(args))
        if args[:2] == ["rev-parse", "HEAD"]:
            return 0, HEAD + "\n"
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
            "OPENAI_API_KEY": "sk-" + "y" * 40, "BEFORE_SHA": BASE}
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
        http = FakeHttp(issues=[{"body": marker, "html_url": "https://x/1"}])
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

    def test_force_reviews_again_once(self):
        marker = "<!-- game-director-commit:%s -->" % HEAD
        http = FakeHttp(issues=[{"body": marker, "html_url": "https://x/1"}])
        code, _, _, http, _ = run(["--force"], http=http)
        self.assertEqual(code, 0)
        self.assertEqual(len(http.openai_calls()), 1)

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
        for e in (env(BEFORE_SHA="0" * 40), env(BEFORE_SHA=""), env(BEFORE_SHA="", GITHUB_REF_TYPE="tag")):
            code, summary, _, http, git = run(e=e, git=FakeGit(prev_tag=""))
            self.assertEqual(code, 0)
            self.assertEqual(http.openai_calls(), [])
            self.assertIn("비교 기준 없음", summary)
            self.assertIn("전체 코드를 대신 보내지 않습니다", summary)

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

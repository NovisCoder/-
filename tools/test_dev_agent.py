"""Mocked tests for the autonomous developer pipeline (AUTO-04). No network, no paid calls.

Uses a real temporary git repository; `git` must be on PATH.
Run: python3 -m unittest discover -s tools -p "test_dev_agent.py"
"""
import copy
import datetime
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dev_agent  # noqa: E402
import director  # noqa: E402
import qa_review  # noqa: E402
import register_task  # noqa: E402
import run_ledger  # noqa: E402
import task_registry  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = "owner/game-repo"
NOW = datetime.datetime(2026, 11, 29, 12, 0, 0, tzinfo=datetime.timezone.utc)
FAKE_TOKEN = "ghp_" + "A1b2C3d4E5f6G7h8I9j0K1l2"
PASS_GATE = [sys.executable, "-c", "print('PASS all')"]


def load_real_config():
    with open(os.path.join(os.path.dirname(HERE), "studio.config.json"), encoding="utf-8") as f:
        return json.load(f)


def base_config(invariant=None):
    cfg = load_real_config()
    cfg["quality"]["gates"] = [{"name": n, "command": PASS_GATE, "timeout_sec": 60}
                               for n in ("script_errors", "godot_tests", "bot_repro_same_seed")]
    cfg["quality"]["invariant_files"] = [invariant] if invariant else []
    return cfg


class FakeIssueStore:
    """In-memory GitHub Issues for the ledger; can fail on demand."""

    def __init__(self):
        self.issues, self.comments = [], []
        self.fail = set()  # "list" | "create" | "update" | "comment"

    def _check(self, op):
        if op in self.fail:
            raise run_ledger.LedgerError("HTTP 500 (%s)" % op)

    def list(self):
        self._check("list")
        return [dict(i) for i in self.issues]

    def create(self, title, body):
        self._check("create")
        self.issues.append({"number": len(self.issues) + 1, "title": title, "body": body})
        return len(self.issues)

    def update(self, number, body):
        self._check("update")
        self.issues[number - 1]["body"] = body

    def comment(self, number, body):
        self._check("comment")
        self.comments.append((number, body))

    def state(self, i=0):
        return json.loads(run_ledger.JSON_RE.findall(self.issues[i]["body"])[-1])


def task(**over):
    t = {
        "task_id": "GD-UX-101", "area": "UI/UX", "problem_evidence": ["일시정지 메뉴 버튼이 겹침"],
        "goal": "일시정지 메뉴 버튼 간격 개선", "priority": "P1", "player_experience": "메뉴 오조작 감소",
        "scope": ["일시정지 메뉴 UI 배치 조정"], "out_of_scope": ["전투 수치"], "done_criteria": ["버튼 겹침 없음"],
        "verification": ["UI 테스트"], "prerequisites": [], "requires_user_approval": False,
        "decision_category": "ui_ux", "submission": "PR",
        "allowed_paths": ["game/scenes/"], "forbidden_paths": ["game/scenes/legacy/"],
    }
    t.update(over)
    return t


class FakeGitHub:
    def __init__(self, branches=(), prs=None, push_error=False):
        self.branches, self.prs, self.push_error = set(branches), prs or {}, push_error
        self.pushed, self.created = [], []

    def branch_exists(self, branch):
        return branch in self.branches

    def open_prs(self, branch):
        return self.prs.get(branch, [])

    def push(self, branch):
        if self.push_error:
            raise dev_agent.Stop("blocked", "push 실패")
        self.pushed.append(branch)

    def create_pr(self, title, head, base, body):
        self.created.append({"title": title, "head": head, "base": base, "body": body})
        return "https://github.com/%s/pull/99" % REPO


def run_git(root, *args):
    return subprocess.run(["git"] + list(args), cwd=root, capture_output=True, text=True, encoding="utf-8",
                          check=True).stdout.strip()


class PipelineCase(unittest.TestCase):
    def setUp(self):
        if not shutil.which("git"):
            self.skipTest("git 없음")
        self.tmp = tempfile.mkdtemp()
        self.root = os.path.join(self.tmp, "repo")
        self.out = os.path.join(self.tmp, "runs")
        os.makedirs(os.path.join(self.root, "docs"))
        os.makedirs(os.path.join(self.root, "game", "scenes"))
        self.write("docs/TASKS.json", json.dumps({"tasks": []}))
        self.write("game/scenes/menu.gd", "extends Node\n")
        self.write("README.md", "readme\n")
        self.write("tools/keep.py", "x = 1\n")
        self.write("game/scenes/legacy/old.gd", "extends Node\n")
        run_git(self.root, "init", "-q", "-b", "main")
        run_git(self.root, "config", "user.email", "t@example.com")
        run_git(self.root, "config", "user.name", "t")
        run_git(self.root, "config", "core.autocrlf", "false")
        run_git(self.root, "add", "-A")
        run_git(self.root, "commit", "-q", "-m", "init")
        self.head = run_git(self.root, "rev-parse", "HEAD")
        self.cfg = base_config()
        self.gh = FakeGitHub()
        self.store = FakeIssueStore()

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def write(self, rel, content):
        path = os.path.join(self.root, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            f.write(content)

    def set_registry(self, tasks):
        self.write("docs/TASKS.json", json.dumps({"tasks": tasks}, ensure_ascii=False))
        run_git(self.root, "commit", "-qam", "registry")
        self.head = run_git(self.root, "rev-parse", "HEAD")

    def record(self, **over):
        r = {"status": "ok", "route": "auto_candidate", "task": task(), "commit": self.head,
             "execution_permitted": False, "problems": []}
        r.update(over)
        return r

    def meta(self, **over):
        m = {"path": ".github/workflows/game-ai-review.yml", "head_branch": "main", "event": "workflow_dispatch",
             "conclusion": "success", "head_sha": self.head, "repository": REPO, "created_at": "2026-11-29T10:00:00Z"}
        m.update(over)
        return m

    def go(self, agent=None, record=None, meta=None, dry_run=False, run_id="1001", approved_digest=None):
        agent = agent or dev_agent.MockAgent(writes={"game/scenes/pause_menu.gd": "extends Control\n"})
        self.agent = agent
        record = record or self.record()
        if approved_digest is None:
            approved_digest = dev_agent.approval_digest(REPO, record, agent.name)
        ledger = run_ledger.Ledger(self.store, clock=lambda: NOW, redact=dev_agent.redact)
        return dev_agent.run(record, meta or self.meta(), self.cfg, self.root, agent, REPO, self.gh,
                             run_id, self.out, ledger, dry_run=dry_run, clock=lambda: NOW,
                             approved_digest=approved_digest)

    def assert_clean_main(self):
        self.assertEqual(run_git(self.root, "rev-parse", "--abbrev-ref", "HEAD"), "main")
        self.assertEqual(run_git(self.root, "status", "--porcelain"), "")
        self.assertEqual(run_git(self.root, "rev-parse", "HEAD"), self.head)
        self.assertEqual(run_git(self.root, "branch", "--list", "task/*"), "")


class HappyPath(PipelineCase):
    def test_intake_to_draft_pr_request(self):
        log = self.go()
        self.assertEqual(log["status"], "pr_requested", log["problems"])
        self.assertEqual(log["paid_calls"], 0)
        self.assertEqual(self.agent.calls, 1)
        self.assertEqual(self.gh.pushed, ["task/GD-UX-101"])
        self.assertEqual(self.gh.created[0]["base"], "main")
        self.assertEqual(log["changed_files"], ["game/scenes/pause_menu.gd"])
        # main untouched, commit only on the task branch
        self.assertEqual(run_git(self.root, "rev-parse", "main"), self.head)
        self.assertEqual(run_git(self.root, "rev-parse", "--abbrev-ref", "HEAD"), "main")
        self.assertEqual(run_git(self.root, "rev-parse", "task/GD-UX-101^"), self.head)
        reg = json.loads(run_git(self.root, "show", "task/GD-UX-101:docs/TASKS.json"))["tasks"][0]
        self.assertEqual(reg["status"], "in_review")  # a PR never means done
        self.assertEqual([h["to"] for h in reg["history"]], ["open", "in_progress", "in_review"])
        self.assertTrue(os.path.isfile(log["log_path"]))

    def test_dry_run_has_no_side_effects(self):
        log = self.go(dry_run=True, approved_digest="")
        self.assertEqual(log["status"], "dry_run_ok")
        self.assertEqual(self.agent.calls, 0)
        self.assertEqual(self.gh.pushed + self.gh.created, [])
        self.assert_clean_main()

    def test_dry_run_code_authorizes_exact_task_once(self):
        preview = self.go(dry_run=True, approved_digest="")
        self.assertEqual(preview["status"], "dry_run_ok", preview["problems"])
        self.assertEqual(preview["planned"]["base_commit"], self.head)
        self.assertEqual(self.agent.calls, 0)
        self.assertFalse(self.store.issues)
        self.assertEqual(self.gh.pushed + self.gh.created, [])
        self.assert_clean_main()

        digest = preview["planned"]["approval_digest"]
        log = self.go(approved_digest=digest, run_id="2002")
        self.assertEqual(log["status"], "pr_requested", log["problems"])
        self.assertEqual(self.agent.calls, 1)
        self.assertEqual(log["paid_calls"], 0)
        self.assertEqual(run_git(self.root, "remote"), "")
        self.assertEqual(run_git(self.root, "rev-parse", "main"), self.head)
        self.assertEqual(len(self.gh.created), 1)

        # A subsequent runner has no prior output directory; the ledger still applies.
        self.out = os.path.join(self.tmp, "fresh-run-output")
        replay = self.go(approved_digest=digest, run_id="3003")
        self.assertEqual(replay["status"], "rejected")
        self.assertTrue(any("실행 기록상 이미 실행된 과제" in reason for reason in replay["problems"]))
        self.assertEqual(self.agent.calls, 0)
        self.assertEqual(self.store.state()["runs"], 1)
        self.assertEqual(len(self.gh.created), 1)

    def test_missing_or_mismatched_approval_never_claims(self):
        digest = dev_agent.approval_digest(REPO, self.record(), "mock")
        changed = self.record(task=task(goal="일시정지 메뉴 버튼 글자 크기 개선"))
        for record, code in ((self.record(), ""), (changed, digest)):
            log = self.go(record=record, approved_digest=code)
            self.assertEqual(log["status"], "approval_pending", log["problems"])
            self.assertEqual(self.agent.calls, 0)
            self.assertFalse(self.store.issues)
            self.assert_clean_main()

    def test_approval_cannot_run_on_newer_checkout(self):
        record, meta = self.record(), self.meta()
        digest = dev_agent.approval_digest(REPO, record, "mock")
        run_git(self.root, "commit", "--allow-empty", "-qm", "new base")
        self.head = run_git(self.root, "rev-parse", "HEAD")
        log = self.go(record=record, meta=meta, approved_digest=digest)
        self.assertEqual(log["status"], "approval_pending", log["problems"])
        self.assertEqual(self.agent.calls, 0)
        self.assertFalse(self.store.issues)
        self.assert_clean_main()


class ManualRegistration(PipelineCase):
    def test_manual_artifact_reaches_approval_preview_without_execution(self):
        record = register_task.build_record(json.dumps(task()), self.head, self.cfg, [])
        self.assertFalse(record["execution_permitted"])
        self.assertEqual(record["commit"], self.head)
        metadata = self.meta(path=".github/workflows/manual-task.yml")
        preview = self.go(record=record, meta=metadata, dry_run=True, approved_digest="")
        self.assertEqual(preview["status"], "dry_run_ok", preview["problems"])
        self.assertEqual(preview["planned"]["base_commit"], self.head)
        self.assertEqual(self.agent.calls, 0)
        self.assertFalse(self.store.issues)
        self.assertEqual(self.gh.pushed + self.gh.created, [])
        self.assert_clean_main()

    def test_manual_registration_blocks_bad_json_duplicate_and_protected_path(self):
        with self.assertRaises(ValueError):
            register_task.build_record("[]", self.head, self.cfg, [])
        with self.assertRaises(ValueError):
            register_task.build_record(json.dumps(task()), self.head, self.cfg, [task()])
        with self.assertRaises(dev_agent.Stop):
            register_task.build_record(json.dumps(task(allowed_paths=["game/project.godot"])),
                                       self.head, self.cfg, [])

    def test_manual_core_rule_change_stays_approval_pending(self):
        record = register_task.build_record(
            json.dumps(task(decision_category="core_rule_change", requires_user_approval=True)),
            self.head, self.cfg, [],
        )
        self.assertEqual(record["route"], "approval_pending")
        metadata = self.meta(path=".github/workflows/manual-task.yml")
        log = self.go(record=record, meta=metadata, dry_run=True, approved_digest="")
        self.assertEqual(log["status"], "approval_pending")
        self.assertEqual(self.agent.calls, 0)
        self.assert_clean_main()


class IntakeBlocking(PipelineCase):
    def expect(self, status, **kw):
        log = self.go(**kw)
        self.assertEqual(log["status"], status, log["problems"])
        self.assertEqual(getattr(self, "agent").calls, 0)
        self.assert_clean_main()
        return log

    def test_approval_pending_record(self):
        self.expect("approval_pending", record=self.record(route="approval_pending"))

    def test_reclassified_when_model_asked_for_approval(self):
        self.expect("approval_pending", record=self.record(task=task(requires_user_approval=True)))

    def test_reclassified_on_core_rule_conflict(self):
        self.expect("approval_pending", record=self.record(task=task(goal="게임 오버 조건 완화")))

    def test_status_not_ok(self):
        self.expect("rejected", record=self.record(status="duplicate"))

    def test_invalid_spec(self):
        self.expect("rejected", record=self.record(task=task(priority="P9")))

    def test_untrusted_workflow(self):
        self.expect("rejected", meta=self.meta(path=".github/workflows/other.yml"))

    def test_untrusted_branch(self):
        self.expect("rejected", meta=self.meta(head_branch="feat/x"))

    def test_failed_plan_run(self):
        self.expect("rejected", meta=self.meta(conclusion="failure"))

    def test_sha_mismatch(self):
        self.expect("rejected", meta=self.meta(head_sha="0" * 40))

    def test_wrong_repo(self):
        self.expect("rejected", meta=self.meta(repository="evil/repo"))

    def test_stale_by_age(self):
        self.expect("rejected", meta=self.meta(created_at="2026-11-01T00:00:00Z"))

    def test_stale_by_commits(self):
        self.cfg["intake"]["max_commits_behind"] = 0
        rec = self.record()
        self.write("README.md", "changed\n")
        run_git(self.root, "commit", "-qam", "later")
        self.head = run_git(self.root, "rev-parse", "HEAD")
        log = self.go(record=rec, meta=self.meta(head_sha=rec["commit"]))
        self.assertEqual(log["status"], "rejected")
        self.assertIn("stale", " ".join(log["problems"]))

    def test_duplicate_in_registry(self):
        self.set_registry([{"task_id": "GD-UX-101", "area": "UI/UX", "goal": "x", "status": "done"}])
        self.expect("rejected")

    def test_duplicate_goal_in_open_task(self):
        self.set_registry([{"task_id": "GD-UX-050", "area": "UI/UX", "goal": "일시정지 메뉴 버튼 간격 개선", "status": "open"}])
        self.expect("rejected")

    def test_duplicate_remote_branch(self):
        self.gh.branches.add("task/GD-UX-101")
        self.expect("rejected")

    def test_duplicate_open_pr(self):
        self.gh.prs["task/GD-UX-101"] = ["https://github.com/x/pull/1"]
        self.expect("rejected")

    def test_another_task_in_progress(self):
        self.set_registry([{"task_id": "GD-AI-001", "area": "기술 안정성", "goal": "로그 정리", "status": "in_progress"}])
        self.expect("rejected")

    def test_lock_held(self):
        git_dir = run_git(self.root, "rev-parse", "--absolute-git-dir")
        open(os.path.join(git_dir, "studio-dev-agent.lock"), "w").close()
        self.expect("rejected")

    def test_prerequisite_unknown(self):
        self.expect("rejected", record=self.record(task=task(prerequisites=["GD-UX-001"])))

    def test_prerequisite_not_done(self):
        self.set_registry([{"task_id": "GD-UX-001", "area": "기술 안정성", "goal": "선행", "status": "in_review"}])
        self.expect("rejected", record=self.record(task=task(prerequisites=["GD-UX-001"])))

    def test_prerequisite_done_passes(self):
        self.set_registry([{"task_id": "GD-UX-001", "area": "기술 안정성", "goal": "선행", "status": "done"}])
        log = self.go(record=self.record(task=task(prerequisites=["GD-UX-001"])), dry_run=True)
        self.assertEqual(log["status"], "dry_run_ok", log["problems"])

    def test_registry_error(self):
        self.write("docs/TASKS.json", "{broken")
        run_git(self.root, "commit", "-qam", "broken")
        self.head = run_git(self.root, "rev-parse", "HEAD")
        self.expect("rejected")

    def test_run_count_limit_no_retry(self):
        os.makedirs(self.out)
        with open(os.path.join(self.out, "run-GD-UX-101-1.json"), "w", encoding="utf-8") as f:
            json.dump({"task_id": "GD-UX-101", "agent_started": True, "status": "blocked"}, f)
        self.expect("rejected")


class PolicyBlocking(PipelineCase):
    def test_category_not_allowed(self):
        self.cfg["execution"]["allowed_categories"] = ["bug_fix"]
        log = self.go()
        self.assertEqual(log["status"], "policy_blocked")
        self.assertEqual(self.agent.calls, 0)

    def test_claude_blocked_while_budget_undecided(self):
        log = self.go(agent=dev_agent.ClaudeCodeAgent())
        self.assertEqual(log["status"], "policy_blocked")
        self.assertEqual(log["paid_calls"], 0)
        text = " ".join(log["problems"])
        self.assertIn("예산", text)
        self.assertIn("max_cost_usd", text)
        self.assert_clean_main()

    def test_claude_blocked_even_if_config_enabled(self):
        ex = self.cfg["execution"]
        ex.update(enabled=True, real_agent_approved=True, budget_approved=True)
        self.cfg["limits"]["max_cost_usd"] = 1.0
        log = self.go(agent=dev_agent.ClaudeCodeAgent())
        self.assertEqual(log["status"], "policy_blocked")
        self.assertIn("비활성", " ".join(log["problems"]))
        self.assertEqual(log["paid_calls"], 0)

    def test_claude_run_refuses_and_command_has_limits(self):
        agent = dev_agent.ClaudeCodeAgent()
        with self.assertRaises(dev_agent.AgentDisabled):
            agent.run("x", self.root, self.cfg["limits"])
        cmd = agent.command("spec", {"max_turns": 30, "max_cost_usd": 2.5})
        self.assertEqual(cmd[:2], ["claude", "-p"])
        for flag in ("--max-turns", "--max-budget-usd", "--output-format", "--permission-mode"):
            self.assertIn(flag, cmd)
        self.assertNotIn("Bash", " ".join(cmd))


class ExecutionBlocking(PipelineCase):
    def blocked(self, agent, status="blocked", record=None):
        log = self.go(agent=agent, record=record)
        self.assertEqual(log["status"], status, log["problems"])
        self.assertEqual(self.gh.pushed + self.gh.created, [])
        self.assert_clean_main()
        return log

    def test_protected_file_change(self):
        self.blocked(dev_agent.MockAgent(writes={"tools/evil.py": "x=1\n"}))

    def test_core_doc_change(self):
        self.blocked(dev_agent.MockAgent(writes={"docs/GDD.md": "new rules\n"}))

    def test_workflow_change(self):
        self.blocked(dev_agent.MockAgent(writes={".github/workflows/x.yml": "on: push\n"}))

    def test_outside_allowed_scope(self):
        self.blocked(dev_agent.MockAgent(writes={"README.md": "edited\n"}))

    def test_rule_sensitive_goes_to_approval(self):
        self.blocked(dev_agent.MockAgent(writes={"game/data/balance/hp.tres": "hp=1\n"}), "approval_pending",
                     record=self.record(task=task(allowed_paths=["game/"])))

    def test_secret_in_change_is_blocked_and_not_logged(self):
        secret = "sk-" + "abcdefghij0123456789XYZ"
        log = self.blocked(dev_agent.MockAgent(writes={"game/scenes/key.gd": "var k = '%s'\n" % secret}))
        with open(log["log_path"], encoding="utf-8") as f:
            self.assertNotIn(secret, f.read())

    def test_too_many_files(self):
        self.cfg["limits"]["max_changed_files"] = 1
        self.blocked(dev_agent.MockAgent(writes={"game/scenes/a.gd": "a\n", "game/scenes/b.gd": "b\n"}))

    def test_no_change(self):
        self.blocked(dev_agent.MockAgent())

    def test_gate_fail_pattern(self):
        self.cfg["quality"]["gates"][1].update(command=[sys.executable, "-c", "print('FAIL test_x')"],
                                               fail_patterns=["(?m)^FAIL\\b"])
        log = self.blocked(dev_agent.MockAgent(writes={"game/scenes/p.gd": "x\n"}))
        self.assertIn("godot_tests", " ".join(log["problems"]))

    def test_gate_nonzero_exit_stops_before_pr(self):
        self.cfg["quality"]["gates"][2]["command"] = [sys.executable, "-c", "import sys; sys.exit(1)"]
        log = self.blocked(dev_agent.MockAgent(writes={"game/scenes/p.gd": "x\n"}))
        self.assertIn("bot_repro_same_seed", " ".join(log["problems"]))
        self.assertEqual(self.store.state()["status"], "blocked")

    def test_missing_gate_tool_is_not_a_pass(self):
        self.cfg["quality"]["gates"][0]["command"] = ["definitely-not-a-real-tool-xyz"]
        self.blocked(dev_agent.MockAgent(writes={"game/scenes/p.gd": "x\n"}))

    def test_no_gates_configured(self):
        self.cfg["quality"]["gates"] = []
        self.blocked(dev_agent.MockAgent(writes={"game/scenes/p.gd": "x\n"}))

    def test_invariant_file_changed_by_gate(self):
        save = os.path.join(self.tmp, "save.cfg")
        with open(save, "w") as f:
            f.write("real save\n")
        self.cfg["quality"]["invariant_files"] = [save]
        self.cfg["quality"]["gates"][1]["command"] = [
            sys.executable, "-c", "open(%r, 'a').write('x')" % save]
        log = self.blocked(dev_agent.MockAgent(writes={"game/scenes/p.gd": "x\n"}))
        self.assertIn("보존 파일", " ".join(log["problems"]))

    def test_invariant_file_created_by_gate(self):
        save = os.path.join(self.tmp, "absent.cfg")
        self.cfg["quality"]["invariant_files"] = [save]
        self.cfg["quality"]["gates"][0]["command"] = [sys.executable, "-c", "open(%r, 'w').write('x')" % save]
        self.blocked(dev_agent.MockAgent(writes={"game/scenes/p.gd": "x\n"}))

    def test_time_limit(self):
        self.blocked(dev_agent.MockAgent(writes={"game/scenes/p.gd": "x\n"}, duration_sec=99999))

    def test_cost_limit(self):
        self.cfg["limits"]["max_cost_usd"] = 1.0
        self.blocked(dev_agent.MockAgent(writes={"game/scenes/p.gd": "x\n"}, cost_usd=5.0))

    def test_turn_limit(self):
        self.blocked(dev_agent.MockAgent(writes={"game/scenes/p.gd": "x\n"}, turns=999))

    def test_agent_error_no_retry_and_token_redacted(self):
        os.environ["GH_TOKEN"] = FAKE_TOKEN
        try:
            log = self.blocked(dev_agent.MockAgent(error="boom " + FAKE_TOKEN))
        finally:
            del os.environ["GH_TOKEN"]
        self.assertEqual(self.agent.calls, 1)
        with open(log["log_path"], encoding="utf-8") as f:
            self.assertNotIn(FAKE_TOKEN, f.read())

    def test_dirty_worktree(self):
        self.write("game/scenes/menu.gd", "dirty\n")
        log = self.go()
        self.assertEqual(log["status"], "blocked")
        self.assertEqual(self.agent.calls, 0)

    def test_push_failure_keeps_local_branch_for_human(self):
        self.gh.push_error = True
        log = self.go()
        self.assertEqual(log["status"], "blocked")
        self.assertEqual(run_git(self.root, "rev-parse", "--abbrev-ref", "HEAD"), "main")
        self.assertEqual(run_git(self.root, "rev-parse", "main"), self.head)
        self.assertIn("task/GD-UX-101", run_git(self.root, "branch", "--list", "task/*"))

    def test_lock_released_after_failure(self):
        self.go(agent=dev_agent.MockAgent(writes={"tools/x.py": "x\n"}))
        git_dir = run_git(self.root, "rev-parse", "--absolute-git-dir")
        self.assertFalse(os.path.exists(os.path.join(git_dir, "studio-dev-agent.lock")))


class TaskScope(PipelineCase):
    def rejected(self, **task_over):
        log = self.go(record=self.record(task=task(**task_over)))
        self.assertEqual(log["status"], "rejected", log["problems"])
        self.assertEqual(self.agent.calls, 0)
        self.assertEqual(self.store.issues, [])
        self.assert_clean_main()
        return log

    def test_auto03_spec_without_allowed_paths_is_not_executed(self):
        t = task()
        del t["allowed_paths"], t["forbidden_paths"]
        self.assertEqual(director.validate_task(t), [])  # still a valid AUTO-03 spec for the director
        log = self.go(record=self.record(task=t))
        self.assertEqual(log["status"], "rejected")
        self.assertIn("allowed_paths", " ".join(log["problems"]))

    def test_empty_allowed_paths(self):
        self.rejected(allowed_paths=[])

    def test_too_broad_or_unsafe_paths(self):
        for bad in (["*"], ["**"], ["/"], ["."], ["../game/"], ["/etc/passwd"], ["C:/x"], ["game/../tools/"]):
            self.store = FakeIssueStore()
            self.rejected(allowed_paths=bad)

    def test_no_intersection_with_project_allowed(self):
        self.rejected(allowed_paths=["README.md", "other/"])

    def test_only_protected_paths(self):
        self.rejected(allowed_paths=["game/tests/test_save_guard.gd"])

    def test_change_outside_task_scope_inside_project_scope(self):
        log = self.go(agent=dev_agent.MockAgent(writes={"game/autoload_x.gd": "x\n"}))
        self.assertEqual(log["status"], "blocked")
        self.assertIn("과제 허용 범위 밖", " ".join(log["problems"]))

    def test_forbidden_path_change(self):
        log = self.go(agent=dev_agent.MockAgent(writes={"game/scenes/legacy/old.gd": "changed\n"}))
        self.assertEqual(log["status"], "blocked")
        self.assertIn("과제 금지 경로", " ".join(log["problems"]))

    def test_delete_inside_scope_passes(self):
        log = self.go(agent=dev_agent.MockAgent(deletes=["game/scenes/menu.gd"]))
        self.assertEqual(log["status"], "pr_requested", log["problems"])

    def test_delete_protected_blocked(self):
        log = self.go(agent=dev_agent.MockAgent(deletes=["tools/keep.py"]))
        self.assertEqual(log["status"], "blocked")
        self.assertIn("삭제 tools/keep.py", " ".join(log["problems"]))
        self.assert_clean_main()

    def test_delete_outside_scope_blocked(self):
        log = self.go(agent=dev_agent.MockAgent(deletes=["README.md"]))
        self.assertEqual(log["status"], "blocked")

    def test_rename_out_of_scope_blocked(self):
        log = self.go(agent=dev_agent.MockAgent(renames={"game/scenes/menu.gd": "game/menu.gd"}))
        self.assertEqual(log["status"], "blocked")
        text = " ".join(log["problems"])
        self.assertIn("추가 game/menu.gd", text)
        self.assert_clean_main()

    def test_rename_into_protected_blocked(self):
        log = self.go(agent=dev_agent.MockAgent(renames={"game/scenes/menu.gd": "tools/menu.gd"}))
        self.assertEqual(log["status"], "blocked")

    def test_project_scope_intersection_used(self):
        # task asks for docs/ but the project only allows docs/GAME_STATE.md there
        rec = self.record(task=task(allowed_paths=["docs/", "game/scenes/"]))
        log = self.go(record=rec, agent=dev_agent.MockAgent(writes={"docs/OTHER.md": "x\n"}))
        self.assertEqual(log["status"], "blocked")
        self.assertIn("프로젝트 허용 범위 밖", " ".join(log["problems"]))

    def test_director_validates_path_fields(self):
        self.assertTrue(director.validate_task(task(allowed_paths="game/")))
        self.assertTrue(director.validate_task(task(forbidden_paths=[""])))
        self.assertEqual(director.validate_task(task()), [])
        self.assertIn("allowed_paths", qa_review.PLAN_INSTRUCTIONS)


class LedgerPersistence(PipelineCase):
    def test_success_recorded_persistently(self):
        log = self.go()
        self.assertEqual(log["status"], "pr_requested")
        self.assertEqual(log["ledger"], "recorded")
        st = self.store.state()
        self.assertEqual((st["task_id"], st["status"], st["runs"]), ("GD-UX-101", "in_review", 1))
        self.assertEqual([h["event"] for h in st["history"]], ["start", "finish"])
        fin = st["history"][-1]
        self.assertEqual(fin["pr"], log["pr"])
        self.assertEqual(fin["commit"], log["commit"])
        self.assertEqual(fin["usage"]["cost_usd"], 0.0)
        self.assertEqual(len(self.store.comments), 1)

    def test_failure_recorded_with_reason(self):
        self.go(agent=dev_agent.MockAgent(writes={"tools/x.py": "x\n"}))
        st = self.store.state()
        self.assertEqual(st["status"], "blocked")
        self.assertTrue(st["history"][-1]["problems"])
        self.assertEqual(st["history"][-1]["result"], "blocked")

    def test_runner_reset_does_not_allow_rerun(self):
        """Fresh runner: no local run logs, new checkout — the Issue ledger still blocks the task."""
        self.go(agent=dev_agent.MockAgent(writes={"tools/x.py": "x\n"}))
        shutil.rmtree(self.out)
        log = self.go(run_id="2002")
        self.assertEqual(log["status"], "rejected")
        self.assertIn("실행 기록상 이미 실행된 과제", " ".join(log["problems"]))
        self.assertEqual(self.agent.calls, 0)
        self.assertEqual(self.store.state()["runs"], 1)

    def test_unreadable_ledger_blocks_everything(self):
        self.store.fail.add("list")
        for dry in (True, False):
            log = self.go(dry_run=dry)
            self.assertEqual(log["status"], "rejected")
            self.assertIn("실행 기록 확인 불가", " ".join(log["problems"]))
            self.assertEqual(self.agent.calls, 0)

    def test_unreadable_ledger_blocks_paid_agent(self):
        self.store.fail.add("list")
        log = self.go(agent=dev_agent.ClaudeCodeAgent())
        self.assertEqual(log["status"], "rejected")
        self.assertEqual(log["paid_calls"], 0)

    def test_malformed_ledger_issue(self):
        self.store.issues.append({"number": 1, "body": run_ledger.MARKER % "GD-X-1" + "\n```json\n{bad\n```"})
        log = self.go()
        self.assertEqual(log["status"], "rejected")
        self.assertEqual(self.agent.calls, 0)

    def test_duplicate_ledger_issues(self):
        led = run_ledger.Ledger(self.store, clock=lambda: NOW)
        led.load()
        led.claim({"task_id": "GD-X-1", "goal": "g"}, "r1", "c", "mock")
        self.store.issues.append(dict(self.store.issues[0], number=2))
        log = self.go()
        self.assertEqual(log["status"], "rejected")

    def test_other_task_in_progress_across_runs(self):
        led = run_ledger.Ledger(self.store, clock=lambda: NOW).load()
        led.claim({"task_id": "GD-OT-001", "goal": "other"}, "r0", "c", "mock")  # crashed runner, never finished
        log = self.go()
        self.assertEqual(log["status"], "rejected")
        self.assertIn("GD-OT-001", " ".join(log["problems"]))

    def test_claim_write_failure_blocks_agent(self):
        self.store.fail.add("create")
        log = self.go()
        self.assertEqual(log["status"], "rejected")
        self.assertEqual(self.agent.calls, 0)
        self.assert_clean_main()

    def test_finish_failure_leaves_claim_and_blocks_next_run(self):
        orig = self.store.update

        def failing_update(number, body):
            if '"event": "finish"' in body:
                raise run_ledger.LedgerError("HTTP 502")
            orig(number, body)
        self.store.update = failing_update
        log = self.go()
        self.assertEqual(log["ledger"], "finish_failed")
        self.assertEqual(self.store.state()["status"], "in_progress")
        self.store.update = orig
        self.gh.branches.clear()
        log2 = run_ledger.Ledger(self.store).load()
        self.assertEqual(log2.active(), ["GD-UX-101"])

    def test_dry_run_reads_but_never_writes_ledger(self):
        log = self.go(dry_run=True)
        self.assertEqual(log["status"], "dry_run_ok")
        self.assertEqual(log["ledger"], "read")
        self.assertEqual(self.store.issues, [])

    def test_secret_redacted_in_ledger(self):
        os.environ["GH_TOKEN"] = FAKE_TOKEN
        try:
            self.go(agent=dev_agent.MockAgent(error="boom " + FAKE_TOKEN))
        finally:
            del os.environ["GH_TOKEN"]
        text = json.dumps(self.store.issues) + json.dumps(self.store.comments)
        self.assertNotIn(FAKE_TOKEN, text)


class RegistryTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.path = os.path.join(self.tmp, "tasks.json")
        with open(self.path, "w", encoding="utf-8") as f:
            json.dump({"tasks": [{"task_id": "A-001", "area": "x", "goal": "g", "status": "open"}]}, f)
        self.reg = task_registry.Registry(self.path, clock=lambda: NOW).load()

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def test_transitions_and_history(self):
        self.reg.transition("A-001", "in_progress", "start", "r1")
        self.reg.transition("A-001", "in_review", "pr", "r1", pr="u")
        self.reg.save()
        t = task_registry.Registry(self.path).load().get("A-001")
        self.assertEqual(t["status"], "in_review")
        self.assertEqual([h["to"] for h in t["history"]], ["in_progress", "in_review"])
        self.assertEqual(t["runs"], 1)

    def test_invalid_transitions(self):
        with self.assertRaises(task_registry.RegistryError):
            self.reg.transition("A-001", "in_review", "skip", "r")
        with self.assertRaises(task_registry.RegistryError):
            self.reg.transition("A-001", "done", "pr opened", "r")
        self.reg.transition("A-001", "blocked", "x", "r")
        with self.assertRaises(task_registry.RegistryError):
            self.reg.transition("A-001", "in_progress", "auto", "r")  # blocked -> only open (human)

    def test_done_needs_merge_evidence(self):
        self.reg.transition("A-001", "in_progress", "s", "r")
        self.reg.transition("A-001", "in_review", "pr", "r")
        with self.assertRaises(task_registry.RegistryError):
            self.reg.mark_done("A-001", "abc", is_merged=lambda sha: False)
        with self.assertRaises(task_registry.RegistryError):
            self.reg.mark_done("A-001", "", is_merged=lambda sha: True)
        self.reg.mark_done("A-001", "abc", is_merged=lambda sha: True)
        self.assertEqual(self.reg.get("A-001")["status"], "done")

    def test_single_in_progress(self):
        self.reg.add({"task_id": "B-002", "area": "x", "goal": "h"}, "r")
        self.reg.transition("A-001", "in_progress", "s", "r")
        with self.assertRaises(task_registry.RegistryError):
            self.reg.transition("B-002", "in_progress", "s", "r")

    def test_add_duplicate_rejected(self):
        with self.assertRaises(task_registry.RegistryError):
            self.reg.add({"task_id": "a-001", "area": "x", "goal": "g"}, "r")

    def test_malformed_registry(self):
        for content in ("{bad", json.dumps({"tasks": [{"task_id": "A"}]}), json.dumps({"x": []}),
                        json.dumps({"tasks": [{"task_id": "A", "area": "a", "goal": "g", "status": "wip"}]})):
            with open(self.path, "w", encoding="utf-8") as f:
                f.write(content)
            with self.assertRaises(task_registry.RegistryError):
                task_registry.Registry(self.path).load()

    def test_lock_exclusive(self):
        lock_path = os.path.join(self.tmp, "x.lock")
        a = task_registry.Lock(lock_path).acquire("a")
        with self.assertRaises(task_registry.LockError):
            task_registry.Lock(lock_path).acquire("b")
        a.release()
        task_registry.Lock(lock_path).acquire("c").release()


class EngineIsGeneric(unittest.TestCase):
    """The common engine reads project specifics from the studio config only."""

    def read(self, name):
        with open(os.path.join(HERE, name), encoding="utf-8") as f:
            return f.read()

    def test_no_project_specific_strings(self):
        for name in ("dev_agent.py", "task_registry.py", "run_ledger.py"):
            src = self.read(name).lower()
            for word in ("godot", "아기", "baby", "game/", "tasks.json", "gdd", "qa_rules", "부모"):
                self.assertNotIn(word, src, "%s contains %r" % (name, word))

    def test_no_merge_and_no_base_branch_push(self):
        src = self.read("dev_agent.py")
        self.assertNotIn("/merge", src)
        self.assertNotIn("def merge", src)
        self.assertNotIn("auto_merge", src)

    def test_config_protects_governance_files(self):
        cfg = base_config()
        for p in ("QA_RULES.md", "docs/GDD.md", "docs/DECISIONS.md", "docs/AI_BUDGET.md", ".github/", "tools/",
                  "studio.config.json"):
            self.assertIn(p, cfg["paths"]["protected"])
        self.assertFalse(cfg["execution"]["enabled"])
        self.assertFalse(cfg["execution"]["budget_approved"])
        self.assertIsNone(cfg["limits"]["max_cost_usd"])

    def test_real_config_reuses_existing_qa(self):
        cfg = load_real_config()
        names = [g["name"] for g in cfg["quality"]["gates"]]
        self.assertEqual(names, ["script_errors", "godot_tests", "bot_repro_same_seed"])
        self.assertTrue(any("save.cfg" in p for p in cfg["quality"]["invariant_files"]))
        with open(os.path.join(HERE, "quality_gate.sh"), encoding="utf-8") as f:
            gate = f.read()
        for reused in ("tools/run_godot_tests.sh", "tools/bot_metrics.py finalize", "tools/bot_metrics.py compare",
                       "SCRIPT ERROR|Parse Error|Failed to load script", "XDG_DATA_HOME"):
            self.assertIn(reused, gate)


if __name__ == "__main__":
    unittest.main()

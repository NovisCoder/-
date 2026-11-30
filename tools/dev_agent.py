#!/usr/bin/env python3
"""Autonomous developer pipeline (AUTO-04, common studio engine).

Takes the director's plan-mode task file (director-task.json) and runs, once and without retry:

  intake  -> trusted source? (workflow / repo / branch / event / conclusion / commit SHA)
          -> task spec valid, status=ok, route=auto_candidate, independent re-classification
          -> stale? duplicate (registry, remote branch, open PR)? another task in progress? prerequisites done?
  policy  -> category allowed, agent allowed (real agent: enabled + approved + budget set), run count
  execute -> task branch -> structured spec to the agent -> limits (time / cost / turns)
          -> REAL diff verification (protected / outside allowed / rule-sensitive / secrets / size)
          -> every configured quality gate + invariant files -> registry in_review -> commit on the task
             branch -> push -> draft PR request
  record  -> persistent ledger Issue per task (run_ledger.py) + redacted run log JSON
             (+ registry history on the task branch)

A file may change only if it matches the task's `allowed_paths` AND the project's allowed paths, and
none of the task's `forbidden_paths` or the project's protected paths (added / modified / deleted /
renamed alike). A task without a clear `allowed_paths` is never executed.

Never: commit to the base branch, merge, auto-retry, print secrets. `execution_permitted` in the task
file is ignored: only this module's own policy decides. Project-specific values (paths, test command,
protected files, limits) come from the studio config file only — nothing project-specific is hardcoded.

Limitation: path checks cannot prove that a change inside an allowed file leaves the core rules
unchanged (e.g. a constant edited in an allowed script). Rule-sensitive paths are routed to approval,
tests must pass, and the merge stays a human decision.
"""
import argparse
import datetime
import fnmatch
import glob
import hashlib
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import director  # noqa: E402  (task spec format + classification, AUTO-03)
import run_ledger  # noqa: E402
import task_registry  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_CONFIG = "studio.config.json"
SHA_RE = re.compile(r"^[0-9a-f]{40}$")
SECRET_ENV_NAMES = ("ANTHROPIC_API_KEY", "CLAUDE_CODE_OAUTH_TOKEN", "OPENAI_API_KEY", "GH_TOKEN", "GITHUB_TOKEN")
SECRET_PATTERNS = (
    re.compile(r"sk-[A-Za-z0-9_\-]{8,}"),
    re.compile(r"gh[pousr]_[A-Za-z0-9]{16,}"),
    re.compile(r"github_pat_[A-Za-z0-9_]{16,}"),
    re.compile(r"AKIA[0-9A-Z]{16}"),
    re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----"),
    re.compile(r"(?i)(bearer\s+)[A-Za-z0-9._\-]{8,}"),
)
LIMITATION = ("경로 검사는 허용 경로 안의 의미적 규칙 변경(예: 허용 파일 안의 수치·조건 수정)을 완전히 검증하지 못함 → "
              "규칙 민감 경로는 승인 대기, 테스트 통과 필수, 병합은 사용자 결정")


def redact(text):
    text = str(text)
    for name in SECRET_ENV_NAMES:
        value = os.environ.get(name, "")
        if len(value) >= 8:
            text = text.replace(value, "[REDACTED]")
    for pattern in SECRET_PATTERNS:
        text = pattern.sub(lambda m: (m.group(1) if m.groups() else "") + "[REDACTED]", text)
    return text


class Stop(Exception):
    """Pipeline stop with a result status."""

    def __init__(self, status, problems):
        Exception.__init__(self, status)
        self.status = status
        self.problems = problems if isinstance(problems, list) else [problems]


class AgentDisabled(RuntimeError):
    pass


# ---- config --------------------------------------------------------------------------------------
def load_config(path):
    with open(path, encoding="utf-8") as f:
        cfg = json.load(f)
    for key in ("project", "quality", "intake", "paths", "limits", "execution"):
        if not isinstance(cfg.get(key), dict):
            raise ValueError("설정 파일에 %s 항목 없음" % key)
    return cfg


# ---- shell ---------------------------------------------------------------------------------------
def sh(argv, cwd, timeout=120, check=False):
    try:
        p = subprocess.run(argv, cwd=cwd, capture_output=True, text=True, encoding="utf-8", errors="replace",
                           timeout=timeout)
    except subprocess.TimeoutExpired:
        return 124, "TIMEOUT after %ss" % timeout
    except OSError as error:
        return 127, "실행 실패: %s" % error
    out = (p.stdout or "") + (p.stderr or "")
    if check and p.returncode != 0:
        raise Stop("blocked", "명령 실패 (%s): %s" % (" ".join(argv[:3]), redact(out[-500:])))
    return p.returncode, out


def git(root, *args, check=True, timeout=120):
    return sh(["git"] + list(args), root, timeout=timeout, check=check)[1].strip()


# ---- agents --------------------------------------------------------------------------------------
class MockAgent:
    """Scripted agent for pipeline validation: writes the given files, costs nothing, no network."""
    name = "mock"
    paid = False

    def __init__(self, writes=None, deletes=None, renames=None, cost_usd=0.0, turns=1, duration_sec=0, error=None):
        self.writes, self.deletes, self.renames = writes or {}, deletes or [], renames or {}
        self.cost_usd, self.turns, self.duration_sec, self.error = cost_usd, turns, duration_sec, error
        self.calls = 0

    def run(self, prompt, root, limits):
        self.calls += 1
        if self.error:
            raise RuntimeError(self.error)
        for rel, content in self.writes.items():
            path = os.path.join(root, rel)
            os.makedirs(os.path.dirname(path) or root, exist_ok=True)
            with open(path, "w", encoding="utf-8", newline="\n") as f:
                f.write(content)
        for rel in self.deletes:
            os.remove(os.path.join(root, rel))
        for old, new in self.renames.items():
            os.makedirs(os.path.dirname(os.path.join(root, new)), exist_ok=True)
            os.replace(os.path.join(root, old), os.path.join(root, new))
        return {"cost_usd": self.cost_usd, "turns": self.turns, "duration_sec": self.duration_sec}


class ClaudeCodeAgent:
    """Claude Code headless CLI (`claude -p`). Real calls are disabled in AUTO-04: run() always refuses.

    Enabling it needs, all approved by the user: an auth secret (subscription OAuth token or API key),
    execution.enabled / real_agent_approved / budget_approved in the config, a numeric max_cost_usd,
    and changing REAL_CALLS_ENABLED below in a reviewed PR.
    """
    name = "claude"
    paid = True
    REAL_CALLS_ENABLED = False

    def command(self, prompt, limits):
        argv = ["claude", "-p", prompt, "--output-format", "json",
                "--max-turns", str(int(limits["max_turns"])),
                "--permission-mode", "dontAsk",
                "--allowedTools", "Read,Edit,Write,Glob,Grep"]
        if isinstance(limits.get("max_cost_usd"), (int, float)):
            argv += ["--max-budget-usd", str(limits["max_cost_usd"])]
        return argv

    def run(self, prompt, root, limits):
        raise AgentDisabled("실제 Claude 호출은 AUTO-04 에서 비활성 (사용자 승인·예산 확정 후 별도 PR 로 활성화)")


# ---- GitHub --------------------------------------------------------------------------------------
class GitHubClient:
    """Minimal REST client. Has no merge operation on purpose."""

    def __init__(self, repo, token, root):
        self.repo, self.token, self.root = repo, token, root

    def _req(self, path, payload=None, method=None):
        headers = {"Accept": "application/vnd.github+json", "User-Agent": "studio-dev-agent"}
        if self.token:
            headers["Authorization"] = "Bearer " + self.token
        data = None
        if payload is not None:
            headers["Content-Type"] = "application/json"
            data = json.dumps(payload).encode("utf-8")
        req = urllib.request.Request("https://api.github.com/repos/%s%s" % (self.repo, path), data=data,
                                     headers=headers, method=method)
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                return r.status, json.loads(r.read().decode("utf-8") or "null")
        except urllib.error.HTTPError as error:
            return error.code, None

    def ledger_store(self, label):
        return run_ledger.IssueStore(self._req, label)

    def run_meta(self, run_id):
        code, data = self._req("/actions/runs/%s" % int(run_id))
        if code != 200 or not isinstance(data, dict):
            raise Stop("rejected", "계획 실행(run %s) 정보를 가져오지 못함 (HTTP %s)" % (run_id, code))
        return {"path": data.get("path"), "head_branch": data.get("head_branch"), "event": data.get("event"),
                "conclusion": data.get("conclusion"), "head_sha": data.get("head_sha"),
                "repository": (data.get("repository") or {}).get("full_name"), "created_at": data.get("created_at")}

    def branch_exists(self, branch):
        code, _ = self._req("/branches/%s" % branch)
        if code not in (200, 404):
            raise Stop("rejected", "원격 브랜치 확인 실패 (HTTP %s)" % code)
        return code == 200

    def open_prs(self, branch):
        owner = self.repo.split("/")[0]
        code, data = self._req("/pulls?state=open&head=%s:%s" % (owner, branch))
        if code != 200:
            raise Stop("rejected", "열린 PR 확인 실패 (HTTP %s)" % code)
        return [p.get("html_url") for p in data or []]

    def push(self, branch):
        code, out = sh(["git", "push", "origin", "refs/heads/%s:refs/heads/%s" % (branch, branch)], self.root, 300)
        if code != 0:
            raise Stop("blocked", "push 실패: %s" % redact(out[-400:]))

    def create_pr(self, title, head, base, body):
        code, data = self._req("/pulls", {"title": title, "head": head, "base": base, "body": body, "draft": True},
                               method="POST")
        if code != 201:
            raise Stop("blocked", "PR 생성 실패 (HTTP %s) — 브랜치는 push 됨" % code)
        return data.get("html_url")


# ---- checks --------------------------------------------------------------------------------------
def _norm_path(p):
    return (p or "").split("@")[0]


def verify_source(record, meta, cfg, repo):
    """The task file must come from the trusted plan workflow run on the trusted branch, same commit."""
    intake, problems = cfg["intake"], []
    workflow = _norm_path(meta.get("path"))
    if not workflow or workflow not in (intake["trusted_workflow"], intake.get("trusted_manual_workflow")):
        problems.append("신뢰할 수 없는 워크플로: %r" % meta.get("path"))
    if meta.get("repository") != repo:
        problems.append("저장소 불일치: %r" % meta.get("repository"))
    if meta.get("head_branch") != intake["trusted_branch"]:
        problems.append("신뢰 브랜치가 아님: %r (필요: %s)" % (meta.get("head_branch"), intake["trusted_branch"]))
    if meta.get("event") not in intake["trusted_events"]:
        problems.append("허용되지 않은 실행 이벤트: %r" % meta.get("event"))
    if meta.get("conclusion") != "success":
        problems.append("계획 실행이 성공하지 않음: %r" % meta.get("conclusion"))
    commit = record.get("commit") if isinstance(record, dict) else None
    if not isinstance(commit, str) or not SHA_RE.match(commit):
        problems.append("과제 파일의 commit SHA 형식 오류: %r" % commit)
    elif meta.get("head_sha") != commit:  # also binds the downloaded artifact to the plan run's commit
        problems.append("커밋 SHA 불일치: 과제 %s / 실행 %s" % (commit[:12], str(meta.get("head_sha"))[:12]))
    return problems


def verify_record(record):
    """status ok + route auto_candidate + valid spec + independent re-classification -> (task, route)."""
    if not isinstance(record, dict) or not isinstance(record.get("task"), dict):
        raise Stop("rejected", "과제 파일 형식 오류 (task 객체 없음)")
    if record.get("status") != "ok":
        raise Stop("rejected", "과제 상태가 ok 아님: %r" % record.get("status"))
    task = record["task"]
    problems = director.validate_task(task)
    if problems:
        raise Stop("rejected", ["과제 명세 형식 오류: " + p for p in problems])
    route, notes = director.classify(task)  # never trust the stored route alone
    if record.get("route") != "auto_candidate" or route != "auto_candidate":
        raise Stop("approval_pending", ["승인 대기 과제 → 실행하지 않음 (기록 %r, 재분류 %r)" % (record.get("route"), route)]
                   + [n for n in notes if "실행 권한" not in n])
    return task


def approval_digest(repo, record, agent):
    """Bind a manual approval to one repository, base commit, task spec and agent."""
    payload = json.dumps(
        {"repository": repo, "commit": record["commit"], "task": record["task"], "agent": agent},
        sort_keys=True, separators=(",", ":"), ensure_ascii=False, allow_nan=False,
    )
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()


def check_intake(task, record, meta, reg, cfg, root, github, prior_runs, clock, ledger):
    intake, prefix, problems = cfg["intake"], cfg["paths"]["branch_prefix"], []
    tid = task["task_id"]
    # persistent ledger (survives CI runner resets)
    past = ledger.get(tid)
    if past:
        problems.append("실행 기록상 이미 실행된 과제 %s (상태 %s, %d회) → 다시 실행하지 않음" % (tid, past.get("status"), past["runs"]))
        prior_runs = max(prior_runs, past["runs"])
    active = [t for t in ledger.active() if t.lower() != tid.lower()]
    if active:
        problems.append("실행 기록상 진행 중인 과제: %s (한 번에 하나만)" % ", ".join(active))
    # stale
    commit = record["commit"]
    code, _ = sh(["git", "merge-base", "--is-ancestor", commit, "HEAD"], root)
    if code != 0:
        problems.append("과제 기준 커밋 %s 가 현재 HEAD 의 조상이 아님 (stale 또는 다른 브랜치)" % commit[:12])
    else:
        behind = int(git(root, "rev-list", "--count", "%s..HEAD" % commit) or 0)
        if behind > intake["max_commits_behind"]:
            problems.append("stale: 과제 이후 %d 커밋 진행 (상한 %d)" % (behind, intake["max_commits_behind"]))
    created = meta.get("created_at")
    try:
        age = clock() - datetime.datetime.strptime(created, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=datetime.timezone.utc)
        if age.days >= intake["max_task_age_days"]:
            problems.append("stale: 과제 발행 후 %d일 경과 (상한 %d일)" % (age.days, intake["max_task_age_days"]))
    except (TypeError, ValueError):
        problems.append("계획 실행 시각을 확인할 수 없음: %r" % created)
    # duplicate
    existing = reg.get(tid)
    if existing:
        problems.append("이미 등록된 과제 %s (상태 %s) → 다시 실행하지 않음" % (tid, existing["status"]))
    dup = director.find_duplicate(task, reg.open_tasks())
    if dup and dup is not existing:
        problems.append("미완료 과제 %s 와 중복" % dup["task_id"])
    branch = prefix + tid
    if sh(["git", "rev-parse", "--verify", "--quiet", "refs/heads/" + branch], root)[0] == 0:
        problems.append("로컬 브랜치 %s 이미 있음" % branch)
    if github.branch_exists(branch):
        problems.append("원격 브랜치 %s 이미 있음" % branch)
    prs = github.open_prs(branch)
    if prs:
        problems.append("열린 PR 이미 있음: %s" % ", ".join(prs))
    if prior_runs >= cfg["limits"]["max_runs_per_task"]:
        problems.append("과제당 실행 횟수 상한 도달 (%d/%d) — 자동 재시도 없음" % (prior_runs, cfg["limits"]["max_runs_per_task"]))
    # concurrency
    busy = reg.in_progress()
    if busy:
        problems.append("다른 과제 진행 중: %s (한 번에 하나만)" % ", ".join(t["task_id"] for t in busy))
    # prerequisites
    for p in task["prerequisites"]:
        dep = reg.get(p.strip())
        if dep is None:
            problems.append("선행 작업 확인 불가: %r (등록부의 task_id 가 아님)" % p)
        elif dep["status"] != "done":
            problems.append("선행 작업 미완료: %s (%s)" % (dep["task_id"], dep["status"]))
    if problems:
        raise Stop("rejected", problems)
    return branch


def check_policy(task, cfg, agent):
    ex, lim, problems = cfg["execution"], cfg["limits"], []
    if task["decision_category"] not in ex["allowed_categories"]:
        problems.append("실행 정책: 분류 %s 는 자동 실행 대상 아님" % task["decision_category"])
    if agent.paid:
        if not ex.get("enabled"):
            problems.append("실행 정책: execution.enabled=false (실제 에이전트 비활성)")
        if not ex.get("real_agent_approved"):
            problems.append("실행 정책: 실제 에이전트 사용 승인 없음 (사용자 결정 필요)")
        if not ex.get("budget_approved"):
            problems.append("실행 정책: 예산 미확정 → 유료 실행 차단")
        if not isinstance(lim.get("max_cost_usd"), (int, float)) or lim["max_cost_usd"] <= 0:
            problems.append("실행 정책: 과제당 비용 상한(max_cost_usd) 미설정")
        if not getattr(agent, "REAL_CALLS_ENABLED", False):
            problems.append("실행 정책: 실제 Claude 호출 코드 비활성 (AUTO-04)")
    if problems:
        raise Stop("policy_blocked", problems)


def _match(path, patterns):
    for p in patterns:
        if p.endswith("/"):
            if path.startswith(p):
                return p
        elif fnmatch.fnmatch(path, p) or fnmatch.fnmatch(os.path.basename(path), p):
            return p
    return None


_BROAD = ("", ".", "./", "/", "*", "**", "**/*", "*/")


def _clean_rel(p):
    """Normalized repo-relative path pattern, or None if unsafe / unclear."""
    if not isinstance(p, str):
        return None
    q = p.strip().replace("\\", "/")
    while q.startswith("./"):
        q = q[2:]
    if q in _BROAD or q.startswith("/") or re.match(r"^[A-Za-z]:", q) or ".." in q.split("/"):
        return None
    return q


def _overlaps(task_pattern, project_pattern):
    """True if some path can match both patterns (prefix 'dir/', exact file or glob)."""
    a, b = task_pattern, project_pattern
    if a.endswith("/") and b.endswith("/"):
        return a.startswith(b) or b.startswith(a)
    if b.endswith("/"):
        return a.startswith(b)
    if a.endswith("/"):
        return b.startswith(a)
    return a == b or fnmatch.fnmatch(a, b) or fnmatch.fnmatch(b, a)


def task_scope(task):
    """Machine-checkable scope from the task spec: (allowed, forbidden). Raises Stop if missing/unclear.

    AUTO-03 specs without `allowed_paths` stay valid for the director, but are never executed here.
    """
    raw = task.get("allowed_paths")
    if not isinstance(raw, list) or not raw:
        raise Stop("rejected", "과제 명세에 allowed_paths 없음 → 변경 범위 불명확, 실행 차단")
    allowed, problems = [], []
    for p in raw:
        q = _clean_rel(p)
        if q is None:
            problems.append("allowed_paths 항목이 불명확하거나 너무 넓음: %r" % p)
        else:
            allowed.append(q)
    forbidden = []
    raw_forbidden = task.get("forbidden_paths", [])
    if not isinstance(raw_forbidden, list):
        problems.append("forbidden_paths 는 목록이어야 함")
        raw_forbidden = []
    for p in raw_forbidden:
        q = _clean_rel(p)
        if q is None:
            problems.append("forbidden_paths 항목이 불명확: %r" % p)
        else:
            forbidden.append(q)
    if problems:
        raise Stop("rejected", problems)
    return allowed, forbidden


def check_scope(task_allowed, cfg):
    """The task's allowed paths must intersect the project's allowed paths, outside protected paths."""
    project = cfg["paths"]["allowed"]
    usable = [a for a in task_allowed if any(_overlaps(a, b) for b in project)]
    if not usable:
        raise Stop("rejected", "과제 allowed_paths %s 가 프로젝트 허용 경로 %s 와 겹치지 않음 → 실행 차단" % (task_allowed, project))
    protected_only = [a for a in usable if _match(a.rstrip("/") + ("/x" if a.endswith("/") else ""), cfg["paths"]["protected"])]
    if len(protected_only) == len(usable):
        raise Stop("rejected", "과제 allowed_paths 가 보호 경로뿐임 → 실행 차단")
    return usable


def _staged_changes(root):
    """[(kind, path)] for every staged path; a rename is listed as delete(old) + add(new)."""
    out = git(root, "diff", "--cached", "--name-status", "--no-renames", "-z")
    parts = [p for p in out.split("\0") if p != ""]
    changes = []
    for i in range(0, len(parts) - 1, 2):
        changes.append((parts[i][:1], parts[i + 1]))
    return changes


def check_diff(root, cfg, task_allowed, task_forbidden):
    """Verify the REAL staged change (added / modified / deleted / renamed / mode). Raises Stop."""
    paths, lim = cfg["paths"], cfg["limits"]
    git(root, "add", "-A")
    changes = _staged_changes(root)
    files = [p for _, p in changes]
    if not files:
        raise Stop("blocked", "에이전트가 변경한 파일이 없음")
    kinds = {"A": "추가", "M": "수정", "D": "삭제", "T": "형식 변경"}
    violations, approval = [], []
    for kind, f in changes:
        label = "%s %s" % (kinds.get(kind, kind), f)
        hit = _match(f, paths["protected"])
        if hit:
            violations.append("보호 경로 %s (%s)" % (label, hit))
        elif _match(f, task_forbidden):
            violations.append("과제 금지 경로 %s" % label)
        elif not _match(f, paths["allowed"]):
            violations.append("프로젝트 허용 범위 밖 %s" % label)
        elif not _match(f, task_allowed):
            violations.append("과제 허용 범위 밖 %s" % label)
        elif _match(f, paths["rule_sensitive"]):
            approval.append("규칙 민감 경로 %s → 규칙 변경 가능성, 사용자 승인 필요" % label)
    if len(files) > lim["max_changed_files"]:
        violations.append("변경 파일 수 상한 초과: %d > %d" % (len(files), lim["max_changed_files"]))
    added, total = [], 0
    for line in git(root, "diff", "--cached", "--numstat", "--no-renames").splitlines():
        parts = line.split("\t")
        if len(parts) == 3:
            total += sum(int(x) for x in parts[:2] if x.isdigit())
    if total > lim["max_diff_lines"]:
        violations.append("변경 줄 수 상한 초과: %d > %d" % (total, lim["max_diff_lines"]))
    for line in git(root, "diff", "--cached", "-U0", "--no-renames").splitlines():
        if line.startswith("+") and not line.startswith("+++"):
            added.append(line[1:])
            if any(p.search(line) for p in SECRET_PATTERNS):
                violations.append("비밀값으로 보이는 문자열 추가 (내용은 기록하지 않음)")
    for name in SECRET_ENV_NAMES:
        value = os.environ.get(name, "")
        if len(value) >= 8 and any(value in a for a in added):
            violations.append("환경 비밀값이 변경에 포함됨: %s" % name)
    if violations:
        raise Stop("blocked", sorted(set(violations)))
    if approval:
        raise Stop("approval_pending", approval)
    return files, total


def _file_state(path):
    import hashlib
    if not os.path.exists(path):
        return "absent"
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def run_quality_gates(root, cfg):
    """Run every configured gate in order; all are required. Invariant files must be unchanged.

    Returns [(name, "pass")]. Raises Stop("blocked") on the first failure -> no PR.
    """
    q = cfg["quality"]
    gates = q.get("gates") or []
    if not gates:
        raise Stop("blocked", "품질 검증 단계가 설정되지 않음 → PR 생성하지 않음")
    invariants = [os.path.expandvars(os.path.expanduser(p)) for p in q.get("invariant_files", [])]
    before = {p: _file_state(p) for p in invariants}
    results = []
    for gate in gates:
        env_cmd = gate["command"]
        code, out = sh(env_cmd, root, timeout=gate.get("timeout_sec", 900))
        fails = [p for p in gate.get("fail_patterns", []) if re.search(p, out)]
        if code != 0 or fails:
            raise Stop("blocked", ["품질 검증 실패: %s (종료 코드 %s, 패턴 %s) → PR 생성하지 않음" % (gate["name"], code, fails or "-"),
                                   redact(out[-800:])])
        results.append((gate["name"], "pass"))
    changed = [p for p in invariants if _file_state(p) != before[p]]
    if changed:
        raise Stop("blocked", ["보존 파일 변경됨 (실제 저장 파일 등): %s → PR 생성하지 않음" % ", ".join(changed)])
    results.append(("invariant_files", "pass (%d개)" % len(invariants)))
    return results


def build_prompt(task, cfg, record, task_allowed, task_forbidden):
    """Structured spec for the agent. Lists the docs it must read; does not paste them."""
    p = cfg["paths"]
    spec = {
        "role": "lead developer implementing exactly one task",
        "task": task,
        "base_commit": record["commit"],
        "read_first": cfg.get("agent_context_docs", []),
        "editable_paths": {"task_allowed": task_allowed, "project_allowed": p["allowed"],
                           "rule": "a file may change only if it matches BOTH lists"},
        "forbidden_paths": task_forbidden,
        "protected_paths_never_edit": p["protected"],
        "rule_sensitive_paths_need_user_approval": p["rule_sensitive"],
        "rules": [
            "Implement only `scope`; never touch `out_of_scope`.",
            "Do not change core rules, planning documents, approval or cost policy, CI workflows or tools.",
            "Do not commit, push, merge or create branches; the pipeline does that after verification.",
            "Never write credentials, tokens or keys to any file or output.",
            "Add or update tests that prove `done_criteria`.",
        ],
        "limits": {k: cfg["limits"][k] for k in ("max_turns", "max_changed_files", "max_diff_lines")},
    }
    return json.dumps(spec, ensure_ascii=False, indent=2)


def count_prior_runs(out_dir, task_id):
    n = 0
    for path in glob.glob(os.path.join(out_dir, "run-*.json")):
        try:
            with open(path, encoding="utf-8") as f:
                log = json.load(f)
        except (OSError, ValueError):
            continue
        if log.get("task_id") == task_id and log.get("agent_started"):
            n += 1
    return n


LEDGER_STATUS = {"pr_requested": "in_review"}  # anything else that started -> blocked (a human re-opens)


# ---- pipeline ------------------------------------------------------------------------------------
def run(record, meta, cfg, root, agent, repo, github, run_id, out_dir, ledger, dry_run=True, clock=None,
        monotonic=None, approved_digest=""):
    """Run the pipeline once. Returns the run log dict (also written to out_dir).

    ledger: run_ledger.Ledger (persistent, survives CI resets). Unreadable -> nothing runs.
    """
    clock = clock or (lambda: datetime.datetime.now(datetime.timezone.utc))
    monotonic = monotonic or time.monotonic
    os.makedirs(out_dir, exist_ok=True)
    tid = (record.get("task") or {}).get("task_id") if isinstance(record, dict) else None
    log = {"run_id": str(run_id), "task_id": tid, "agent": agent.name, "dry_run": bool(dry_run),
           "status": None, "problems": [], "steps": [], "agent_started": False, "paid_calls": 0,
           "branch": None, "pr": None, "commit": None, "usage": {}, "quality": [], "ledger": None,
           "limitation": LIMITATION}
    step = log["steps"].append
    lock, base_branch, branch, created_branch, claimed = None, None, None, False, False
    try:
        problems = verify_source(record, meta, cfg, repo)
        if problems:
            raise Stop("rejected", problems)
        step("출처 확인: 신뢰 워크플로·저장소·브랜치·커밋 일치")
        task = verify_record(record)
        tid = log["task_id"] = task["task_id"]
        step("과제 명세 확인 + 독립 재분류: auto_candidate")
        task_allowed, task_forbidden = task_scope(task)
        task_allowed = check_scope(task_allowed, cfg)
        step("과제 변경 범위: %s (금지 %s) ∩ 프로젝트 허용 경로" % (task_allowed, task_forbidden or "-"))
        reg_path = os.path.join(root, cfg["intake"]["registry_path"])
        try:
            reg = task_registry.Registry(reg_path, clock=clock).load()
        except task_registry.RegistryError as error:
            raise Stop("rejected", str(error))
        try:
            ledger.load()
        except run_ledger.LedgerError as error:
            raise Stop("rejected", "실행 기록 확인 불가 → 실행 차단: %s" % error)
        log["ledger"] = "read"
        git_dir = git(root, "rev-parse", "--absolute-git-dir")
        try:
            lock = task_registry.Lock(os.path.join(git_dir, "studio-dev-agent.lock")).acquire(run_id)
        except task_registry.LockError as error:
            raise Stop("rejected", str(error))
        branch = check_intake(task, record, meta, reg, cfg, root, github, count_prior_runs(out_dir, tid), clock,
                              ledger)
        step("실행 기록·중복·동시 실행·선행 작업·stale 확인 통과")
        check_policy(task, cfg, agent)
        step("실행 정책 통과 (에이전트 %s)" % agent.name)
        if git(root, "rev-parse", "HEAD") != record["commit"]:
            raise Stop("approval_pending", "과제 기준 커밋과 현재 HEAD가 다름 → 현재 커밋에서 과제 재발행 필요")
        digest = approval_digest(repo, record, agent.name)
        prompt = build_prompt(task, cfg, record, task_allowed, task_forbidden)
        log["branch"] = branch
        if dry_run:
            log["planned"] = {"branch": branch, "base": cfg["project"]["base_branch"], "prompt_chars": len(prompt),
                              "base_commit": record["commit"], "approval_digest": digest,
                              "quality_gates": [g["name"] for g in cfg["quality"].get("gates", [])]}
            raise Stop("dry_run_ok", "dry-run: 브랜치·커밋·등록부·실행 기록·PR 변경 없음")

        if approved_digest != digest:
            raise Stop("approval_pending", "승인 코드가 없거나 현재 과제·기준 커밋·에이전트와 일치하지 않음")
        log["approval_digest"] = digest
        step("과제별 승인 범위 일치")
        if git(root, "status", "--porcelain"):
            raise Stop("blocked", "작업 트리가 깨끗하지 않음 → 실행 중단")
        try:
            ledger.claim(task, run_id, record["commit"], agent.name)
        except run_ledger.LedgerError as error:
            raise Stop("rejected", "실행 기록에 진행 상태를 남기지 못함 → 실행 차단: %s" % error)
        claimed = True
        log["ledger"] = "claimed"
        step("실행 기록 in_progress (실행 횟수 +1)")
        base_branch = git(root, "rev-parse", "--abbrev-ref", "HEAD")
        git(root, "switch", "-c", branch)
        created_branch = True
        reg.add(task, run_id)
        reg.transition(tid, "in_progress", "에이전트 실행 시작", run_id, branch=branch, base_commit=record["commit"])
        with open(os.path.join(out_dir, "prompt-%s.json" % tid), "w", encoding="utf-8") as f:
            f.write(redact(prompt))
        step("작업 브랜치 %s 생성, 등록부 in_progress" % branch)

        lim = cfg["limits"]
        log["agent_started"] = True
        start = monotonic()
        try:
            result = agent.run(prompt, root, lim) or {}
        except AgentDisabled as error:
            raise Stop("policy_blocked", str(error))
        except Exception as error:  # agent failure -> no retry
            raise Stop("blocked", "에이전트 실패 (재시도 없음): %s" % redact(error))
        if agent.paid:
            log["paid_calls"] += 1
        elapsed = max(monotonic() - start, float(result.get("duration_sec") or 0))
        cost = float(result.get("cost_usd") or 0)
        turns = int(result.get("turns") or 0)
        log["usage"] = {"duration_sec": round(elapsed, 1), "cost_usd": cost, "turns": turns,
                        "tokens": result.get("tokens"), "paid_calls": log["paid_calls"]}
        over = []
        if elapsed > lim["max_duration_sec"]:
            over.append("시간 상한 초과: %.0fs > %ss" % (elapsed, lim["max_duration_sec"]))
        if isinstance(lim.get("max_cost_usd"), (int, float)) and cost > lim["max_cost_usd"]:
            over.append("비용 상한 초과: $%.2f > $%.2f" % (cost, lim["max_cost_usd"]))
        if agent.paid and not isinstance(lim.get("max_cost_usd"), (int, float)):
            over.append("비용 상한 미설정 상태의 유료 실행")
        if turns > lim["max_turns"]:
            over.append("턴 상한 초과: %d > %d" % (turns, lim["max_turns"]))
        if over:
            raise Stop("blocked", over)
        step("에이전트 실행 완료 (한도 내)")

        files, lines = check_diff(root, cfg, task_allowed, task_forbidden)
        log["changed_files"] = files
        step("실제 diff 검증 통과: %d개 파일, %d줄 (추가·수정·삭제·이름 변경 포함)" % (len(files), lines))
        log["quality"] = run_quality_gates(root, cfg)
        step("품질 검증 통과: %s" % ", ".join(n for n, _ in log["quality"]))

        reg.transition(tid, "in_review", "검증·품질 게이트 통과, PR 요청", run_id, branch=branch)
        reg.save()
        git(root, "add", "--", cfg["intake"]["registry_path"])
        if git(root, "rev-parse", "--abbrev-ref", "HEAD") in (cfg["project"]["base_branch"], base_branch):
            raise Stop("blocked", "기준 브랜치에는 커밋하지 않음")
        msg = "feat(%s): %s\n\nAutomated by studio dev agent (%s), run %s.\nTask spec from director plan commit %s." % (
            tid, task["goal"][:60], agent.name, run_id, record["commit"])
        git(root, "-c", "user.name=studio-dev-agent", "-c", "user.email=studio-dev-agent@users.noreply.github.com",
            "commit", "-q", "-m", msg)
        log["commit"] = git(root, "rev-parse", "HEAD")
        step("작업 브랜치 커밋 %s" % log["commit"][:12])
        github.push(branch)
        body = "\n".join([
            "자동 개발 결과 (초안 PR — 자동 병합 없음, 병합은 사용자 결정)", "",
            "- 과제: %s — %s" % (tid, task["goal"]),
            "- 기준 커밋: %s / 실행: %s / 에이전트: %s" % (record["commit"], run_id, agent.name),
            "- 변경 파일: %s" % ", ".join(files),
            "- 품질 검증: %s" % ", ".join("%s=%s" % q for q in log["quality"]),
            "- 한계: %s" % LIMITATION])
        log["pr"] = github.create_pr("[%s] %s" % (tid, task["goal"][:80]), branch, cfg["project"]["base_branch"], body)
        step("초안 PR 요청 완료 (등록부 in_review — PR 만으로 done 처리하지 않음)")
        sh(["git", "switch", base_branch], root)
        log["status"] = "pr_requested"
    except Stop as stop:
        log["status"], log["problems"] = stop.status, [redact(p) for p in stop.problems]
        if created_branch:
            _rollback(root, base_branch, branch, log)
    except Exception as error:  # unexpected: stop, record, roll back — never retry
        log["status"], log["problems"] = "error", ["예상하지 못한 오류: %s" % redact(error)]
        if created_branch:
            _rollback(root, base_branch, branch, log)
    finally:
        if lock:
            lock.release()
    if claimed:
        try:
            ledger.finish(tid, run_id, log["status"], LEDGER_STATUS.get(log["status"], "blocked"), commit=log["commit"],
                          pr=log["pr"], usage=log["usage"], problems=log["problems"])
            log["ledger"] = "recorded"
        except run_ledger.LedgerError as error:
            # the claim stays in_progress, which blocks every later run until a human checks it
            log["ledger"] = "finish_failed"
            log["problems"].append("실행 기록 갱신 실패 (진행 중 상태로 남아 다음 실행 차단, 사람 확인 필요): %s" % redact(error))
    path = os.path.join(out_dir, "run-%s-%s.json" % (log["task_id"] or "unknown", run_id))
    with open(path, "w", encoding="utf-8") as f:
        f.write(redact(json.dumps(log, ensure_ascii=False, indent=2)))
    log["log_path"] = path
    return log


def _rollback(root, base_branch, branch, log):
    """Discard the agent's change and the task branch; the run log is the failure record."""
    if log.get("commit"):  # already committed (e.g. push / PR failed): keep the local branch for a human
        sh(["git", "switch", base_branch], root)
        log["steps"].append("커밋 후 실패: 로컬 브랜치 %s 보존 (사람 확인 필요)" % branch)
        return
    sh(["git", "reset", "-q", "--hard"], root)
    sh(["git", "clean", "-fdq"], root)
    sh(["git", "switch", base_branch], root)
    sh(["git", "branch", "-D", branch], root)
    log["steps"].append("변경 폐기, 작업 브랜치 삭제, %s 로 복귀" % base_branch)


def summary_md(log):
    lines = ["### 자동 개발 실행: %s — %s" % (log.get("task_id") or "-", log["status"]),
             "- 에이전트: %s / dry-run: %s / 유료 호출: %d회" % (log["agent"], log["dry_run"], log["paid_calls"])]
    lines.append("- 실행 기록(Issue): %s" % (log.get("ledger") or "확인 전 중단"))
    if log.get("planned"):
        lines.append("- 승인할 기준 커밋: `%s`" % log["planned"]["base_commit"])
        lines.append("- 승인 코드: `%s`" % log["planned"]["approval_digest"])
    lines += ["- " + s for s in log["steps"]] + ["- ⛔ " + p for p in log["problems"]]
    if log.get("pr"):
        lines.append("- PR: %s" % log["pr"])
    lines.append("- 한계: %s" % LIMITATION)
    return redact("\n".join(lines)) + "\n"


def main(argv=None):
    ap = argparse.ArgumentParser(description="Autonomous developer pipeline (one task, no retry)")
    ap.add_argument("--task", required=True, help="director-task.json from the plan workflow")
    ap.add_argument("--plan-run-id", required=True)
    ap.add_argument("--repo", default=os.environ.get("GITHUB_REPOSITORY", ""))
    ap.add_argument("--config", default=os.path.join(ROOT, DEFAULT_CONFIG))
    ap.add_argument("--agent", choices=("mock", "claude"), default="mock")
    ap.add_argument("--mock-script", default="", help="JSON {writes:{path:content}} for the mock agent")
    ap.add_argument("--dry-run", choices=("true", "false"), default="true")
    ap.add_argument("--approval-digest", default="", help="Approval code from the dry-run summary")
    ap.add_argument("--out", default=os.path.join(ROOT, "studio-runs"))
    args = ap.parse_args(argv)
    cfg = load_config(args.config)
    with open(args.task, encoding="utf-8") as f:
        record = json.load(f)
    if args.agent == "claude":
        agent = ClaudeCodeAgent()
    else:
        script = {}
        if args.mock_script:
            with open(args.mock_script, encoding="utf-8") as f:
                script = json.load(f)
        agent = MockAgent(writes=script.get("writes"))
    gh = GitHubClient(args.repo, os.environ.get("GH_TOKEN", ""), ROOT)
    try:
        meta = gh.run_meta(args.plan_run_id)
    except Stop as stop:
        print(redact("rejected: %s" % stop.problems))
        return 1
    ledger = run_ledger.Ledger(gh.ledger_store(cfg["intake"]["ledger_label"]), redact=redact)
    log = run(record, meta, cfg, ROOT, agent, args.repo, gh, os.environ.get("GITHUB_RUN_ID", "local"), args.out,
              ledger, dry_run=args.dry_run == "true", approved_digest=args.approval_digest.strip())
    md = summary_md(log)
    print(md)
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as f:
            f.write(md)
    return 0 if log["status"] in ("pr_requested", "dry_run_ok") else 1


if __name__ == "__main__":
    sys.exit(main())

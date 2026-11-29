#!/usr/bin/env python3
"""Persistent task run ledger on GitHub Issues (AUTO-04, common studio engine — no project values).

CI runners are wiped after every run, so neither local files nor the lock file can prove that a task
has not run before. One labelled Issue per task keeps, across runs:
  task_id, status, run count, per-run history (start / result, commit, PR, usage & cost, stop reason).
The Issue body holds the machine state in a ```json block after a hidden marker; every finished run
also adds a comment, so the history stays readable even if the body is edited.

If the ledger cannot be read or parsed, or a write cannot be confirmed, LedgerError is raised and the
caller must not run the agent (no paid run without a confirmed state). Nothing here commits to git.
"""
import datetime
import json
import re

MARKER = "<!-- studio-task-ledger:%s -->"
MARKER_RE = re.compile(r"<!-- studio-task-ledger:([^ ]+) -->")
JSON_RE = re.compile(r"```json\s*(.*?)```", re.S)
HISTORY_KEEP = 50
PAGES = 10


class LedgerError(Exception):
    """Ledger unreadable / malformed / write not confirmed -> block execution."""


class IssueStore:
    """GitHub Issues backend. `request(path, payload=None, method=None) -> (status, data)`."""

    def __init__(self, request, label):
        self.request, self.label = request, label

    def list(self):
        issues = []
        for page in range(1, PAGES + 1):
            code, data = self.request("/issues?state=all&per_page=100&page=%d&labels=%s" % (page, self.label))
            if code != 200 or not isinstance(data, list):
                raise LedgerError("실행 기록(Issue) 조회 실패 (HTTP %s)" % code)
            issues += [i for i in data if "pull_request" not in i]
            if len(data) < 100:
                return issues
        raise LedgerError("실행 기록 Issue 가 너무 많아 전부 확인하지 못함")

    def create(self, title, body):
        code, data = self.request("/issues", {"title": title, "body": body, "labels": [self.label]}, "POST")
        if code != 201:
            raise LedgerError("실행 기록 Issue 생성 실패 (HTTP %s)" % code)
        return data["number"]

    def update(self, number, body):
        code, _ = self.request("/issues/%d" % number, {"body": body}, "PATCH")
        if code != 200:
            raise LedgerError("실행 기록 갱신 실패 (HTTP %s)" % code)

    def comment(self, number, body):
        code, _ = self.request("/issues/%d/comments" % number, {"body": body}, "POST")
        if code != 201:
            raise LedgerError("실행 기록 댓글 실패 (HTTP %s)" % code)


def _now(clock):
    return clock().strftime("%Y-%m-%dT%H:%M:%SZ")


class Ledger:
    def __init__(self, store, clock=None, redact=str):
        self.store = store
        self.clock = clock or (lambda: datetime.datetime.now(datetime.timezone.utc))
        self.redact = redact
        self.entries = None

    def load(self):
        entries = {}
        for issue in self.store.list():
            m = MARKER_RE.search(issue.get("body") or "")
            if not m:
                continue
            tid = m.group(1)
            blocks = JSON_RE.findall(issue["body"])
            try:
                state = json.loads(blocks[-1])
            except (IndexError, ValueError):
                raise LedgerError("실행 기록 형식 오류: Issue #%s (%s) — 상태 확인 불가" % (issue.get("number"), tid))
            if not isinstance(state, dict) or state.get("task_id") != tid or not isinstance(state.get("runs"), int):
                raise LedgerError("실행 기록 내용 오류: Issue #%s (%s)" % (issue.get("number"), tid))
            if tid.lower() in entries:
                raise LedgerError("같은 과제의 실행 기록 Issue 가 여러 개: %s — 사람 확인 필요" % tid)
            entries[tid.lower()] = {"number": issue["number"], "state": state}
        self.entries = entries
        return self

    def get(self, task_id):
        e = self.entries.get((task_id or "").lower())
        return e["state"] if e else None

    def active(self):
        return [e["state"]["task_id"] for e in self.entries.values() if e["state"].get("status") == "in_progress"]

    def _body(self, state):
        last = state["history"][-1] if state["history"] else {}
        head = ["자동 개발 실행 기록 (자동 생성 — 직접 수정하면 다음 실행이 차단될 수 있음)", "",
                "- 과제: %s" % state["task_id"], "- 상태: %s / 실행 횟수: %d" % (state["status"], state["runs"]),
                "- 마지막 실행: %s %s" % (last.get("run_id", "-"), last.get("result", last.get("event", "-")))]
        return self.redact("%s\n%s\n\n```json\n%s\n```\n" % (
            MARKER % state["task_id"], "\n".join(head), json.dumps(state, ensure_ascii=False, indent=2)))

    def claim(self, task, run_id, commit, agent):
        """Mark the task in_progress (+1 run) and confirm by re-reading. Raises LedgerError."""
        tid = task["task_id"]
        entry = self.entries.get(tid.lower())
        state = dict(entry["state"]) if entry else {"task_id": tid, "goal": task.get("goal"), "runs": 0,
                                                    "status": "open", "history": []}
        state["history"] = list(state.get("history") or [])
        state["runs"] += 1
        state["status"] = "in_progress"
        state["history"].append({"at": _now(self.clock), "run_id": str(run_id), "event": "start",
                                 "base_commit": commit, "agent": agent})
        state["history"] = state["history"][-HISTORY_KEEP:]
        body = self._body(state)
        if entry:
            self.store.update(entry["number"], body)
        else:
            self.store.create("[자동 개발 기록] %s" % tid, body)
        self.load()  # confirm: exactly this run holds the only in_progress claim
        mine = self.get(tid)
        if not mine or mine.get("status") != "in_progress" or mine["history"][-1].get("run_id") != str(run_id):
            raise LedgerError("실행 기록 확인 실패: %s 의 진행 상태를 확인할 수 없음" % tid)
        others = [t for t in self.active() if t.lower() != tid.lower()]
        if others:
            raise LedgerError("다른 과제가 진행 중으로 기록됨: %s" % ", ".join(others))
        return mine

    def finish(self, task_id, run_id, result, status, commit=None, pr=None, usage=None, problems=None):
        entry = self.entries.get(task_id.lower())
        if not entry:
            raise LedgerError("실행 기록 없음: %s" % task_id)
        state = dict(entry["state"])
        state["status"] = status
        rec = {"at": _now(self.clock), "run_id": str(run_id), "event": "finish", "result": result,
               "commit": commit, "pr": pr, "usage": usage or {}, "problems": problems or []}
        state["history"] = (list(state.get("history") or []) + [rec])[-HISTORY_KEEP:]
        if pr:
            state["pr"] = pr
        if commit:
            state["commit"] = commit
        self.store.update(entry["number"], self._body(state))
        lines = ["실행 %s 결과: **%s** → 상태 %s" % (run_id, result, status)]
        lines += ["- 커밋: %s" % commit] if commit else []
        lines += ["- PR: %s" % pr] if pr else []
        lines += ["- 사용량: %s" % json.dumps(usage or {}, ensure_ascii=False)]
        lines += ["- 중단 사유: %s" % p for p in (problems or [])]
        self.store.comment(entry["number"], self.redact("\n".join(lines)))
        entry["state"] = state
        return state

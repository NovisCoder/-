#!/usr/bin/env python3
"""Task registry state management (AUTO-04, common studio engine — no game-specific values).

Registry file: {"tasks": [{task_id, area, goal, status, ...}]}. Path comes from the game config.
- Statuses: open / in_progress / in_review / done / blocked, with an explicit transition table.
- Every transition appends a history entry (time, from, to, reason, run_id) -> traceable.
- `done` needs merge evidence (a merged commit SHA); a PR / branch alone never marks a task done.
- Concurrency: an exclusive lock file (O_EXCL) and at most one task `in_progress` at a time.
- Saves are atomic (temp file + os.replace). Loading is strict: any structural problem raises.
"""
import datetime
import json
import os

STATUSES = ("open", "in_progress", "in_review", "done", "blocked")
OPEN_STATUSES = ("open", "in_progress", "in_review", "blocked")
TRANSITIONS = {
    "open": ("in_progress", "blocked"),
    "in_progress": ("in_review", "blocked", "open"),
    "in_review": ("done", "blocked", "in_progress"),
    "blocked": ("open",),  # only a human re-opens a blocked task
    "done": (),
}
REQUIRED_FIELDS = ("task_id", "area", "goal", "status")


class RegistryError(Exception):
    """Registry missing / unreadable / malformed, or an illegal state change."""


class LockError(RegistryError):
    """Another run holds the lock."""


def _now(clock=None):
    return (clock or (lambda: datetime.datetime.now(datetime.timezone.utc)))().strftime("%Y-%m-%dT%H:%M:%SZ")


class Registry:
    def __init__(self, path, clock=None):
        self.path = path
        self.clock = clock
        self.doc = None
        self.tasks = []

    # ---- load / save -------------------------------------------------------------------------
    def load(self):
        if not os.path.isfile(self.path):
            raise RegistryError("과제 등록부 없음: %s" % self.path)
        try:
            with open(self.path, encoding="utf-8") as f:
                data = json.loads(f.read())
        except OSError as error:
            raise RegistryError("과제 등록부 읽기 실패: %s" % error)
        except ValueError as error:
            raise RegistryError("과제 등록부 JSON 오류: %s" % error)
        if not isinstance(data, dict) or not isinstance(data.get("tasks"), list):
            raise RegistryError("과제 등록부 구조 오류: 최상위에 \"tasks\" 배열이 필요")
        seen = set()
        for i, t in enumerate(data["tasks"]):
            if not isinstance(t, dict):
                raise RegistryError("과제 등록부 구조 오류: tasks[%d] 가 객체가 아님" % i)
            for field in REQUIRED_FIELDS:
                if not isinstance(t.get(field), str) or not t[field].strip():
                    raise RegistryError("과제 등록부 구조 오류: tasks[%d].%s 없음" % (i, field))
            if t["status"] not in STATUSES:
                raise RegistryError("과제 등록부 구조 오류: tasks[%d].status=%r" % (i, t["status"]))
            if t["task_id"] in seen:
                raise RegistryError("과제 등록부 구조 오류: task_id 중복 %s" % t["task_id"])
            seen.add(t["task_id"])
        self.doc, self.tasks = data, data["tasks"]
        return self

    def save(self):
        tmp = self.path + ".tmp"
        with open(tmp, "w", encoding="utf-8", newline="\n") as f:
            json.dump(self.doc, f, ensure_ascii=False, indent=2)
            f.write("\n")
        os.replace(tmp, self.path)

    # ---- queries -----------------------------------------------------------------------------
    def get(self, task_id):
        key = (task_id or "").strip().lower()
        for t in self.tasks:
            if t["task_id"].strip().lower() == key:
                return t
        return None

    def open_tasks(self):
        return [t for t in self.tasks if t["status"] in OPEN_STATUSES]

    def in_progress(self):
        return [t for t in self.tasks if t["status"] == "in_progress"]

    # ---- changes -----------------------------------------------------------------------------
    def _history(self, task, frm, to, reason, run_id, **extra):
        entry = {"at": _now(self.clock), "from": frm, "to": to, "reason": reason, "run_id": run_id}
        entry.update(extra)
        task.setdefault("history", []).append(entry)

    def add(self, spec, run_id, reason="자동 개발 접수"):
        """Register a new task as `open`. A task_id that exists in any status is rejected."""
        if self.get(spec.get("task_id")):
            raise RegistryError("이미 등록된 task_id: %s" % spec.get("task_id"))
        task = {"task_id": spec["task_id"], "area": spec["area"], "goal": spec["goal"], "status": "open",
                "priority": spec.get("priority"), "decision_category": spec.get("decision_category"), "runs": 0}
        self._history(task, None, "open", reason, run_id)
        self.tasks.append(task)
        return task

    def transition(self, task_id, to, reason, run_id, **extra):
        task = self.get(task_id)
        if task is None:
            raise RegistryError("등록되지 않은 과제: %s" % task_id)
        frm = task["status"]
        if to == "done":
            raise RegistryError("done 은 mark_done(병합 커밋 근거)으로만 설정")
        if to not in TRANSITIONS[frm]:
            raise RegistryError("허용되지 않은 상태 변경: %s %s → %s" % (task_id, frm, to))
        if to == "in_progress":
            others = [t["task_id"] for t in self.in_progress() if t is not task]
            if others:
                raise RegistryError("이미 진행 중인 과제가 있음 (동시 실행 금지): %s" % ", ".join(others))
            task["runs"] = int(task.get("runs") or 0) + 1
        task["status"] = to
        task.update({k: v for k, v in extra.items() if k in ("branch", "pr", "base_commit", "last_error")})
        self._history(task, frm, to, reason, run_id, **extra)
        return task

    def mark_done(self, task_id, merged_commit, is_merged, run_id=None):
        """`done` only with evidence: merged_commit must be reachable from the base branch.

        is_merged: callable(sha) -> bool supplied by the caller (e.g. git merge-base --is-ancestor).
        An open PR, a pushed branch or a passing test never qualifies.
        """
        task = self.get(task_id)
        if task is None:
            raise RegistryError("등록되지 않은 과제: %s" % task_id)
        if task["status"] != "in_review":
            raise RegistryError("done 은 in_review 에서만: %s (%s)" % (task_id, task["status"]))
        if not merged_commit or not is_merged(merged_commit):
            raise RegistryError("병합 근거 없음: %s 는 기준 브랜치에 병합된 커밋이 아님 → done 불가" % merged_commit)
        task["status"] = "done"
        task["merged_commit"] = merged_commit
        self._history(task, "in_review", "done", "기준 브랜치 병합 확인", run_id, merged_commit=merged_commit)
        return task


class Lock:
    """Exclusive lock file; held for one run. Stale locks are never removed automatically."""

    def __init__(self, path):
        self.path = path
        self.held = False

    def acquire(self, owner):
        try:
            fd = os.open(self.path, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
        except FileExistsError:
            raise LockError("다른 자동 개발 실행이 진행 중 (잠금 파일 %s). 비정상 종료였다면 사람이 확인 후 삭제" % self.path)
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(str(owner))
        self.held = True
        return self

    def release(self):
        if self.held:
            try:
                os.remove(self.path)
            except OSError:
                pass
            self.held = False

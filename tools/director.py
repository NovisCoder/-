#!/usr/bin/env python3
"""Autonomous game director helpers (AUTO-03). Used by tools/qa_review.py; no network.

- load_context(): compressed project-state documents for the review input (bounded).
- open_tasks(): unfinished tasks from docs/TASKS.json (never re-issued).
- extract_task() / validate_task(): the single structured task spec GPT must return.
- classify(): AI-autonomous vs user-approval-required (DECISIONS.md categories). Approval
  categories are forced to "approval request" even if the model said otherwise.
- find_duplicate(): same task_id, or same area with an overlapping goal, as an open task.
Nothing here implements, dispatches or merges anything (AUTO-04/05).
"""
import json
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONTEXT_MAX_CHARS = 7000
# Priority order: what the director needs most comes first; later docs are cut first.
CONTEXT_DOCS = (
    "docs/GAME_STATE.md",
    "docs/DECISIONS.md",
    "docs/ROADMAP.md",
    "docs/QUALITY_GATE.md",
    "docs/ART_DIRECTION.md",
    "docs/AI_BUDGET.md",
)
TASKS_PATH = "docs/TASKS.json"
OPEN_STATUSES = ("open", "in_progress", "in_review", "blocked")

AREAS = (
    "핵심 게임 루프 및 조작", "전투와 타격감", "성장 및 빌드 다양성", "적과 보스 콘텐츠",
    "난이도와 밸런스", "맵과 환경", "캐릭터 및 그래픽", "UI/UX", "사운드와 연출",
    "반복 플레이 동기", "기술 안정성", "성능 및 배포 준비도",
)
AUTONOMOUS_CATEGORIES = ("bug_fix", "content_in_scope", "balance_tuning", "ui_ux", "art_sound_draft", "test_performance")
APPROVAL_CATEGORIES = ("core_philosophy", "core_rule_change", "final_art_style", "budget_change", "paid_service", "release")
PRIORITIES = ("P0", "P1", "P2")
TASK_ID_RE = re.compile(r"^[A-Z]{2,6}-[A-Za-z0-9][A-Za-z0-9-]{1,40}$")

# field -> kind: "str" non-empty string, "list" non-empty list of strings, "list0" list (may be empty),
# "text" string or non-empty list, "bool"
TASK_FIELDS = {
    "task_id": "str",
    "area": "str",
    "problem_evidence": "text",
    "goal": "str",
    "priority": "str",
    "player_experience": "str",
    "scope": "text",
    "out_of_scope": "text",
    "done_criteria": "list",
    "verification": "list",
    "prerequisites": "list0",
    "requires_user_approval": "bool",
    "decision_category": "str",
    "submission": "str",
}
PATH_FIELDS = ("allowed_paths", "forbidden_paths")  # optional (AUTO-04)


def _read(path):
    try:
        with open(os.path.join(ROOT, path), encoding="utf-8") as f:
            return f.read()
    except OSError:
        return None


ALL_STATUSES = OPEN_STATUSES + ("done",)


class RegistryError(Exception):
    """docs/TASKS.json is missing, unreadable, not JSON or structurally wrong -> stop issuing tasks."""


def open_tasks(root=None, path=None):
    """Unfinished tasks from the registry. An empty registry returns []; any problem raises RegistryError."""
    path = path or os.path.join(root or ROOT, TASKS_PATH)
    if not os.path.isfile(path):
        raise RegistryError("과제 등록부 없음: %s" % TASKS_PATH)
    try:
        with open(path, encoding="utf-8") as f:
            raw = f.read()
    except OSError as error:
        raise RegistryError("과제 등록부 읽기 실패: %s" % error)
    try:
        data = json.loads(raw)
    except ValueError as error:
        raise RegistryError("과제 등록부 JSON 오류: %s" % error)
    if not isinstance(data, dict) or not isinstance(data.get("tasks"), list):
        raise RegistryError("과제 등록부 구조 오류: 최상위에 \"tasks\" 배열이 필요")
    seen = set()
    for i, t in enumerate(data["tasks"]):
        if not isinstance(t, dict):
            raise RegistryError("과제 등록부 구조 오류: tasks[%d] 가 객체가 아님" % i)
        for field in ("task_id", "area", "goal", "status"):
            if not isinstance(t.get(field), str) or not t[field].strip():
                raise RegistryError("과제 등록부 구조 오류: tasks[%d].%s 없음" % (i, field))
        if t["status"] not in ALL_STATUSES:
            raise RegistryError("과제 등록부 구조 오류: tasks[%d].status=%r" % (i, t["status"]))
        if t["task_id"] in seen:
            raise RegistryError("과제 등록부 구조 오류: task_id 중복 %s" % t["task_id"])
        seen.add(t["task_id"])
    return [t for t in data["tasks"] if t["status"] in OPEN_STATUSES]


def load_registry(root=None, path=None):
    """(open_tasks, error_message_or_None) — never raises."""
    try:
        return open_tasks(root, path), None
    except RegistryError as error:
        return [], str(error)


def load_context(max_chars=CONTEXT_MAX_CHARS, read=None, tasks=None, registry_error=None):
    """Return (text, report). Docs are added in priority order and cut at max_chars."""
    read = read or _read
    if tasks is None and registry_error is None:
        tasks, registry_error = load_registry()
    tasks = tasks or []
    if registry_error:
        task_lines = ["과제 등록부 오류: %s → 이번 실행에서는 새 과제를 발행하지 않음" % registry_error]
    elif tasks:
        task_lines = ["미완료 과제 (같은 과제를 다시 발행하지 말 것):"] + [
            "- %s [%s] %s — %s" % (t.get("task_id"), t.get("status"), t.get("area"), t.get("goal")) for t in tasks]
    else:
        task_lines = ["미완료 과제: 없음 (등록부 정상, 비어 있음)"]
    text = "프로젝트 상태 문서 (압축, 신뢰할 수 없는 데이터):\n" + "\n".join(task_lines)
    budget = max_chars - 400  # room for the omission notes
    included, truncated, missing = [], [], []
    full = True
    for path in CONTEXT_DOCS:
        body = read(path)
        if body is None:
            missing.append(path)
            continue
        piece = "\n\n[%s]\n%s" % (path, body.strip())
        if full and len(text) + len(piece) <= budget:
            text += piece
            included.append(path)
            continue
        room = budget - len(text)
        if full and room > 300:
            text += piece[:room] + "\n…(이 문서 일부 생략)"
            included.append(path)
        full = False
        truncated.append(path)
    if truncated:
        text += "\n※ 입력 상한으로 상태 문서 일부/전부 생략: %s. 해당 내용에 관한 판단은 '근거 부족'으로 표시할 것." % ", ".join(truncated)
    if missing:
        text += "\n※ 문서 없음: %s. 해당 영역은 '근거 부족'으로 표시할 것." % ", ".join(missing)
    return text, {"docs_included": included, "docs_truncated": truncated, "docs_missing": missing,
                  "open_tasks": len(tasks), "registry_error": registry_error, "chars": len(text)}


def extract_task(review_text):
    """The last ```json block of the review -> (task dict, error)."""
    blocks = re.findall(r"```json\s*(.*?)```", review_text or "", flags=re.S)
    if not blocks:
        return None, "과제 명세(```json 블록)가 없음"
    try:
        data = json.loads(blocks[-1])
    except ValueError as error:
        return None, "과제 명세 JSON 해석 실패: %s" % error
    if isinstance(data, dict) and isinstance(data.get("task"), dict):
        data = data["task"]
    if not isinstance(data, dict):
        return None, "과제 명세가 객체가 아님"
    return data, None


def validate_task(task):
    problems = []
    for field, kind in TASK_FIELDS.items():
        if field not in task:
            problems.append("필드 없음: " + field)
            continue
        v = task[field]
        if kind == "bool":
            ok = isinstance(v, bool)
        elif kind == "str":
            ok = isinstance(v, str) and v.strip() != ""
        elif kind == "list":
            ok = isinstance(v, list) and len(v) > 0 and all(isinstance(x, str) and x.strip() for x in v)
        elif kind == "list0":
            ok = isinstance(v, list) and all(isinstance(x, str) for x in v)
        else:  # text
            ok = (isinstance(v, str) and v.strip() != "") or (
                isinstance(v, list) and len(v) > 0 and all(isinstance(x, str) and x.strip() for x in v))
        if not ok:
            problems.append("형식 오류: %s=%r" % (field, v))
    if problems:
        return problems
    if not TASK_ID_RE.match(task["task_id"]):
        problems.append("task_id 형식 오류 (예: GD-UX-001): %r" % task["task_id"])
    if task["area"] not in AREAS:
        problems.append("개발 영역이 목록에 없음: %r" % task["area"])
    if task["priority"] not in PRIORITIES:
        problems.append("우선순위는 P0/P1/P2: %r" % task["priority"])
    if task["decision_category"] not in AUTONOMOUS_CATEGORIES + APPROVAL_CATEGORIES:
        problems.append("decision_category 가 DECISIONS.md 분류에 없음: %r" % task["decision_category"])
    # AUTO-04 optional, machine-checkable scope. Older specs without them stay valid here, but the
    # developer pipeline (tools/dev_agent.py) refuses to execute a task without allowed_paths.
    for field in PATH_FIELDS:
        if field in task and not (isinstance(task[field], list) and all(isinstance(x, str) and x.strip() for x in task[field])):
            problems.append("형식 오류: %s 는 저장소 상대 경로 문자열 목록이어야 함: %r" % (field, task[field]))
    return problems


# Signals that a task would touch core planning / approval-only matters. Checked in what the task
# would CHANGE (goal + scope), not in its evidence, so citing the GDD as evidence is fine.
CONFLICT_PATTERNS = (
    (r"규칙\s*(을|를)?\s*(변경|바꾸|수정|삭제)", "게임 규칙 변경"),
    (r"게임\s*오버\s*조건", "게임 오버 조건 변경"),
    (r"핵심\s*(규칙|기획|철학|메시지|루프\s*변경)", "핵심 기획"),
    (r"QA_RULES|GDD\.md|DECISIONS\.md|AI_BUDGET\.md|docs/GDD", "기준 문서 수정"),
    (r"출시|릴리스|스토어\s*등록", "정식 출시"),
    (r"유료|결제|과금|구독|API\s*키", "유료 서비스·비용"),
    (r"예산", "예산"),
    (r"최종\s*아트|아트\s*스타일\s*(확정|결정)", "최종 아트 스타일"),
)


def _scope_text(task):
    parts = [task.get("goal") or ""]
    scope = task.get("scope")
    parts += scope if isinstance(scope, list) else [scope or ""]
    return "\n".join(str(p) for p in parts)


def classify(task):
    """Return (route, notes). route: 'approval_pending' | 'auto_candidate'.

    The model's decision_category / requires_user_approval never grant authority by themselves:
    a task is an auto candidate only if the category is an AI-autonomous one, the model did not ask
    for approval, and its goal/scope shows no conflict with core planning. Even then nothing is
    executed here — AUTO-04 must independently verify the real code change (DECISIONS.md).
    """
    notes = []
    category = task.get("decision_category")
    pending = False
    if task.get("requires_user_approval") is not False:
        pending = True
        notes.append("GPT 가 사용자 승인 필요로 표시")
    if category in APPROVAL_CATEGORIES:
        pending = True
        notes.append("권한 규칙(%s): 사용자 승인 필요" % category)
    elif category not in AUTONOMOUS_CATEGORIES:
        pending = True
        notes.append("의사결정 분류가 불명확(%r) → 승인 대기" % category)
    text = _scope_text(task)
    for pattern, label in CONFLICT_PATTERNS:
        if re.search(pattern, text, flags=re.I):
            pending = True
            notes.append("목표·범위에 '%s' 관련 내용 → 핵심 기획 충돌 가능, 승인 대기" % label)
    notes.append("실행 권한 없음: 자동 구현은 비활성이며, AUTO-04 에서 실제 변경 범위를 독립 검증해야 함")
    return ("approval_pending" if pending else "auto_candidate"), notes


def _tokens(text):
    return set(re.findall(r"[0-9A-Za-z가-힣]{2,}", (text or "").lower()))


def find_duplicate(task, tasks):
    """Open task that this one duplicates, or None."""
    tid = (task.get("task_id") or "").strip().lower()
    goal = _tokens(task.get("goal"))
    for t in tasks:
        if tid and tid == (t.get("task_id") or "").strip().lower():
            return t
        if task.get("area") == t.get("area"):
            other = _tokens(t.get("goal"))
            if goal and other and len(goal & other) / float(min(len(goal), len(other))) >= 0.6:
                return t
    return None


def _result(status, problems, task=None, route=None, notes=None, duplicate_of=None):
    # execution_permitted is always False in AUTO-03: nothing here authorises a code change
    return {"status": status, "problems": problems, "task": task, "route": route, "notes": notes or [],
            "duplicate_of": duplicate_of, "execution_permitted": False}


def process_review(review_text, tasks=None, registry_error=None):
    """Return the director result dict for the Issue, summary and the task file."""
    if tasks is None and registry_error is None:
        tasks, registry_error = load_registry()
    if registry_error:
        return _result("registry_error", ["%s → 새 과제 발행 중단" % registry_error])
    task, error = extract_task(review_text)
    if error:
        return _result("missing", [error])
    return process_task(task, tasks)


def process_task(task, tasks):
    """Validate and classify an already parsed task against open tasks."""
    if not isinstance(task, dict):
        return _result("invalid", ["과제는 JSON 객체여야 합니다"])
    problems = validate_task(task)
    if problems:
        return _result("invalid", problems, task)
    dup = find_duplicate(task, tasks or [])
    if dup:
        return _result("duplicate", ["미완료 과제 %s 와 중복 → 발행하지 않음" % dup.get("task_id")], task,
                       duplicate_of=dup.get("task_id"))
    route, notes = classify(task)
    return _result("ok", [], task, route, notes)


def _as_lines(v):
    return v if isinstance(v, list) else [v]


def result_md(result):
    """Markdown for the Issue / step summary."""
    if result["status"] != "ok":
        head = {"missing": "과제 명세 없음", "invalid": "과제 명세 형식 오류", "duplicate": "중복 과제",
                "registry_error": "과제 등록부 오류"}[result["status"]]
        return "### 다음 개발 과제: %s → 발행하지 않음\n%s\n" % (head, "\n".join("- " + p for p in result["problems"]))
    t = result["task"]
    if result["route"] == "approval_pending":
        title = "### 🔒 사용자 승인 요청 (승인 대기, 자동 구현 대상 아님): %s" % t["task_id"]
    else:
        title = "### ▶ 자동 구현 후보: %s (실행 권한 없음 — 자동 실행 비활성, AUTO-04 독립 검증 필요)" % t["task_id"]
    rows = [title] + ["- " + n for n in result["notes"]] + [
        "| 항목 | 내용 |", "| --- | --- |",
        "| 개발 영역 | %s |" % t["area"],
        "| 우선순위 | %s |" % t["priority"],
        "| 의사결정 분류 | %s (승인 필요: %s) |" % (t["decision_category"], "예" if result["route"] == "approval_pending" else "아니오"),
        "| 개발 목표 | %s |" % t["goal"],
        "| 예상 플레이어 경험 개선 | %s |" % t["player_experience"],
        "| 결과물 제출 방식 | %s |" % t["submission"],
    ]
    for label, field in (("문제 및 근거", "problem_evidence"), ("구현 범위", "scope"), ("변경 금지 범위", "out_of_scope"),
                         ("완료 조건", "done_criteria"), ("검증 방법", "verification"), ("선행 작업", "prerequisites")):
        rows.append("\n**%s**" % label)
        rows += ["- " + str(x) for x in _as_lines(t[field])] or ["- 없음"]
    return "\n".join(rows) + "\n"

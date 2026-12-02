"""Track approved art submissions without sending requests or spending credits."""

import argparse
from decimal import Decimal, InvalidOperation
import json
from pathlib import Path
import re
import uuid

from art_handoff import digest, run_lock, save


def credits(value):
    try:
        amount = Decimal(str(value))
    except InvalidOperation as exc:
        raise ValueError("Invalid credit amount") from exc
    if not amount.is_finite() or amount < 0:
        raise ValueError("Invalid credit amount")
    return amount


def open_plan(path):
    plan = json.loads(path.read_text(encoding="utf-8"))
    if not plan["jobs"]:
        raise ValueError("Empty art plan")
    limit = credits(plan["max_credits"])
    for key, item in plan["jobs"].items():
        if not re.fullmatch(r"[a-z0-9][a-z0-9_-]{0,79}", key):
            raise ValueError(f"Invalid art job key: {key}")
        if not item["reference_ids"]:
            raise ValueError(f"Missing reference image: {key}")
        for reference in item["reference_ids"]:
            uuid.UUID(reference)
        if not item["quote_ref"].startswith("quote:") or credits(item["credits"]) <= 0:
            raise ValueError(f"Missing positive quote: {key}")
    if sum(credits(item["credits"]) for item in plan["jobs"].values()) > limit:
        raise ValueError("Quotes exceed plan credit limit")
    return plan


def edit(plan_path, state_path, operation, key=None, value=None):
    plan = open_plan(plan_path)
    plan_hash = digest(plan_path)
    state_path.parent.mkdir(parents=True, exist_ok=True)
    with run_lock(state_path.with_suffix(".lock")):
        state = (json.loads(state_path.read_text(encoding="utf-8")) if state_path.exists()
                 else {"plan": plan_hash, "approved": False, "jobs": {}})
        if state["plan"] != plan_hash:
            raise ValueError("Plan changed. Prepare a new ledger.")
        entries = state["jobs"]
        if operation == "status":
            return state
        if operation == "approve":
            if value != plan_hash:
                raise ValueError("Approval does not match the quoted plan")
            state["approved"] = True
        elif operation == "reserve":
            if not state["approved"]:
                raise ValueError("The quoted plan is still pending approval")
            if key in entries:
                raise ValueError("This job already has a reservation. Check the original submission.")
            item = plan["jobs"][key]
            entries[key] = {"status": "reserved", "credits": str(credits(item["credits"]))}
            save(state_path, state)
            return {"quote_ref": item["quote_ref"], "credits": entries[key]["credits"]}
        elif operation == "record":
            job_id = str(uuid.UUID(value))
            entry = entries[key]
            if entry.get("job_id") == job_id:
                return entry
            if entry["status"] != "reserved":
                raise ValueError("This reservation already has a different job ID")
            if any(other.get("job_id") == job_id for other in entries.values()):
                raise ValueError("That job ID is already assigned to another reservation")
            entry.update(status="submitted", job_id=job_id)
        save(state_path, state)
        return state


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("plan", type=Path)
    parser.add_argument("state", type=Path)
    operations = parser.add_subparsers(dest="operation", required=True)
    operations.add_parser("status")
    operations.add_parser("approve").add_argument("value")
    operations.add_parser("reserve").add_argument("key")
    record = operations.add_parser("record")
    record.add_argument("key")
    record.add_argument("value")
    args = parser.parse_args()
    print(json.dumps(edit(args.plan, args.state, args.operation,
                          getattr(args, "key", None), getattr(args, "value", None)), indent=2))


if __name__ == "__main__":
    main()

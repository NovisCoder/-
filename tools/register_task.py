#!/usr/bin/env python3
"""Validate a manually written task and emit an AUTO-04 plan artifact."""

import argparse
import json
import os
from pathlib import Path

import dev_agent
import director


def build_record(raw, commit, config, tasks):
    if not dev_agent.SHA_RE.fullmatch(commit):
        raise ValueError("Expected a Git commit SHA.")
    if not raw or len(raw.encode("utf-8")) > 16384:
        raise ValueError("Expected a nonempty task JSON of at most 16 KiB.")
    task = json.loads(raw)
    result = director.process_task(task, tasks)
    if result["status"] != "ok":
        raise ValueError("; ".join(result["problems"]))
    if result["route"] == "auto_candidate":
        allowed, _ = dev_agent.task_scope(task)
        dev_agent.check_scope(allowed, config)
    return dict(result, commit=commit)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()
    root = Path(dev_agent.ROOT)
    try:
        config = dev_agent.load_config(str(root / dev_agent.DEFAULT_CONFIG))
        tasks, error = director.load_registry(path=str(root / config["intake"]["registry_path"]))
        if error:
            raise ValueError(error)
        record = build_record(os.environ.get("TASK_JSON", ""), os.environ.get("GITHUB_SHA", ""), config, tasks)
        payload = json.dumps(record, ensure_ascii=False, indent=2, allow_nan=False) + "\n"
    except (ValueError, dev_agent.Stop) as error:
        message = "; ".join(error.problems) if isinstance(error, dev_agent.Stop) else str(error)
        parser.exit(1, dev_agent.redact("Task registration failed: " + " ".join(message.splitlines())) + "\n")

    args.out.write_text(payload, encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

"""Resume a local art handoff from existing Git and Higgsfield artifacts."""

import argparse
from contextlib import contextmanager
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import subprocess
import stat
import tempfile
import uuid
import zipfile


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def command(args, *, cwd=None, env=None, timeout=120, log=None):
    result = subprocess.run(
        list(map(str, args)), cwd=cwd, env=env, timeout=timeout,
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, check=False,
    )
    output = result.stdout.decode("utf-8", errors="replace")
    if log is not None:
        log.write_text(output, encoding="utf-8")
    if result.returncode:
        raise RuntimeError(f"{args[0]} exited {result.returncode}: {output[-1200:]}")
    return output.strip()


def validate_manifest(plan):
    for key in ("base", "claude_commit"):
        if not re.fullmatch(r"[0-9a-f]{40}", plan[key]):
            raise ValueError(f"{key} must be a full Git commit SHA")
    paths = set()
    for asset in plan["assets"]:
        uuid.UUID(asset["generation_id"])
        if not asset["reference_ids"]:
            raise ValueError("Each asset needs at least one reference ID")
        for reference in asset["reference_ids"]:
            uuid.UUID(reference)
        path = PurePosixPath(asset["target"])
        if (path.parts[:2] != ("game", "assets") or ".." in path.parts
                or ":" in str(path) or chr(92) in str(path) or str(path) in paths
                or path.suffix.lower() not in {".png", ".jpg", ".webp"}):
            raise ValueError(f"Invalid or duplicate asset target: {path}")
        paths.add(str(path))
        if not re.fullmatch(r"[0-9a-f]{64}", asset["sha256"]):
            raise ValueError(f"Invalid asset hash: {path}")


@contextmanager
def scratch(run, prefix):
    folder = Path(tempfile.mkdtemp(prefix=prefix, dir=run)).resolve()
    try:
        yield folder
    finally:
        if folder.parent != run.resolve():
            raise ValueError("Unexpected scratch directory")
        def clear_readonly(operation, name, error):
            if not isinstance(error[1], PermissionError):
                raise error[1]
            os.chmod(name, stat.S_IWRITE)
            operation(name)
        shutil.rmtree(folder, onerror=clear_readonly)


def assemble(plan, run, candidate):
    with scratch(run, "assemble-") as folder:
        checkout = Path(folder) / "repo"
        command(["git", "clone", "--quiet", "--no-checkout", "--no-hardlinks",
                 Path(plan["repo"]).resolve(strict=True), checkout])
        command(["git", "checkout", "--quiet", "--detach", plan["base"]], cwd=checkout)
        command(["git", "fetch", "--quiet", "--no-tags",
                 Path(plan["claude_repo"]).resolve(strict=True), plan["claude_commit"]], cwd=checkout)
        command(["git", "-c", "user.name=Local art handoff", "-c",
                 "user.email=art-handoff@localhost", "cherry-pick", plan["claude_commit"]],
                cwd=checkout, log=run / "handoff.log")
        for asset in plan["assets"]:
            source = Path(asset["source"])
            if digest(source) != asset["sha256"]:
                raise ValueError(f"Asset does not match manifest: {source.name}")
            target = checkout / asset["target"]
            if checkout.resolve() not in target.resolve().parents:
                raise ValueError(f"Asset target escapes checkout: {target}")
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source, target)
            command(["git", "add", "--", asset["target"]], cwd=checkout)
        tree = command(["git", "write-tree"], cwd=checkout)
        archive = Path(folder) / "candidate.zip"
        command(["git", "archive", "--format=zip", f"--output={archive}", tree, "game"],
                cwd=checkout)
        archive.replace(candidate)
        return tree


def verify(candidate, godot, run, test_names):
    with tempfile.TemporaryDirectory(prefix="verify-", dir=run) as folder:
        root = Path(folder)
        with zipfile.ZipFile(candidate) as archive:
            archive.extractall(root)
        env = os.environ.copy()
        for name in ("APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME", "XDG_CONFIG_HOME"):
            location = root / name
            location.mkdir()
            env[name] = str(location)
        common = [godot, "--headless", "--path", root / "game"]
        for name, arguments in [("import", ["--editor", "--import", "--quit"])] + [
            (test, ["--script", f"res://tests/{test}.gd"]) for test in test_names
        ]:
            output = command(common + arguments, cwd=godot.parent, env=env,
                             timeout=300, log=run / f"{name}.log")
            if re.search(r"SCRIPT ERROR|Parse Error|Failed to load script|^FAIL", output, re.M):
                raise RuntimeError(f"Godot check failed: {name}")
            if name != "import" and not re.search(r"^PASS ", output, re.M):
                raise RuntimeError(f"Godot check produced no assertions: {name}")


def save(path, state):
    pending = path.with_suffix(".tmp")
    pending.write_text(json.dumps(state, indent=2) + "\n", encoding="utf-8")
    pending.replace(path)


@contextmanager
def run_lock(path):
    with path.open("a+b") as handle:
        handle.seek(0)
        if os.name == "nt":
            import msvcrt
            msvcrt.locking(handle.fileno(), msvcrt.LK_NBLCK, 1)
        else:
            import fcntl
            fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        yield


def execute(args):
    plan = json.loads(args.manifest.read_text(encoding="utf-8"))
    validate_manifest(plan)
    tests = plan["tests"]
    if not tests or any(not re.fullmatch(r"test_step[0-9]+", test) for test in tests):
        raise ValueError("Specify at least one existing test_step script")
    godot = args.godot.resolve(strict=True)
    identity = {"manifest": digest(args.manifest), "godot": str(godot),
                "version": command([godot, "--version"], cwd=godot.parent)}
    run = args.run_dir.absolute()
    run.mkdir(parents=True, exist_ok=True)
    with run_lock(run / "run.lock"):
        state_path = run / "state.json"
        state = json.loads(state_path.read_text(encoding="utf-8")) if state_path.exists() else {
            "identity": identity, "complete": {}
        }
        if state["identity"] != identity:
            raise ValueError("Inputs changed. Use a new run directory.")
        complete = state["complete"]
        candidate = run / "candidate.zip"
        if "assemble" not in complete:
            tree = assemble(plan, run, candidate)
            complete["assemble"] = {"tree": tree, "sha256": digest(candidate)}
            save(state_path, state)
            print("DONE assemble")
        else:
            if digest(candidate) != complete["assemble"]["sha256"]:
                raise ValueError("Saved candidate does not match its recorded hash")
            print("REUSE assemble")
        if args.assemble_only:
            return
        if "verify" not in complete:
            verify(candidate, godot, run, tests)
            complete["verify"] = tests
            save(state_path, state)
            print("DONE verify")
        else:
            print("REUSE verify")
        output = run / "review.zip"
        if not output.exists():
            pending = run / "review.tmp"
            shutil.copyfile(candidate, pending)
            pending.replace(output)
        if digest(output) != complete["assemble"]["sha256"]:
            raise ValueError("Review ZIP does not match the verified candidate")
        print(f"READY {output}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("run_dir", type=Path)
    parser.add_argument("--godot", type=Path, required=True)
    parser.add_argument("--assemble-only", action="store_true")
    execute(parser.parse_args())

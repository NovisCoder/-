"""Resume an art handoff from existing Git and Higgsfield artifacts."""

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
import time
import uuid
from urllib.parse import urlparse
from urllib.request import urlopen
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
    for key in (("base",) if "claude_task" in plan else ("base", "claude_commit")):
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


def validate_submission(plan):
    if "submission" not in plan:
        return
    config = plan["submission"]
    quote_path = Path(config["plan"])
    quoted = json.loads(quote_path.read_text(encoding="utf-8"))
    state = json.loads(Path(config["ledger"]).read_text(encoding="utf-8"))
    if state["plan"] != digest(quote_path) or not state["approved"]:
        raise ValueError("Art submission ledger does not match an approved plan")
    used = set()
    for asset in plan["assets"]:
        key = asset["job_key"]
        entry = state["jobs"].get(key, {})
        if (key in used or entry.get("status") != "submitted"
                or entry.get("job_id") != asset["generation_id"]
                or set(quoted["jobs"][key]["reference_ids"]) != set(asset["reference_ids"])):
            raise ValueError(f"Asset does not match the recorded submission: {key}")
        used.add(key)


def claude_targets(task, checkout):
    file_mode = "paths" in task
    requested = task["paths"] if file_mode else [task["target"]]
    if not requested or len(requested) != len(set(requested)) or len(requested) > 12:
        raise ValueError("Claude task needs between one and twelve unique file paths")
    targets = {}
    for name in requested:
        path = PurePosixPath(name)
        folders = {"assets", "scenes", "data", "tests"} if file_mode else {"assets"}
        suffixes = {".md", ".gd", ".tscn", ".tres"} if file_mode else {".md"}
        if (path.as_posix() != name or len(path.parts) < 3 or path.parts[0] != "game"
                or path.parts[1] not in folders or ".." in path.parts
                or ":" in name or chr(92) in name or path.suffix not in suffixes):
            raise ValueError(f"Invalid Claude task path: {name}")
        target = checkout / name
        if checkout.resolve() not in target.resolve().parents:
            raise ValueError("Claude target escapes the review checkout")
        targets[name] = target
    return targets


def apply_claude_task(task, checkout, run):
    targets = claude_targets(task, checkout)
    file_mode = "paths" in task
    exe = Path(task["executable"]).resolve(strict=True)
    env = {key: value for key, value in os.environ.items()
           if not key.upper().startswith(("ANTHROPIC_", "CLAUDE_CODE_USE_"))
           and key.upper() != "CLAUDE_CODE_OAUTH_TOKEN"}
    reservation = run / "claude-started.json"
    receipt = run / "claude-response.json"
    signature = hashlib.sha256(json.dumps(task, sort_keys=True).encode()).hexdigest()
    if receipt.exists():
        result = json.loads(receipt.read_text(encoding="utf-8"))
        if result["signature"] != signature:
            raise ValueError("Claude result belongs to a different task")
    else:
        if reservation.exists():
            raise ValueError("Claude request was reserved. Check the original execution before retrying.")
        account = json.loads(command([exe, "auth", "status", "--json"], env=env))
        if not account.get("loggedIn") or account.get("authMethod") != "claude.ai":
            raise ValueError("Claude subscription login is required")
        prompt = task["prompt"]
        if file_mode:
            existing = {name: path.read_text(encoding="utf-8") if path.exists() else None
                        for name, path in targets.items()}
            context = json.dumps(existing, ensure_ascii=False)
            if len(context) + len(prompt) > 45000:
                raise ValueError("Claude task input exceeds the bounded file-edit mode")
            prompt += ("\nReturn only a JSON object mapping requested paths to their full new UTF-8 "
                       "file contents. No code fences or explanation. Existing files (null means new):\n"
                       + context)

        save(reservation, {"signature": signature})
        reply = json.loads(command(
            [exe, "--print", "--model", "haiku", "--tools", "",
             "--strict-mcp-config", "--mcp-config", '{"mcpServers":{}}',
             "--no-session-persistence", "--max-turns", "1", "--output-format", "json",
             prompt], cwd=checkout, env=env, timeout=90))
        body = reply.get("result", "").strip()
        if reply.get("is_error") or not body or len(body) > (60000 if file_mode else 8192):
            raise ValueError("Claude returned an invalid text task result")
        result = {"signature": signature, "body": body}
        save(receipt, result)
    contents = json.loads(result["body"]) if file_mode else {task["target"]: result["body"]}
    if (not isinstance(contents, dict) or not contents or not set(contents) <= set(targets)
            or any(not isinstance(body, str) or not body.strip() for body in contents.values())):
        raise ValueError("Claude returned files outside the declared scope")
    for name, body in contents.items():
        target = targets[name]
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(body.rstrip() + "\n", encoding="utf-8")
    command(["git", "add", "--", *contents], cwd=checkout)
    command(["git", "-c", "user.name=Local art handoff", "-c",
             "user.email=art-handoff@localhost", "commit", "-m", "Apply Claude art task"],
            cwd=checkout, log=run / "handoff.log")


def copy_asset(asset, target):
    if "result_url" not in asset:
        data = Path(asset["source"]).read_bytes()
    else:
        url = asset["result_url"]
        location = urlparse(url)
        allowed_host = "d8j0ntlcm91z4.cloudfront.net"
        if (location.scheme != "https" or location.netloc != allowed_host
                or asset["generation_id"] not in location.path):
            raise ValueError("Asset URL does not match the approved Higgsfield result")
        with urlopen(url, timeout=30) as response:
            if urlparse(response.geturl()).netloc != allowed_host:
                raise ValueError("Higgsfield asset redirected to an unexpected host")
            data = response.read(32 * 1024 * 1024 + 1)
        if len(data) > 32 * 1024 * 1024:
            raise ValueError("Higgsfield asset exceeds the transfer limit")
    if hashlib.sha256(data).hexdigest() != asset["sha256"]:
        raise ValueError(f"Asset does not match manifest: {target.name}")
    target.write_bytes(data)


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


def assemble(plan, run, candidate, prepare_publication=False):
    with scratch(run, "assemble-") as folder:
        checkout = Path(folder) / "repo"
        command(["git", "clone", "--quiet", "--no-checkout", "--no-hardlinks",
                 Path(plan["repo"]).resolve(strict=True), checkout])
        command(["git", "checkout", "--quiet", "--detach", plan["base"]], cwd=checkout)
        if "claude_task" in plan:
            apply_claude_task(plan["claude_task"], checkout, run)
        else:
            command(["git", "fetch", "--quiet", "--no-tags",
                     Path(plan["claude_repo"]).resolve(strict=True), plan["claude_commit"]], cwd=checkout)
            command(["git", "-c", "user.name=Local art handoff", "-c",
                     "user.email=art-handoff@localhost", "cherry-pick", plan["claude_commit"]],
                    cwd=checkout, log=run / "handoff.log")
        for asset in plan["assets"]:
            target = checkout / asset["target"]
            if checkout.resolve() not in target.resolve().parents:
                raise ValueError(f"Asset target escapes checkout: {target}")
            target.parent.mkdir(parents=True, exist_ok=True)
            copy_asset(asset, target)
            command(["git", "add", "--", asset["target"]], cwd=checkout)
        tree = command(["git", "write-tree"], cwd=checkout)
        archive = Path(folder) / "candidate.zip"
        command(["git", "archive", "--format=zip", f"--output={archive}", tree, "game"],
                cwd=checkout)
        archive.replace(candidate)
        if not prepare_publication:
            return {"tree": tree}
        applied = command(["git", "rev-parse", "HEAD"], cwd=checkout)
        commit = command(["git", "-c", "user.name=Local art handoff", "-c",
                          "user.email=art-handoff@localhost", "commit-tree", tree,
                          "-p", applied, "-m", "Apply verified Higgsfield art"], cwd=checkout)
        ref = "refs/heads/art-candidate"
        command(["git", "update-ref", ref, commit], cwd=checkout)
        bundle = folder / "candidate.bundle"
        command(["git", "bundle", "create", bundle, ref, "^" + plan["base"]], cwd=checkout)
        bundle.replace(run / "candidate.bundle")
        return {"tree": tree, "commit": commit, "bundle_sha256": digest(run / "candidate.bundle")}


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


def publish(plan, identity, assembled, run, github):
    config = plan["publication"]
    repo, base_branch = config["repository"], config["base_branch"]
    if not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", repo):
        raise ValueError("Invalid GitHub repository")
    if not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_./-]*", base_branch):
        raise ValueError("Invalid publication base")
    command(["git", "check-ref-format", "refs/heads/" + base_branch])
    branch = "art-review/" + identity["manifest"][:24]
    bundle = run / "candidate.bundle"
    if digest(bundle) != assembled["bundle_sha256"]:
        raise ValueError("Publication bundle differs from the recorded candidate")
    destination = f"https://github.com/{repo}.git"
    target_ref = "refs/heads/" + branch
    base_ref = "refs/heads/" + base_branch
    refs = command(["git", "ls-remote", destination, base_ref, target_ref])
    refs = dict((ref, sha) for sha, ref in (line.split() for line in refs.splitlines()))
    if refs.get(base_ref) != plan["base"]:
        raise ValueError("GitHub base moved. Prepare a new run against that revision.")
    remote_commit = refs.get(target_ref)
    if remote_commit and remote_commit != assembled["commit"]:
        raise ValueError("Review branch points at an unexpected revision")
    if not remote_commit:
        with scratch(run, "publish-") as folder:
            checkout = folder / "repo"
            command(["git", "clone", "--quiet", "--no-checkout", "--no-hardlinks",
                     Path(plan["repo"]).resolve(strict=True), checkout])
            command(["git", "fetch", "--quiet", bundle, "refs/heads/art-candidate"], cwd=checkout)
            if command(["git", "rev-parse", "FETCH_HEAD"], cwd=checkout) != assembled["commit"]:
                raise ValueError("Bundle does not contain the recorded commit")
            command(["git", "push", "--force-with-lease=" + target_ref + ":",
                     destination, "FETCH_HEAD:" + target_ref], cwd=checkout)
    existing = github.open_prs(branch)
    if existing:
        return existing[0]
    return github.create_pr(config["title"], branch, base_branch,
                            "Local Godot QA passed. Automated art handoff review.")


def await_github_qa(github, commit, timeout=600):
    deadline = time.monotonic() + timeout
    path = ("/actions/workflows/godot-qa.yml/runs"
            f"?event=pull_request&head_sha={commit}&per_page=10")
    while True:
        code, body = github._req(path)
        if code != 200:
            raise RuntimeError(f"Could not read GitHub QA (HTTP {code})")
        match = next((run for run in body["workflow_runs"] if run["head_sha"] == commit), None)
        if match and match["status"] == "completed":
            if match["conclusion"] != "success":
                raise RuntimeError(f"GitHub QA {match['conclusion']}: {match['html_url']}")
            return match["html_url"]
        wait = deadline - time.monotonic()
        if wait <= 0:
            raise TimeoutError("GitHub QA did not finish within the wait limit. Resume the run to check again.")
        time.sleep(min(15, wait))


def publication_token(repository):
    token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    if token:
        return token
    if not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", repository):
        raise ValueError("Invalid GitHub repository")
    env = dict(os.environ, GIT_TERMINAL_PROMPT="0", GCM_INTERACTIVE="Never")
    result = subprocess.run(
        ["git", "credential", "fill"],
        input=f"protocol=https\nhost=github.com\npath={repository}.git\n\n".encode(),
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, env=env, timeout=20,
    )
    if result.returncode == 0:
        for line in result.stdout.splitlines():
            if line.startswith(b"password=") and len(line) > len(b"password="):
                return line.partition(b"=")[2].decode("utf-8")
    raise ValueError("GitHub publication requires an authenticated token or Git credential helper")


def execute(args):
    plan = json.loads(args.manifest.read_text(encoding="utf-8"))
    validate_manifest(plan)
    if "claude_task" in plan and not (args.allow_claude or (args.run_dir / "claude-response.json").is_file()):
        raise ValueError("Starting Claude requires explicit --allow-claude authorization")
    validate_submission(plan)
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
            assembled = assemble(plan, run, candidate, "publication" in plan)
            complete["assemble"] = dict(assembled, sha256=digest(candidate))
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
        if args.publish:
            if "publication" not in plan:
                raise ValueError("Publication was not defined in this manifest")
            if "github_qa" not in complete:
                from dev_agent import GitHubClient

                token = publication_token(plan["publication"]["repository"])
                client = GitHubClient(plan["publication"]["repository"], token, run)
                if "publication" not in complete:
                    complete["publication"] = publish(plan, identity, complete["assemble"], run, client)
                    save(state_path, state)
                complete["github_qa"] = await_github_qa(client, complete["assemble"]["commit"])
                save(state_path, state)
            print(f"GITHUB QA {complete['github_qa']}")
            print(f"REVIEW {complete['publication']}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("run_dir", type=Path)
    parser.add_argument("--godot", type=Path, required=True)
    parser.add_argument("--assemble-only", action="store_true")
    parser.add_argument("--publish", action="store_true")
    parser.add_argument("--allow-claude", action="store_true")
    execute(parser.parse_args())

"""Replay the completed lobby handoff against the current Godot executable."""

import argparse
from pathlib import Path
import subprocess
import sys
import tempfile

from art_handoff import digest, save


BASE = "a531762adc9be723847081a3809326466a295117"
LOBBY = "db5f50ba6e460efcee597ae6c94af24f332bcfb4"
NURSERY = "3cdb990a-a107-4199-a914-24e80ea21d34"
PORTRAITS = {
    "dad": "edcbe7a2-281b-4cc8-9e9c-6df93f909af1",
    "mom": "b4ecf1d8-2126-4727-a729-9a05140071f9",
    "son": "2b622c28-217d-4114-b3ef-05f2c7724714",
    "daughter": "4780de64-8fea-46f4-b357-3f57e60b018e",
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    repo = Path(__file__).resolve().parents[1]
    output = args.output.absolute()
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="lobby-fixture-") as folder:
        temporary = Path(folder)
        manifest = temporary / "manifest.json"
        assets = []
        for name, job in PORTRAITS.items():
            path = f"game/assets/lobby/portrait_{name}.png"
            assets.append({
                "source": str(repo / path), "target": path,
                "generation_id": job, "reference_ids": [NURSERY],
                "sha256": digest(repo / path),
            })
        save(manifest, {
            "repo": str(repo), "base": BASE, "claude_repo": str(repo),
            "claude_commit": LOBBY, "assets": assets,
            "tests": ["test_step19", "test_step20"],
            "publication": {"repository": "fixture/review", "base_branch": "review-base",
                            "title": "Fixture review"},
        })
        run = [sys.executable, "-B", str(repo / "tools/art_handoff.py"),
               str(manifest), str(output), "--godot", str(args.godot.absolute())]
        for extra, required in [
            (["--assemble-only"], ("DONE assemble",)),
            ([], ("REUSE assemble", "DONE verify")),
            ([], ("REUSE assemble", "REUSE verify")),
        ]:
            report = subprocess.check_output(run + extra, universal_newlines=True)
            print(report, end="")
            if any(marker not in report.splitlines() for marker in required):
                raise RuntimeError(f"Unexpected checkpoint state: {report}")
        subprocess.check_call(["git", "bundle", "list-heads", str(output / "candidate.bundle")])
        if digest(output / "candidate.zip") != digest(output / "review.zip"):
            raise RuntimeError("Review ZIP differs from the verified candidate")


if __name__ == "__main__":
    main()

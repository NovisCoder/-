from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock, patch

from art_handoff import await_github_qa, digest, publish


class ArtPublicationTest(unittest.TestCase):
    def test_qa_uses_the_exact_candidate_sha(self):
        github = Mock()
        candidate = "c" * 40
        github._req.return_value = (200, {"workflow_runs": [
            {"head_sha": "d" * 40, "status": "completed", "conclusion": "success", "html_url": "wrong"},
            {"head_sha": candidate, "status": "completed", "conclusion": "success", "html_url": "verified"},
        ]})
        self.assertEqual(await_github_qa(github, candidate, timeout=0), "verified")
        with self.assertRaises(TimeoutError):
            await_github_qa(github, "e" * 40, timeout=0)

    def test_reuses_expected_remote_branch_and_review(self):
        with TemporaryDirectory() as folder:
            run = Path(folder)
            bundle = run / "candidate.bundle"
            bundle.write_bytes(b"test bundle")
            base = "b" * 40
            commit = "c" * 40
            plan = {"base": base, "publication": {
                "repository": "owner/game", "base_branch": "develop", "title": "Art",
            }}
            identity = {"manifest": "a" * 64}
            assembled = {"bundle_sha256": digest(bundle), "commit": commit}
            github = Mock()
            github.open_prs.return_value = ["review"]
            remote = f"{base}\trefs/heads/develop\n{commit}\trefs/heads/art-review/{'a' * 24}"
            with patch("art_handoff.command", side_effect=["", remote]) as git:
                self.assertEqual(publish(plan, identity, assembled, run, github), "review")
                self.assertEqual(git.call_count, 2)
            github.create_pr.assert_not_called()
            with patch("art_handoff.command", side_effect=["", remote.replace(commit, "d" * 40)]):
                with self.assertRaisesRegex(ValueError, "unexpected revision"):
                    publish(plan, identity, assembled, run, github)


if __name__ == "__main__":
    unittest.main()

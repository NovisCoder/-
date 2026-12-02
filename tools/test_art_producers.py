import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from art_handoff import apply_claude_task, copy_asset


class ArtProducersTest(unittest.TestCase):
    def test_claude_receipt_prevents_a_second_model_call(self):
        with TemporaryDirectory() as folder:
            root = Path(folder)
            exe = root / "claude"
            exe.touch()
            checkout = root / "repo"
            checkout.mkdir()
            task = {
                "executable": str(exe),
                "target": "game/assets/fixture.md",
                "prompt": "Write the fixture receipt.",
            }
            status = json.dumps({"loggedIn": True, "authMethod": "claude.ai"})
            result = json.dumps({"result": "Fixture passed."})
            with patch("art_handoff.command", side_effect=[status, result, "", ""]):
                apply_claude_task(task, checkout, root)
            self.assertEqual((checkout / task["target"]).read_text().strip(), "Fixture passed.")
            with patch("art_handoff.command", side_effect=["", ""]) as git:
                apply_claude_task(task, checkout, root)
                self.assertTrue(all(call[0][0][0] == "git" for call in git.call_args_list))
            (root / "claude-response.json").unlink()
            with patch("art_handoff.command") as call:
                with self.assertRaisesRegex(ValueError, "reserved"):
                    apply_claude_task(task, checkout, root)
                call.assert_not_called()

    def test_generated_file_mode_rejects_files_outside_declared_scope(self):
        with TemporaryDirectory() as folder:
            root = Path(folder)
            exe = root / "claude"
            exe.touch()
            checkout = root / "repo"
            checkout.mkdir()
            task = {"executable": str(exe), "paths": ["game/tests/test_step21.gd"], "prompt": "Test"}
            status = json.dumps({"loggedIn": True, "authMethod": "claude.ai"})
            response = json.dumps({"result": json.dumps({"game/project.godot": "unexpected"})})
            with patch("art_handoff.command", side_effect=[status, response]):
                with self.assertRaisesRegex(ValueError, "outside the declared scope"):
                    apply_claude_task(task, checkout, root)
            self.assertFalse((checkout / "game/project.godot").exists())

    def test_asset_download_rejects_unrelated_url_before_requesting_it(self):
        with patch("art_handoff.urlopen") as fetch:
            asset = {"result_url": "https://example.com/fixture.png", "generation_id": "fixture"}
            with self.assertRaisesRegex(ValueError, "approved Higgsfield result"):
                copy_asset(asset, Path("unused.png"))
            fetch.assert_not_called()


if __name__ == "__main__":
    unittest.main()

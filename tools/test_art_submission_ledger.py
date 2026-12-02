import json
from pathlib import Path
import tempfile
import unittest

from art_handoff import digest, save, validate_submission
from art_submission_ledger import edit


class ArtSubmissionLedgerTest(unittest.TestCase):
    def test_approval_resume_and_duplicate_refusal(self):
        reference = "3cdb990a-a107-4199-a914-24e80ea21d34"
        submitted = "edcbe7a2-281b-4cc8-9e9c-6df93f909af1"
        with tempfile.TemporaryDirectory() as folder:
            plan = Path(folder) / "plan.json"
            state = Path(folder) / "state.json"
            save(plan, {"max_credits": "1.25", "jobs": {"dad": {
                "quote_ref": "quote:fixture", "credits": "1.25", "reference_ids": [reference],
            }}})
            with self.assertRaisesRegex(ValueError, "pending approval"):
                edit(plan, state, "reserve", key="dad")
            with self.assertRaisesRegex(ValueError, "does not match"):
                edit(plan, state, "approve", value="wrong")
            edit(plan, state, "approve", value=digest(plan))
            self.assertEqual(edit(plan, state, "reserve", key="dad")["quote_ref"], "quote:fixture")
            with self.assertRaisesRegex(ValueError, "already has a reservation"):
                edit(plan, state, "reserve", key="dad")
            edit(plan, state, "record", key="dad", value=submitted)
            self.assertEqual(edit(plan, state, "status")["jobs"]["dad"]["job_id"], submitted)
            self.assertEqual(edit(plan, state, "record", key="dad", value=submitted)["status"], "submitted")
            handoff = {"submission": {"plan": str(plan), "ledger": str(state)}, "assets": [{
                "job_key": "dad", "generation_id": submitted, "reference_ids": [reference],
            }]}
            validate_submission(handoff)
            handoff["assets"][0]["reference_ids"] = [submitted]
            with self.assertRaisesRegex(ValueError, "does not match the recorded submission"):
                validate_submission(handoff)
            changed = json.loads(plan.read_text(encoding="utf-8"))
            changed["max_credits"] = "2"
            save(plan, changed)
            with self.assertRaisesRegex(ValueError, "Plan changed"):
                edit(plan, state, "status")
            changed["max_credits"] = "1"
            save(plan, changed)
            with self.assertRaisesRegex(ValueError, "exceed plan"):
                edit(plan, state, "status")


if __name__ == "__main__":
    unittest.main()

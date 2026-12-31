# tools/build/remap-runtime/tests/build/survivors/remap_runtime_build_survivors_publication_mutation_test.py
"""The staging publication judges its deadline before its last input check.

The final input check opens with the same deadline test, so a deadline that
expires during the publishing rename is refused with the same code either
way; only the boundary journal shows whether the publication answered first,
before any new input span was written.

Covers: Publication.
"""

import json
import unittest
from unittest.mock import patch
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import remap_runtime_build_inputs_mutation_test as inputs
from remap_runtime_build_owned_mutation_support import BUILD

JOURNAL = "owned-compilation-boundaries.jsonl"


class Publication(inputs.Clocked):
    def setUp(self):
        super().setUp()
        self.inputs = self.snapshot()

    def spans(self):
        """Stages of the input spans entered, with how each one ended."""
        rows = [json.loads(line) for line in (self.owner / JOURNAL).read_text().splitlines()]
        self.assertEqual(rows[-1]["event"], "writer_end")
        return [
            (row["event"], row["stage"])
            for row in rows
            if row.get("stage") == "inputs" and row["event"] != "writer_end"
        ]

    def test_a_deadline_spent_by_the_rename_is_refused_before_any_input_span(self):
        real = BUILD.os.rename

        def rename(source, target):
            real(source, target)
            self.expire()

        with (
            patch.object(BUILD.os, "rename", rename),
            BUILD._observe_compilation(self.owner),
        ):
            self.refused(
                "phase_deadline",
                lambda: BUILD.stage_inputs(self.inputs, self.owner, 10),
                "The single calibration deadline expired or is invalid",
            )
        # The tree was published; the three input checks before the rename
        # each completed, and no fourth one was opened after it.
        self.assertTrue((self.owner / "source-inputs" / "a").is_file())
        self.assertEqual(self.spans(), [("enter", "inputs"), ("complete", "inputs")] * 3)


if __name__ == "__main__":
    unittest.main()

# tools/diagnostics/macos/number-row/tests/input_source_xctest_marker_mutation_test.py
"""A refused retirement leaves a complete text record that blocks later phases."""

import contextlib
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import input_source_xctest_isolation as subject


class Marker(unittest.TestCase):
    def test_the_marker_is_one_terminated_json_line(self):
        cases = [("C", "testA", "func testA() {}\n")]
        with tempfile.TemporaryDirectory() as temporary:
            evidence = Path(temporary)
            refused = subject.NativeChildRetirementError(3, False)

            def child(command, transcript):
                transcript.write_text("", encoding="utf-8")
                raise refused

            with (
                mock.patch.object(subject, "inventory", return_value=list(cases)),
                mock.patch.object(subject, "run_child", side_effect=child),
                contextlib.redirect_stdout(io.StringIO()),
            ):
                status = subject.run(evidence, Path("p"), Path("s"), "forward")
            text = (evidence / "isolation-retirement-refused.json").read_text(encoding="utf-8")
            self.assertEqual(status, 75)
            self.assertTrue(text.endswith("}\n"))
            self.assertEqual(text.count("\n"), 1)
            self.assertFalse(json.loads(text)["retirement_confirmed"])


if __name__ == "__main__":
    unittest.main()

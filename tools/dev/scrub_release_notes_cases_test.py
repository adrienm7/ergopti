#!/usr/bin/env python3
# tools/dev/scrub_release_notes_cases_test.py
"""scrub-release-notes.py strips with the build's own rule, not a namesake's."""

from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent / "scrub-release-notes.py"


class RuleTests(unittest.TestCase):
    def test_a_module_of_the_same_name_earlier_on_the_path_is_not_used(self) -> None:
        probe = (
            "import importlib.util, sys\n"
            "sys.path.insert(0, sys.argv[2])\n"
            "spec = importlib.util.spec_from_file_location('probe', sys.argv[1])\n"
            "module = importlib.util.module_from_spec(spec)\n"
            "spec.loader.exec_module(module)\n"
            "print(module.scrub('a\\nsee https://claude.ai/code/session_X'))\n"
        )
        with tempfile.TemporaryDirectory() as temporary:
            (Path(temporary) / "build_changelog.py").write_text(
                "import re\nTOOL_ATTRIBUTION_RE = re.compile('(?!)')\n", encoding="utf-8"
            )
            result = subprocess.run(
                [sys.executable, "-B", "-c", probe, str(SCRIPT), temporary],
                capture_output=True,
                text=True,
                check=False,
            )
        self.assertEqual((result.returncode, result.stdout), (0, "a\n"), result.stderr)


if __name__ == "__main__":
    unittest.main()

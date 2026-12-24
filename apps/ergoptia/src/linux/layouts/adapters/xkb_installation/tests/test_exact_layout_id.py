"""The installer names files after a layout id, so an id is matched to its very end.

Python's ``$`` also matches before a final line feed, as PCRE's does on Windows:
``ergol\\n`` passed the id rule and reached the file names of the XKB tree
(trailing-newline-2026-12-24).
"""

from __future__ import annotations

import io
import json
import sys
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import user_layout_installer as installer  # noqa: E402


class ExactLayoutId(unittest.TestCase):
    def test_an_id_ending_with_a_line_break_reaches_no_command(self) -> None:
        output = io.StringIO()
        with mock.patch.object(installer, "user_root") as root, redirect_stdout(output):
            code = installer.main(["uninstall", "--layout-id", "ergol\n"])
        self.assertEqual(code, installer.EXIT_ARGUMENTS)
        self.assertEqual(json.loads(output.getvalue())["detail"], "invalid layout id")
        root.assert_not_called()


if __name__ == "__main__":
    unittest.main()

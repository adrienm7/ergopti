# packages/features/apps/tests/macos/unit/python/test_builder_mutation.py

"""
==============================================================================
MODULE: App Cloner Reference Builder — Behaviour Tests
DESCRIPTION:
The retired Python/Tk builder must only say that it is not used.
==============================================================================
"""

import contextlib
import io
import runpy
import unittest
from pathlib import Path

SOURCE = (
    Path(__file__).resolve().parents[4]
    / "src"
    / "macos"
    / "App Cloner.app/Contents/Resources/builder.py"
)
NOTICE = "This Python/Tk builder is kept for reference and is not used by default.\n"


def run(run_name):
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        namespace = runpy.run_path(str(SOURCE), run_name=run_name)
    return namespace, out.getvalue()


class BuilderTests(unittest.TestCase):
    def test_running_the_script_prints_the_notice_once(self):
        self.assertEqual(run("__main__")[1], NOTICE)

    def test_importing_prints_nothing_until_main_is_called(self):
        namespace, printed = run("builder_under_test")
        self.assertEqual(printed, "")
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            namespace["main"]()
        self.assertEqual(out.getvalue(), NOTICE)


if __name__ == "__main__":
    unittest.main()

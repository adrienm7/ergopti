"""The installers as programs: started from any folder, beside any namesake.

install.sh, the daemon and the re-run without privileges start these files by
their path. Each must find its sibling modules whatever the working folder
holds, and end with its documented exit code.
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from installer_checkout import INSTALLER_DIR  # noqa: E402

MODULES = (
    "desktop_activation",
    "user_layout_installer",
    "xkb_diagnose",
    "xkb_files_installer_clean",
    "xkb_files_installer_legacy",
)


class ProgramTests(unittest.TestCase):
    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.folder = Path(owner.name)

    def run_python(self, *arguments):
        return subprocess.run(
            [sys.executable, *arguments],
            cwd=str(self.folder),
            env={**os.environ, "PYTHONIOENCODING": "utf-8", "ERGOPTI_XKB_USER_HOME": "/nowhere"},
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            encoding="utf-8",
            check=False,
        )

    def test_the_installer_s_own_modules_win_over_the_working_folder(self):
        for name in ("layout_package", "desktop_activation"):
            (self.folder / (name + ".py")).write_text("raise SystemExit(9)\n", encoding="utf-8")
        for name in MODULES:
            loader = (
                "import importlib.util as u\n"
                "s = u.spec_from_file_location('loaded', %r)\n"
                "import sys\nm = u.module_from_spec(s)\nsys.modules['loaded'] = m\n"
                "s.loader.exec_module(m)\n" % str(INSTALLER_DIR / (name + ".py"))
            )
            with self.subTest(name):
                result = self.run_python("-c", loader)
                self.assertEqual(result.returncode, 0, result.stderr)

    def test_the_exit_codes_reach_the_caller(self):
        for name, arguments, code in (
            ("user_layout_installer", ("activate", "--layout-id", "9"), 2),
            ("xkb_diagnose", ("--help",), 0),
            ("xkb_files_installer_clean", ("--activate-only", "--deactivate-only"), 2),
            ("xkb_files_installer_legacy", ("--activate-only",), 4),
        ):
            with self.subTest(name):
                result = self.run_python(str(INSTALLER_DIR / (name + ".py")), *arguments)
                self.assertEqual(result.returncode, code, result.stderr)
                self.assertNotEqual(result.stdout + result.stderr, "")

    def test_the_diagnostic_program_reads_its_options(self):
        result = self.run_python(str(INSTALLER_DIR / "xkb_diagnose.py"), "--help")
        self.assertTrue(result.stdout.startswith("Usage"), result.stdout[:80])

    def test_the_legacy_installer_writes_its_steps(self):
        legacy = str(INSTALLER_DIR / "xkb_files_installer_legacy.py")
        self.assertEqual(
            self.run_python(legacy, "--activate-only").stderr,
            "ERROR: --activate-only requires --layout-id.\n",
        )
        result = self.run_python(
            "-c",
            "import sys; sys.path.insert(0, %r); import xkb_files_installer_legacy as l, logging; "
            "logging.debug('hidden'); logging.info('shown')" % str(INSTALLER_DIR),
        )
        self.assertEqual(result.stderr, "INFO: shown\n")

    def test_the_daemon_reads_one_report(self):
        result = self.run_python(
            str(INSTALLER_DIR / "user_layout_installer.py"), "activate", "--layout-id", "9"
        )
        self.assertEqual(json.loads(result.stdout)["detail"], "invalid layout id")


if __name__ == "__main__":
    unittest.main()

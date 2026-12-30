"""Pin the bounded receipts and exact read-only diagnostic commands."""

from pathlib import Path
import plistlib
import subprocess
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import hs274_accessibility_diagnostics as diagnostics

PREDICATE = (
    '(process == "tccd" OR process == "System Settings") AND '
    '(eventMessage CONTAINS[c] "hammerspoon" OR '
    'eventMessage CONTAINS[c] "kTCCServiceAccessibility")'
)
LOG = ["/usr/bin/log", "show", "--last", "2m", "--style", "compact", "--info", "--predicate"]


class ReceiptMutationTests(unittest.TestCase):
    def test_tail_and_truncation_boundary(self):
        limit = 16384
        self.assertEqual(diagnostics.OUTPUT_LIMIT, limit)
        exact = "a" + "b" * (limit - 1)
        self.assertEqual(
            diagnostics.output_receipt(exact, None),
            {"stdout": exact, "stderr": "", "truncated": False},
        )
        self.assertEqual(
            diagnostics.output_receipt(b"\xff", "z" + exact),
            {"stdout": "�", "stderr": exact, "truncated": True},
        )


class FailureMutationTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        self.app = self.make("Hammerspoon.app")
        self.report = {}
        self.commands = []

    def make(self, name, binary=True):
        contents = self.root / name / "Contents"
        (contents / "MacOS").mkdir(parents=True)
        if binary:
            (contents / "MacOS/Hammerspoon").write_text("x")
        with (contents / "Info.plist").open("wb") as target:
            plistlib.dump(
                {"CFBundleIdentifier": "id", "CFBundleExecutable": "exe", "Other": "n"}, target
            )
        return self.root / name

    def retain(self, app=None, pids=(), failure=None):
        def run(command, **options):
            self.commands.append((command, options))
            if failure:
                raise failure
            return SimpleNamespace(returncode=3, stdout="o", stderr="e")

        with patch.object(diagnostics.subprocess, "run", run):
            diagnostics.retain_failure(self.report, app or self.app, pids)
        return self.report["hammerspoon_admission_diagnostics"]

    def test_bundle_and_commands(self):
        evidence = self.retain()
        self.assertEqual(
            evidence["bundle"],
            {
                "CFBundleIdentifier": "id",
                "CFBundleExecutable": "exe",
                "CFBundleVersion": None,
                "CFBundleShortVersionString": None,
            },
        )
        self.assertEqual(evidence["path"], str(self.app))
        app = str(self.app)
        self.assertEqual(
            [command for command, _ in self.commands],
            [
                ["/usr/bin/codesign", "--verify", "--strict", app],
                ["/usr/bin/codesign", "--display", "--verbose=4", "-r-", app],
                LOG + [PREDICATE],
            ],
        )
        for _, options in self.commands:
            self.assertEqual(options, {"capture_output": True, "text": True, "timeout": 5})
        receipt = {"exit": 3, "stdout": "o", "stderr": "e", "truncated": False}
        for name in ("signature_verify", "signature_identity", "tcc"):
            self.assertEqual(evidence[name], receipt)
        self.assertNotIn("owner_pids", evidence)

    def test_owner_predicate(self):
        evidence = self.retain(pids=(1, 25))
        self.assertEqual(evidence["owner_pids"], [1, 25])
        markers = ['eventMessage CONTAINS[c] "hammerspoon"']
        for pid in (1, 25):
            markers += [
                f'eventMessage CONTAINS "msgID={pid}."',
                f'eventMessage CONTAINS "pid={pid},"',
                f'eventMessage CONTAINS "pid:{pid},"',
            ]
        self.assertEqual(
            self.commands[-1][0],
            LOG + ['(process == "tccd") AND (' + " OR ".join(markers) + ")"],
        )
        self.assertIn("tcc_owner", evidence)

    def test_invalid_pids(self):
        for pids in ((0,), (True,), ("1",)):
            with self.subTest(pids):
                with self.assertRaisesRegex(
                    ValueError, "^Invalid native Hammerspoon diagnostic process identity$"
                ):
                    self.retain(pids=pids)

    def test_foreign_bundle_runs_nothing(self):
        for app in (self.make("Other.app"), self.make("x/Hammerspoon.app", binary=False)):
            with self.subTest(app):
                evidence = self.retain(app=app)
                self.assertEqual(
                    evidence["bundle_error"], "ValueError: Missing owned Hammerspoon bundle"
                )
                self.assertEqual(self.commands, [])

    def test_missing_bundle_is_retained(self):
        evidence = self.retain(app=self.root / "absent")
        self.assertTrue(evidence["bundle_error"].startswith("FileNotFoundError: "))
        self.assertEqual(self.commands, [])

    def test_timeouts_and_errors_are_retained_per_command(self):
        error = subprocess.TimeoutExpired("log", 5, output="p")
        evidence = self.retain(failure=error)
        self.assertEqual(
            evidence["tcc"],
            {
                "error": f"TimeoutExpired: {error}",
                "timed_out": True,
                "stdout": "p",
                "stderr": "",
                "truncated": False,
            },
        )
        self.report.clear()
        evidence = self.retain(failure=OSError("gone"))
        for name in ("signature_verify", "signature_identity", "tcc"):
            self.assertEqual(evidence[name], {"error": "OSError: gone"})


if __name__ == "__main__":
    unittest.main()

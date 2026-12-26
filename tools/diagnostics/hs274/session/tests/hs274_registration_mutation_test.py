"""Suspend registration helpers in a temporary tree with fake privileged commands."""

import os
from pathlib import Path
import stat
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import hs274_registration as registration

BASE = "/Library/Application Support/org.pqrs/Karabiner-Elements"


class RegistrationMutationTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        self.paths = []
        for index in range(3):
            path = self.root / f"helper{index}"
            path.write_text("x")
            path.chmod(0o755)
            self.paths.append(path)
        self.chmods = []
        self.refusals = []
        self.refusal = SimpleNamespace(returncode=126, stdout="o", stderr="x: Permission denied")
        self.apply = lambda mode, path: os.chmod(path, int(mode, 8))
        self.report = {}

    def require_success(self, arguments):
        self.assertEqual(arguments[:3], ["sudo", "-n", "chmod"])
        self.chmods.append((arguments[3], arguments[4]))
        self.apply(arguments[3], arguments[4])

    def command(self, arguments):
        self.refusals.append(arguments)
        return self.refusal

    def suspend(self, body=None, platform="darwin", **environment):
        values = {"GITHUB_ACTIONS": "true", "HS274_DEVELOPMENT_ROOT": "/dev"}
        values.update(environment)
        helpers = tuple((path, f"query{i}") for i, path in enumerate(self.paths))
        with (
            patch.dict("os.environ", values),
            patch.object(registration.sys, "platform", platform),
            patch.object(registration, "helper_paths", return_value=helpers),
            patch.object(registration, "require_success", self.require_success),
            patch.object(registration, "command", self.command),
        ):
            with registration.suspended_registration(self.report):
                if body:
                    body()

    def modes(self):
        return [stat.S_IMODE(path.lstat().st_mode) for path in self.paths]

    def test_helper_paths(self):
        daemons = "Karabiner-Elements Privileged Daemons v2"
        agents = "Karabiner-Elements Non-Privileged Agents v2"
        self.assertEqual(
            [(str(path), query) for path, query in registration.helper_paths()],
            [
                (f"{BASE}/{daemons}.app/Contents/MacOS/{daemons}", "core-daemons-enabled"),
                (f"{BASE}/{agents}.app/Contents/MacOS/{agents}", "core-agents-enabled"),
                (
                    f"{BASE}/Karabiner-Core-Service.app/Contents/MacOS/Karabiner-Core-Service",
                    "permission-check",
                ),
            ],
        )

    def test_blocks_then_restores_in_reverse(self):
        self.suspend(body=lambda: self.assertEqual(self.modes(), [0o644] * 3))
        self.assertEqual(self.modes(), [0o755] * 3)
        names = [str(path) for path in self.paths]
        self.assertEqual(
            self.chmods,
            [("644", name) for name in names] + [("755", name) for name in reversed(names)],
        )
        self.assertEqual(
            self.refusals,
            [
                ["sudo", "-n", "/usr/bin/env", "LC_ALL=C", name, f"query{i}"]
                for i, name in enumerate(names)
            ],
        )
        first = self.report["registration_helpers"][0]
        current = self.paths[0].lstat()
        self.assertEqual(
            first,
            {
                "path": names[0],
                "device": current.st_dev,
                "inode": current.st_ino,
                "original_mode": 0o755,
                "blocked_mode": 0o644,
                "restored": True,
                "execution_refusal": {"exit": 126, "stdout": "o", "stderr": "x: Permission denied"},
            },
        )

    def test_host_requirements(self):
        for options, message in (
            ({"platform": "linux"}, "disposable macOS Actions"),
            ({"GITHUB_ACTIONS": "false"}, "disposable macOS Actions"),
            ({"HS274_DEVELOPMENT_ROOT": ""}, "explicit development mode"),
        ):
            with self.subTest(options):
                with self.assertRaisesRegex(
                    RuntimeError, "^Registration suspension requires " + message + "$"
                ):
                    self.suspend(**options)
                self.assertEqual(self.chmods, [])
                self.assertEqual(self.report, {})

    def test_execution_must_be_refused_explicitly(self):
        for code, error in ((0, "Permission denied"), (126, "not found"), (127, "nothing")):
            self.refusal = SimpleNamespace(returncode=code, stdout="", stderr=error)
            with self.subTest(code=code, error=error):
                with self.assertRaisesRegex(
                    RuntimeError,
                    "^Native registration helper execution was not explicitly refused$",
                ):
                    self.suspend()
                self.assertEqual(self.modes(), [0o755] * 3)

    def test_non_executable_helper_is_refused(self):
        self.paths[0].chmod(0o644)
        with self.assertRaisesRegex(
            RuntimeError, "^Installed registration helper was already non-executable$"
        ):
            self.suspend()
        self.assertEqual(self.chmods, [])

    def test_permission_change_during_fixture_is_detected(self):
        def body():
            self.paths[1].chmod(0o700)
            registration.verify_registration_block(self.report)

        with self.assertRaisesRegex(
            RuntimeError, "^Registration helper permissions changed during the fixture$"
        ):
            self.suspend(body=body)
        self.assertEqual(self.modes(), [0o755] * 3)

    def test_failed_restoration_is_reported(self):
        def apply(mode, path):
            if mode == "644":
                os.chmod(path, 0o644)

        self.apply = apply
        with self.assertRaisesRegex(
            RuntimeError, "^Registration helper permissions were not restored$"
        ):
            self.suspend()
        self.assertFalse(self.report["registration_helpers"][0]["restored"])

    def test_record_is_not_restored_while_suspended(self):
        def body():
            states = [r["restored"] for r in self.report["registration_helpers"]]
            self.assertEqual(states, [False] * 3)

        self.suspend(body=body)

    def test_replaced_helper_is_never_given_back_a_mode(self):
        def body():
            other = self.root / "other"
            other.write_text("y")
            other.replace(self.paths[2])

        with self.assertRaisesRegex(RuntimeError, "^Registration helper identity changed$"):
            self.suspend(body=body)
        self.assertNotIn(("755", str(self.paths[2])), self.chmods)

    def test_linked_helper_is_refused_before_any_change(self):
        real = self.root / "real"
        self.paths[0].rename(real)
        self.paths[0].symlink_to(real)
        with self.assertRaisesRegex(
            RuntimeError, "^Registration helper is not a direct regular file$"
        ):
            self.suspend()
        self.assertEqual(self.chmods, [])

    def test_single_execute_bit_counts_as_executable(self):
        self.paths[0].chmod(0o601)
        self.suspend(body=lambda: self.assertEqual(self.modes()[0], 0o600))
        self.assertEqual(self.modes()[0], 0o601)

    def test_ineffective_block_is_detected(self):
        self.apply = lambda mode, path: None
        with self.assertRaisesRegex(
            RuntimeError, "^Registration helper permissions changed during the fixture$"
        ):
            self.suspend()
        self.assertEqual(self.refusals, [])

    def test_identity_checks(self):
        path = self.paths[0]
        current = path.lstat()
        record = {"path": str(path), "device": current.st_dev, "inode": current.st_ino}
        self.assertEqual(registration.inspect_owned(record), 0o755)
        for field in ("device", "inode"):
            with self.assertRaisesRegex(RuntimeError, "^Registration helper identity changed$"):
                registration.inspect_owned(dict(record, **{field: record[field] + 1}))
        link = self.root / "link"
        link.symlink_to(path)
        nested = self.root / "alias"
        nested.symlink_to(self.root)
        for other in (link, self.root, nested / "helper0"):
            with self.subTest(other):
                with self.assertRaisesRegex(
                    RuntimeError, "^Registration helper is not a direct regular file$"
                ):
                    registration.inspect_owned(dict(record, path=str(other)))


if __name__ == "__main__":
    unittest.main()

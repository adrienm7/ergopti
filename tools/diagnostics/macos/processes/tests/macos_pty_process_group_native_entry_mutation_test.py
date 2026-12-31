#!/usr/bin/env python3
# tools/diagnostics/macos/processes/tests/macos_pty_process_group_native_entry_mutation_test.py
"""Run the inert Darwin programs for real and pin the gate entry point."""

import contextlib
import hashlib
import io
import json
import os
import signal
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from macos_pty_process_group_native_mutation_test import (
    DIAGNOSTICS,
    pty,
)

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))


class Scripts(unittest.TestCase):
    """The inert leader and descendant are portable programs; run them for real."""

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)

    def test_leader_waits_for_permission_and_its_descendant_resists_term(self):
        ready, permit = self.root / "ready", self.root / "permit"
        leader = subprocess.Popen(
            [sys.executable, "-B", "-c", pty.LEADER, str(ready), str(permit), pty.DESCENDANT],
            start_new_session=True,
        )
        self.addCleanup(leader.wait)
        self.addCleanup(self.retire, leader.pid)
        pty.wait_until(lambda: ready.exists() and ready.stat().st_size, 60, "not ready")
        packet = json.loads(ready.read_text())
        self.assertEqual((packet["ppid"], packet["pgid"]), (leader.pid, leader.pid))
        self.assertIsNone(leader.poll())
        os.kill(packet["pid"], signal.SIGTERM)
        permit.touch()
        self.assertEqual(leader.wait(timeout=60), 78)
        os.kill(packet["pid"], 0)

    def retire(self, group):
        with contextlib.suppress(ProcessLookupError):
            os.killpg(group, signal.SIGKILL)

    def test_leader_without_permission_exits_79(self):
        result = subprocess.run(
            [
                sys.executable,
                "-B",
                "-c",
                pty.LEADER,
                str(self.root / "r"),
                str(self.root / "p"),
                "pass",
            ],
            timeout=60,
        )
        self.assertEqual(result.returncode, 79)

    def test_descendant_ends_by_itself(self):
        result = subprocess.run(
            [sys.executable, "-B", "-c", pty.DESCENDANT, str(self.root / "r")],
            capture_output=True,
            timeout=60,
        )
        self.assertEqual((result.returncode, result.stderr), (0, b""))

    def test_script_requires_its_options_and_darwin(self):
        script = str(DIAGNOSTICS / "macos/processes/macos_pty_process_group_native.py")
        for arguments, expected in (
            (["--output-dir", "x"], "required: --source"),
            (["--source", "x"], "required: --output-dir"),
        ):
            result = subprocess.run(
                [sys.executable, script, *arguments], capture_output=True, text=True, check=False
            )
            self.assertEqual(result.returncode, 2)
            self.assertIn(expected, result.stderr)
        if sys.platform != "darwin":
            result = subprocess.run(
                [sys.executable, script, "--source", "x", "--output-dir", "y"],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertIn(
                "RuntimeError: This receiving tier requires Darwin; no skip or model success\n",
                result.stderr,
            )


class Main(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.source = self.root / "shell.lua"
        self.source.write_bytes(
            b"x\nlocal WRAPPER_SOURCE = [[print(1)\nprint(2)\n]]\n\n--- Removes it\n"
        )
        self.output = self.root / "out"
        self.output.mkdir()

    def run_main(self, receive, platform="darwin", output=None):
        argv = ["x", "--source", str(self.source), "--output-dir", str(output or self.output)]
        stdout = io.StringIO()
        with (
            mock.patch.object(pty.sys, "argv", argv),
            mock.patch.object(pty.sys, "platform", platform),
            mock.patch.object(pty, "NativeProcessGroups", lambda: "native"),
            mock.patch.object(pty, "receive", receive),
            contextlib.redirect_stdout(stdout),
        ):
            pty.main()
        return stdout.getvalue()

    def receipt(self):
        (container,) = self.output.iterdir()
        self.assertRegex(container.name, "^pty-native-[a-z0-9_]{8}$")
        self.assertEqual(container.stat().st_mode & 0o777, 0o700)
        return container, json.loads((container / "receipt.json").read_bytes())

    def test_two_passing_rows_publish_the_receipt(self):
        calls = []

        def receive(wrapper, mode, trial, native):
            calls.append((wrapper, mode, trial, native, trial.stat().st_mode & 0o777))
            return {"mode": mode, "extra": 1}

        printed = self.run_main(receive)
        container, receipt = self.receipt()
        self.assertEqual(
            calls,
            [
                ("print(1)\nprint(2)", "zombie", container / "zombie", "native", 0o700),
                ("print(1)\nprint(2)", "descendant", container / "descendant", "native", 0o700),
            ],
        )
        self.assertEqual(
            receipt,
            {
                "source_sha256": hashlib.sha256(self.source.read_bytes()).hexdigest(),
                "python": sys.version,
                "platform": "darwin",
                "rows": [
                    {"state": "passed", "mode": "zombie", "extra": 1},
                    {"state": "passed", "mode": "descendant", "extra": 1},
                ],
                "native_cases": 2,
                "permission_tier": "separate canonical recording model",
                "native_permission_failure_claimed": False,
            },
        )
        self.assertEqual(printed, json.dumps(receipt, indent=2) + "\n")

    def test_the_first_failure_is_reported_and_both_rows_kept(self):
        def receive(wrapper, mode, trial, native):
            raise RuntimeError("bad " + mode)

        with self.assertRaisesRegex(RuntimeError, "^Native PTY receiving refused: bad zombie$"):
            self.run_main(receive)
        _, receipt = self.receipt()
        self.assertEqual(
            receipt["rows"],
            [
                {"state": "failed", "mode": "zombie", "error": "bad zombie"},
                {"state": "failed", "mode": "descendant", "error": "bad descendant"},
            ],
        )

    def test_prerequisites(self):
        with self.assertRaisesRegex(RuntimeError, "^This receiving tier requires Darwin"):
            self.run_main(None, platform="linux")
        link = self.root / "link"
        link.symlink_to(self.output)
        for output in (link, self.root / "missing"):
            with self.assertRaisesRegex(RuntimeError, "^Owned evidence root missing$"):
                self.run_main(None, output=output)
        self.source.write_bytes(b"nothing")
        with self.assertRaisesRegex(RuntimeError, "^Actual canonical wrapper block is missing$"):
            self.run_main(None)
        self.assertEqual(list(self.output.iterdir()), [])


if __name__ == "__main__":
    unittest.main()

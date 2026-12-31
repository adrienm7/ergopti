#!/usr/bin/env python3
# tools/diagnostics/macos/processes/tests/macos_pty_process_group_native_evidence_mutation_test.py
"""Keep the PTY receiving evidence usable on a refusing wrapper or a strict umask.

No process is started: one wrapper never spawns, and the receiving rows are faked.
"""

import contextlib
import io
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

DIAGNOSTICS = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(DIAGNOSTICS))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_pty_process_group_native as pty  # noqa: E402  (sibling script)


class WrapperThatNeverSpawns(unittest.TestCase):
    def test_it_is_refused_after_its_observations_are_published(self):
        with tempfile.TemporaryDirectory() as folder:
            container = Path(folder)
            with self.assertRaisesRegex(RuntimeError, "^Actual child exit78 was not preserved"):
                pty.receive("raise SystemExit(0)", "zombie", container, None)
            observed = json.loads((container / "observations.json").read_bytes())
        self.assertEqual(
            (observed["wrapper_exit"], observed["leader_exit"], observed["events"]), (0, None, [])
        )


class StrictUmask(unittest.TestCase):
    def test_the_evidence_container_stays_usable_by_its_owner(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            source = root / "shell.lua"
            source.write_bytes(b"local WRAPPER_SOURCE = [[pass\n]]\n\n--- Removes it\n")
            output = root / "out"
            output.mkdir()
            argv = ["x", "--source", str(source), "--output-dir", str(output)]
            previous = os.umask(0o100)
            try:
                with (
                    mock.patch.object(sys, "argv", argv),
                    mock.patch.object(sys, "platform", "darwin"),
                    mock.patch.object(pty, "NativeProcessGroups", lambda: None),
                    mock.patch.object(pty, "receive", lambda *_: {}),
                    contextlib.redirect_stdout(io.StringIO()),
                ):
                    pty.main()
            finally:
                os.umask(previous)
            (container,) = output.iterdir()
            self.assertEqual(container.stat().st_mode & 0o777, 0o700)
            self.assertTrue((container / "receipt.json").is_file())
            for trial in ("zombie", "descendant"):
                (container / trial).chmod(0o700)


if __name__ == "__main__":
    unittest.main()

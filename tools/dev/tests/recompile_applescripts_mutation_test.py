#!/usr/bin/env python3
# tools/dev/tests/recompile_applescripts_mutation_test.py
"""Mutation-killing tests for recompile-applescripts.py.

osacompile and osadecompile exist only on macOS: they are faked at
subprocess.run, as is git's listing.
"""

from __future__ import annotations

import contextlib
import io
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from script_loading_mutation_test import DEV, load_script, run_script

SCRIPT = DEV / "recompile-applescripts.py"
MODULE = load_script(SCRIPT, "recompile_applescripts_m")


def done(code=0, out=b""):
    return subprocess.CompletedProcess([], code, out, b"")


class NormalizedTests(unittest.TestCase):
    def test_line_endings_indentation_and_blanks_are_ignored(self) -> None:
        self.assertEqual(MODULE.normalized("  a\r\n\r\n\tb \rc\n \n"), ["a", "b", "c"])
        self.assertEqual(MODULE.normalized("a\rb"), ["a", "b"])
        self.assertEqual(MODULE.normalized("aXb"), ["aXb"])


class PairsTests(unittest.TestCase):
    def test_only_side_by_side_pairs_sorted(self) -> None:
        listing = b"z.applescript\0z.scpt\0a.scpt\0a.applescript\0lonely.applescript\0x.scpt\0\0"
        with mock.patch.object(MODULE.subprocess, "run", return_value=done(out=listing)) as run:
            self.assertEqual(
                MODULE.tracked_pairs("/r"),
                [("a.applescript", "a.scpt"), ("z.applescript", "z.scpt")],
            )
        run.assert_called_once_with(
            ["git", "-C", "/r", "ls-files", "-z", "*.applescript", "*.scpt"],
            check=True,
            capture_output=True,
        )


class DecompileTests(unittest.TestCase):
    def test_success_failure_and_absence(self) -> None:
        with mock.patch.object(MODULE.subprocess, "run", return_value=done(out=b"a\xff")) as run:
            self.assertEqual(MODULE.decompile("p"), "a\ufffd")
        run.assert_called_once_with(["osadecompile", "p"], capture_output=True, timeout=60)
        with mock.patch.object(MODULE.subprocess, "run", return_value=done(code=1, out=b"a")):
            self.assertIsNone(MODULE.decompile("p"))
        for error in (OSError(), subprocess.TimeoutExpired("x", 1)):
            with mock.patch.object(MODULE.subprocess, "run", side_effect=error):
                self.assertIsNone(MODULE.decompile("p"))


class FakeTools:
    """osacompile writes the source; osadecompile reads the file back."""

    def __init__(self, compile_result=None, broken=(), listing=b""):
        self.compile_result = compile_result
        self.broken = broken
        self.listing = listing
        self.compiles = []

    def __call__(self, command, **options):
        if command[0] == "git":
            return done(out=self.listing)
        if command[0] == "osacompile":
            self.compiles.append((command, options))
            if isinstance(self.compile_result, BaseException):
                raise self.compile_result
            if self.compile_result is not None:
                return done(code=self.compile_result)
            Path(command[2]).write_bytes(Path(command[3]).read_bytes())
            return done()
        path = Path(command[1])
        data = path.read_bytes()
        if data.startswith(b"BROKEN") or path.name in self.broken:
            return done(code=1)
        if "candidate" in self.broken and path.name.startswith("tmp"):
            return done(code=1)
        return done(out=data)


class RebuildTests(unittest.TestCase):
    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        (self.root / "d").mkdir()

    def put(self, name, source, compiled):
        (self.root / f"d/{name}.applescript").write_text(source)
        (self.root / f"d/{name}.scpt").write_text(compiled)

    def rebuild(self, tools, name="a"):
        with mock.patch.object(MODULE.subprocess, "run", tools):
            return MODULE.rebuild(str(self.root), f"d/{name}.applescript", f"d/{name}.scpt")

    def listing(self):
        return sorted(os.listdir(self.root / "d"))

    def test_up_to_date_keeps_the_compiled_script(self) -> None:
        self.put("a", "  say 1\n", "say 1\n")
        tools = FakeTools()
        self.assertEqual(self.rebuild(tools), ("up_to_date", None))
        self.assertEqual((self.root / "d/a.scpt").read_text(), "say 1\n")
        self.assertEqual(self.listing(), ["a.applescript", "a.scpt"])
        command, options = tools.compiles[0]
        self.assertEqual(command[:2], ["osacompile", "-o"])
        self.assertEqual(Path(command[2]).parent, self.root / "d")
        self.assertTrue(command[2].endswith(".scpt"))
        self.assertEqual(command[3], str(self.root / "d/a.applescript"))
        self.assertEqual(options, {"capture_output": True, "timeout": 60})

    def test_stale_is_replaced(self) -> None:
        self.put("a", "say 2\n", "say 1\n")
        self.assertEqual(self.rebuild(FakeTools()), ("recompiled", None))
        self.assertEqual((self.root / "d/a.scpt").read_text(), "say 2\n")
        self.assertEqual(self.listing(), ["a.applescript", "a.scpt"])

    def test_the_candidate_descriptor_is_closed(self) -> None:
        self.put("a", "x", "x")
        before = len(os.listdir("/proc/self/fd"))
        self.rebuild(FakeTools())
        self.assertEqual(len(os.listdir("/proc/self/fd")), before)

    def test_each_failure_keeps_the_script(self) -> None:
        cases = [
            (FakeTools(broken=("a.scpt",)), "decompile_existing"),
            (FakeTools(compile_result=OSError()), "osacompile_unavailable"),
            (FakeTools(compile_result=subprocess.TimeoutExpired("x", 1)), "osacompile_unavailable"),
            (FakeTools(compile_result=3), "osacompile_exit_3"),
            (FakeTools(broken=("candidate",)), "decompile_rebuilt"),
        ]
        for tools, reason in cases:
            self.put("a", "say 2", "say 1")
            self.assertEqual(self.rebuild(tools), ("failed", reason), reason)
            self.assertEqual((self.root / "d/a.scpt").read_text(), "say 1")
            self.assertEqual(self.listing(), ["a.applescript", "a.scpt"])

    def main(self, tools):
        out = io.StringIO()
        with mock.patch.object(MODULE.subprocess, "run", tools), contextlib.redirect_stdout(out):
            status = MODULE.main(["t", str(self.root)])
        return status, out.getvalue()

    def test_every_script_is_tried_and_counted(self) -> None:
        self.put("a", "say 2", "BROKEN")
        self.put("b", "say 2", "say 1")
        self.put("c", "say 1", "say 1")
        self.put("e", "say 3", "say 1")
        listing = "".join(f"d/{n}.applescript\0d/{n}.scpt\0" for n in ("a", "b", "c", "e")).encode()
        self.assertEqual(
            self.main(FakeTools(listing=listing)),
            (
                1,
                "scpt_failed:d/a.scpt:decompile_existing\nrecompiled d/b.scpt\n"
                "up_to_date d/c.scpt\nrecompiled d/e.scpt\nscpt_recompiled:2\n",
            ),
        )
        self.assertEqual(self.main(FakeTools(listing=b"")), (0, "scpt_recompiled:0\n"))

    def test_usage(self) -> None:
        for argv in (["t"], ["t", "/nonexistent-root"], ["t", str(self.root), "x"]):
            err = io.StringIO()
            with contextlib.redirect_stderr(err):
                self.assertEqual(MODULE.main(argv), 2)
            self.assertEqual(err.getvalue(), "usage: recompile-applescripts.py <repository root>\n")

    def test_run_as_a_script_it_exits_with_the_status_of_main(self) -> None:
        self.assertEqual(run_script(SCRIPT)[0], 2)


if __name__ == "__main__":
    unittest.main()

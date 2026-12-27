# tools/test/mutation/tools/mutation-lanes/python_recorder_cases.py

"""
==============================================================================
MODULE: Python Line Recorder
DESCRIPTION:
What python_coverage.py records and what it leaves alone. The module is run
with a stand-in for sys.monitoring, so that the recorder measuring this very
test keeps its own place.
==============================================================================
"""

from __future__ import annotations

import hashlib
import os
import sys
import tempfile
import types
import unittest
from pathlib import Path

SOURCE = Path(__file__).resolve().parents[4] / "mutation" / "python_coverage.py"
LINE_EVENT, DISABLE, TOOL_ID = 32, object(), 1


class Monitoring:
    """sys.monitoring, keeping what is asked of it."""

    COVERAGE_ID, DISABLE = TOOL_ID, DISABLE
    events = types.SimpleNamespace(LINE=LINE_EVENT)

    def __init__(self) -> None:
        self.asked: list[tuple] = []

    def __getattr__(self, name: str):
        return lambda *given: self.asked.append((name, *given))


def load(home: str) -> tuple[dict, Monitoring]:
    """Runs the module as if it were installed in a folder."""
    monitoring = Monitoring()
    stand_in = types.ModuleType("sys")
    stand_in.base_prefix, stand_in.monitoring = sys.base_prefix, monitoring
    space = {"__name__": "python_coverage", "__file__": os.path.join(home, "python_coverage.py")}
    real = sys.modules["sys"]
    sys.modules["sys"] = stand_in
    try:
        exec(compile(SOURCE.read_bytes(), str(SOURCE), "exec"), space)
    finally:
        sys.modules["sys"] = real
    return space, monitoring


class Code:
    """The one field of a code object the recorder reads."""

    def __init__(self, name: str) -> None:
        self.co_filename = name


class Recorder(unittest.TestCase):
    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = Path(folder.name)
        self.known = self.home / "known.py"
        self.known.write_bytes(b"x = 1\n")
        self.other = self.home / "other.py"
        self.other.write_bytes(b"y = 2\n")
        self.digest = hashlib.sha256(b"x = 1\n").hexdigest()
        (self.home / "coverage-index").write_text(f"{self.digest}\n{'0' * 64}\n", encoding="ascii")
        self.target = self.home / "lines-é"

    def test_it_starts_on_every_line_under_its_own_name(self) -> None:
        space, monitoring = load(str(self.home))
        recorder = space["RECORDER"]
        self.assertEqual(
            monitoring.asked,
            [
                ("use_tool_id", TOOL_ID, "mutation"),
                ("register_callback", TOOL_ID, LINE_EVENT, recorder.line),
                ("set_events", TOOL_ID, LINE_EVENT),
            ],
        )

    def test_a_test_receives_each_line_of_a_known_source(self) -> None:
        space, monitoring = load(str(self.home))
        recorder = space["RECORDER"]
        monitoring.asked.clear()
        recorder.begin(str(self.target))
        self.assertEqual(monitoring.asked, [("restart_events",)])
        mask = os.umask(0o022)
        self.addCleanup(os.umask, mask)
        for number in (3, 9):
            self.assertIs(recorder.line(Code(str(self.known)), number), DISABLE)
        self.assertEqual(
            self.target.read_bytes(), f"{self.digest}\t3\n{self.digest}\t9\n".encode("ascii")
        )
        self.assertEqual(self.target.stat().st_mode & 0o777, 0o600)

    def test_an_interpreter_started_by_a_test_writes_to_the_same_file(self) -> None:
        first, _ = load(str(self.home))
        first["RECORDER"].begin(str(self.target))
        second, _ = load(str(self.home))
        second["RECORDER"].line(Code(str(self.known)), 4)
        self.assertEqual(self.target.read_text(encoding="ascii"), f"{self.digest}\t4\n")

    def test_before_any_test_nothing_is_written(self) -> None:
        space, _ = load(str(self.home))
        self.assertIs(space["RECORDER"].line(Code(str(self.known)), 1), DISABLE)
        self.assertEqual(sorted(os.listdir(self.home)), ["coverage-index", "known.py", "other.py"])

    def test_only_a_file_of_a_known_content_is_recorded(self) -> None:
        space, _ = load(str(self.home))
        recorder = space["RECORDER"]
        recorder.begin(str(self.target))
        for name in (str(self.other), str(self.home / "gone.py"), "<string>", os.__file__):
            recorder.line(Code(name), 1)
        self.assertFalse(self.target.exists())

    def test_text_and_the_standard_library_are_never_read(self) -> None:
        space, _ = load(str(self.home))
        recorder = space["RECORDER"]
        opened: list[str] = []
        space["open"] = lambda name, *_: opened.append(name) or open(os.devnull, "rb")
        for name in ("<frozen x>", os.path.join(sys.base_prefix, "lib", "x.py")):
            self.assertIsNone(recorder.digest(name))
        self.assertEqual(opened, [])

    def test_a_file_is_read_once_and_reading_it_is_not_followed(self) -> None:
        space, _ = load(str(self.home))
        recorder = space["RECORDER"]
        recorder.begin(str(self.target))
        read: list[str] = []

        def digest(name: str) -> str:
            read.append(name)
            # Reading the file runs lines of that file again.
            recorder.line(Code(name), 2)
            return self.digest

        recorder.digest = digest
        recorder.line(Code("a.py"), 5)
        recorder.line(Code("a.py"), 6)
        self.assertEqual(read, ["a.py"])
        self.assertEqual(
            self.target.read_text(encoding="ascii"), f"{self.digest}\t5\n{self.digest}\t6\n"
        )

    def test_without_a_target_nothing_is_written_even_where_it_runs(self) -> None:
        # A recorder started before any test has no file to write to; it must not
        # write to a path relative to the folder the interpreter runs in.
        space, _ = load(str(self.home))
        before = os.getcwd()
        os.chdir(self.home)
        self.addCleanup(os.chdir, before)
        space["RECORDER"].line(Code(str(self.known)), 1)
        self.assertEqual(sorted(os.listdir(self.home)), ["coverage-index", "known.py", "other.py"])

    def test_each_line_written_closes_its_file(self) -> None:
        # A line is written by every first execution, so a descriptor left open
        # each time would exhaust the process's descriptors in a long test.
        space, _ = load(str(self.home))
        recorder = space["RECORDER"]
        recorder.begin(str(self.target))
        opened: list[int] = []
        recorder._open = lambda *given: opened.append(os.open(*given)) or opened[-1]
        recorder.line(Code(str(self.known)), 1)
        self.assertEqual(len(opened), 1)
        with self.assertRaises(OSError):
            os.fstat(opened[0])

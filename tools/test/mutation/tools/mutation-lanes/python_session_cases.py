# tools/test/mutation/tools/mutation-lanes/python_session_cases.py

"""
==============================================================================
MODULE: Python Mutation Server, Its Measures and Verdicts
DESCRIPTION:
What a measure records of each test of a file, what a judge answers for a
mutant, and the conversation of the server with its lane. The line recorder is
a stand-in, so that the one measuring this test keeps its own place.
==============================================================================
"""

from __future__ import annotations

import hashlib
import json
import os
import signal
import subprocess
import sys
import tempfile
import time
import types
import unittest
from pathlib import Path

TOOL = Path(__file__).resolve().parents[4] / "mutation"
sys.path.insert(0, str(TOOL))

import python_server as server  # noqa: E402

CASES = """import time, unittest
import shop


class Cases(unittest.TestCase):
    def test_green(self):
        self.assertEqual(shop.double(2), 4)

    def test_red(self):
        self.fail("red é")

    def test_skipped(self):
        self.skipTest("not here")

    def test_wait(self):
        time.sleep(shop.PAUSE)
"""


class Stand:
    """A folder with a module and its test cases, and a stand-in recorder."""

    def __init__(self, case: unittest.TestCase, shop: str = "") -> None:
        folder = tempfile.TemporaryDirectory()
        case.addCleanup(folder.cleanup)
        self.folder = Path(os.path.realpath(folder.name))
        self.lines = self.folder / "lines"
        self.lines.mkdir()
        self.shop = self.write(
            "shop.py", shop or "PAUSE = 0\n\n\ndef double(a):\n    return a * 2\n"
        )
        self.cases = self.write("test_shop_cases.py", CASES)
        recorder = types.ModuleType("python_coverage")
        recorder.RECORDER = self
        real = sys.modules.get("python_coverage")
        sys.modules["python_coverage"] = recorder
        case.addCleanup(self.restore, real)

    @staticmethod
    def restore(real) -> None:
        if real:
            sys.modules["python_coverage"] = real
        else:
            del sys.modules["python_coverage"]

    def begin(self, target: str) -> None:
        """Records two lines, out of order and one twice, under the unit's file."""
        Path(target).write_text("d\t7\nd\t3\nd\t7\ne\t1\n", encoding="ascii")

    def write(self, name: str, text: str) -> str:
        (self.folder / name).write_text(text, encoding="utf-8")
        return str(self.folder / name)

    def measure(self, file: str) -> dict:
        return server.Measure(str(self.lines)).run(file)

    def judge(self, units: list, limit: float = 20, file: str = "", judge=None) -> dict:
        chosen = {"file": file or self.cases, "units": units, "limit": limit, "library": []}
        request = {"paths": [self.shop], "files": [chosen]}
        return (judge or server.Judge()).run(request)


LINES = {"d": [3, 7], "e": [1]}
GREEN = "test_shop_cases.Cases.test_green"
RED = "test_shop_cases.Cases.test_red"
SKIPPED = "test_shop_cases.Cases.test_skipped"
WAIT = "test_shop_cases.Cases.test_wait"


class Measures(unittest.TestCase):
    def test_every_test_of_a_file_is_recorded_with_its_lines(self) -> None:
        stand = Stand(self)
        answer = stand.measure(stand.cases)
        units = {unit.pop("name"): unit for unit in answer["units"]}
        self.assertEqual(list(units), [GREEN, RED, SKIPPED, WAIT])
        for unit in units.values():
            self.assertIsInstance(unit.pop("ms"), int)
        self.assertEqual(units[GREEN], {"green": True, "lines": LINES})
        self.assertEqual(
            units[RED], {"why": "AssertionError: red é", "green": False, "lines": LINES}
        )
        self.assertEqual(units[SKIPPED], {"skipped": "not here", "green": True, "lines": LINES})
        self.assertEqual(answer["lines"], LINES)
        self.assertIsInstance(answer["ms"], int)
        self.assertIsInstance(answer["library"], list)
        names = {hashlib.sha256(name.encode()).hexdigest() for name in ("import", GREEN)}
        self.assertLessEqual(names, set(os.listdir(stand.lines)))

    def test_a_unit_that_recorded_nothing_has_no_lines(self) -> None:
        stand = Stand(self)
        self.assertEqual(server.Measure(str(stand.lines)).lines("never"), {})

    def test_times_are_in_milliseconds(self) -> None:
        stand = Stand(self, "PAUSE = 0.3\n\n\ndef double(a):\n    return a * 2\n")
        answer = stand.measure(stand.cases)
        waited = next(unit for unit in answer["units"] if unit["name"] == WAIT)
        self.assertTrue(300 <= waited["ms"] < 3000, waited["ms"])
        self.assertLess(answer["ms"], 3000)

    def test_a_file_that_does_not_load_says_why(self) -> None:
        stand = Stand(self)
        broken = stand.write("test_broken_cases.py", "raise KeyError('at import')\n# TestCase\n")
        self.assertEqual(stand.measure(broken), {"red": "KeyError: 'at import'"})

    def test_what_never_ends_is_named(self) -> None:
        stand = Stand(self, "PAUSE = 30\n\n\ndef double(a):\n    return a * 2\n")
        saved = server.MEASURE_LIMIT
        server.MEASURE_LIMIT = 1.0
        self.addCleanup(setattr, server, "MEASURE_LIMIT", saved)
        self.assertEqual(stand.measure(stand.cases), {"red": f"{WAIT} never ends"})
        hangs = stand.write("test_hang_cases.py", "import time\ntime.sleep(30)  # TestCase\n")
        self.assertEqual(stand.measure(hangs), {"red": "its import never ends"})


class Verdicts(unittest.TestCase):
    def test_the_chosen_tests_green_let_the_mutant_survive(self) -> None:
        stand = Stand(self)
        self.assertEqual(stand.judge([[GREEN, 20], [SKIPPED, 20]]), {"state": "survived"})

    def test_the_first_red_test_is_named(self) -> None:
        stand = Stand(self)
        self.assertEqual(
            stand.judge([[GREEN, 20], [RED, 20], [WAIT, 20]]),
            {"state": "killed", "file": stand.cases, "unit": RED},
        )

    def test_a_test_past_its_own_limit_is_a_timeout(self) -> None:
        stand = Stand(self, "PAUSE = 30\n\n\ndef double(a):\n    return a * 2\n")
        started = time.monotonic()
        self.assertEqual(
            stand.judge([[WAIT, 1]]), {"state": "timeout", "file": stand.cases, "unit": WAIT}
        )
        self.assertLess(time.monotonic() - started, 10)

    def test_a_session_that_started_no_test_names_no_process(self) -> None:
        stand = Stand(self)
        broken = stand.write("test_broken_cases.py", "raise KeyError\n# TestCase\n")
        session = server.FileSession(str(broken), [GREEN], lambda _: None)
        self.addCleanup(session.close)
        self.assertEqual(len(list(session.messages(lambda _: 20))), 1)
        # A number, even 0, is a process or a group: one step away stands every process.
        self.assertIsNone(session.running)

    def test_a_test_the_mutant_took_away_is_not_run(self) -> None:
        stand = Stand(self)
        self.assertEqual(stand.judge([["gone", 20], [GREEN, 20]]), {"state": "survived"})

    def test_a_file_that_no_longer_loads_or_ends_the_process_kills(self) -> None:
        for text in ("raise KeyError('x')  # TestCase\n", "import os\nos._exit(0)  # TestCase\n"):
            stand = Stand(self)
            broken = stand.write("test_gone_cases.py", text)
            self.assertEqual(
                stand.judge([[GREEN, 20]], file=broken),
                {"state": "killed", "file": broken, "unit": None},
                text,
            )

    def test_the_library_modules_are_imported_before_the_fork(self) -> None:
        stand = Stand(self)
        sys.modules.pop("colorsys", None)
        chosen = {"file": stand.cases, "units": [], "limit": 20, "library": ["colorsys"]}
        server.Judge().run({"paths": [stand.shop], "files": [chosen]})
        self.assertIn("colorsys", sys.modules)

    def test_a_mutant_that_does_not_compile_is_invalid(self) -> None:
        stand = Stand(self)
        stand.write("shop.py", "def double(:\n")
        self.assertEqual(stand.judge([[GREEN, 20]]), {"state": "invalid"})

    def test_each_mutant_gives_every_changed_file_a_time_of_its_own(self) -> None:
        stand = Stand(self)
        other = stand.write("mount.py", "a = 1\n")
        judge = server.Judge()
        for stamp in (1_000_000_001, 1_000_000_002):
            self.assertTrue(judge.compiles([stand.shop, other]))
            self.assertEqual(os.stat(stand.shop).st_mtime, stamp)
            self.assertEqual(os.stat(other).st_mtime, stamp)


class Conversation(unittest.TestCase):
    def start(self) -> subprocess.Popen:
        child = subprocess.Popen(
            [sys.executable, str(TOOL / "python_server.py")],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            text=True,
        )
        self.addCleanup(self.stop, child)
        return child

    @staticmethod
    def stop(child: subprocess.Popen) -> None:
        if child.poll() is None:
            child.kill()
        child.wait()
        child.stdin.close()
        child.stdout.close()

    def test_one_answer_line_for_each_request_until_the_input_ends(self) -> None:
        stand = Stand(self)
        limit = stand.write(
            "test_limit.py",
            "import resource, sys\n"
            "if sys.platform == 'linux':\n"
            "    assert resource.getrlimit(resource.RLIMIT_DATA) == (4 * 1024**3,) * 2\n",
        )
        child = self.start()
        chosen = {"file": limit, "units": [["whole file", 20]], "limit": 20, "library": []}
        for _ in range(2):
            child.stdin.write(json.dumps({"paths": [stand.shop], "files": [chosen]}) + "\n")
            child.stdin.flush()
            self.assertEqual(json.loads(child.stdout.readline()), {"state": "survived"})
        child.stdin.close()
        self.assertEqual(child.wait(20), 0)

    def test_stopped_by_its_lane_it_ends_the_test_it_was_running(self) -> None:
        stand = Stand(self)
        seen = stand.folder / "pid"
        slow = stand.write(
            "test_slow.py",
            "import os, pathlib, time\n"
            f"pathlib.Path({str(seen)!r}).write_text(str(os.getpid()))\n"
            "time.sleep(30)\n",
        )
        child = self.start()
        chosen = {"file": slow, "units": [["whole file", 30]], "limit": 30, "library": []}
        child.stdin.write(json.dumps({"paths": [stand.shop], "files": [chosen]}) + "\n")
        child.stdin.flush()
        deadline = time.monotonic() + 20
        while not (seen.exists() and seen.read_text()) and time.monotonic() < deadline:
            time.sleep(0.02)
        pid = int(seen.read_text())
        child.send_signal(signal.SIGTERM)
        self.assertEqual(child.wait(20), 1)
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            listed = subprocess.run(
                ["ps", "-o", "stat=", "-p", str(pid)], capture_output=True, text=True
            )
            if listed.stdout.strip()[:1] in ("", "Z"):
                return
            time.sleep(0.02)
        os.kill(pid, signal.SIGKILL)
        self.fail("the test outlived its server")

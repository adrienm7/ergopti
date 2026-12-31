"""The command owner when its selector, census or streams misbehave."""

import selectors
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from stage_linux_network_runtime_mutation_support import PYTHON, STAGER, TOOL, Base

LATE = "Native packaging command deadline or cancellation refused."
SLEEPER = "import time; time.sleep(20)"


class EarlyEnd:
    """A selector reporting the capture complete before anything was read.

    The first look at its map is empty, so the owner leaves its main loop with
    the output still in the pipes. While silent, no wait reports readiness.
    """

    def __init__(self, on_end=lambda: None, silent_seconds=0):
        self.real = SELECTOR()
        self.ended, self.on_end = None, on_end
        self.silent_seconds, self.waits = silent_seconds, []

    def select(self, timeout):
        if self.ended is None:
            time.sleep(0.01)
            return []
        self.waits.append(timeout)
        if time.perf_counter() - self.ended < self.silent_seconds:
            time.sleep(timeout)
            return []
        return self.real.select(timeout)

    def get_map(self):
        if self.ended is None:
            self.ended = time.perf_counter()
            self.on_end()
            return {}
        return self.real.get_map()

    def __getattr__(self, name):
        return getattr(self.real, name)


SELECTOR = selectors.DefaultSelector


class Capture(Base):
    def run_code(self, code, selector, **options):
        with mock.patch.object(STAGER.selectors, "DefaultSelector", lambda: selector):
            return STAGER.run([PYTHON, "-c", code], **options)

    def clock(self):
        now = [100.0]
        self.patch("time", SimpleNamespace(monotonic=lambda: now[0], sleep=time.sleep))
        return now

    def test_output_left_in_the_pipes_is_still_collected(self):
        selector = EarlyEnd()
        self.assertEqual(self.run_code("print('kept', end='')", selector), "kept")

    def test_collecting_what_is_left_stays_within_the_deadline(self):
        started = time.perf_counter()
        selector = EarlyEnd(silent_seconds=6)
        self.refused(LATE, self.run_code, "print('kept')", selector, budget_seconds=2)
        self.assertLess(time.perf_counter() - started, 5)
        self.assertLessEqual(max(selector.waits), 0.5)

    def test_the_deadline_instant_itself_is_too_late(self):
        now = self.clock()
        selector = EarlyEnd(on_end=lambda: now.__setitem__(0, 105.0))
        self.refused(LATE, self.run_code, "print('kept')", selector, budget_seconds=5)

    def test_no_wait_runs_past_the_deadline(self):
        now = self.clock()
        selector = EarlyEnd(on_end=lambda: now.__setitem__(0, 104.99))
        self.run_code("print('kept')", selector, budget_seconds=5)
        self.assertAlmostEqual(selector.waits[0], 0.01)

    def test_a_wait_waking_for_nothing_cannot_hold_past_the_deadline(self):
        real = SELECTOR()
        woken = []

        class Spurious:
            def select(self, timeout):
                if not woken:
                    woken.append(1)
                    return [(key, selectors.EVENT_READ) for key in real.get_map().values()]
                return real.select(timeout)

            def __getattr__(self, name):
                return getattr(real, name)

        started = time.perf_counter()
        with self.assertRaises((OSError, STAGER.RuntimeRefused)):
            self.run_code(SLEEPER, Spurious(), budget_seconds=2)
        self.assertLess(time.perf_counter() - started, 10)

    def test_a_census_missing_the_running_leader_once_still_retires_it(self):
        census = STAGER.group_live_members
        missed = []

        def members(group):
            if group != STAGER.os.getpid() and len(missed) < 2:
                missed.append(group)
                return []
            return census(group)

        started = time.perf_counter()
        with mock.patch.object(STAGER, "group_live_members", members):
            self.refused(LATE, STAGER.run, [PYTHON, "-c", SLEEPER], budget_seconds=1)
        self.assertLess(time.perf_counter() - started, 10)

    def test_a_missing_stream_still_restores_the_signal_handlers(self):
        real = subprocess.Popen
        before = (signal.getsignal(signal.SIGINT), signal.getsignal(signal.SIGTERM))
        for name in ("stdout", "stderr"):

            def without(*arguments, **options):
                process = real(*arguments, **options)
                stream = getattr(process, name)
                self.addCleanup(stream.close)
                setattr(process, name, None)
                return process

            with self.subTest(stream=name), mock.patch.object(STAGER.subprocess, "Popen", without):
                with self.assertRaises(AttributeError):
                    STAGER.run([PYTHON, "-c", "pass"])
                self.assertEqual(
                    (signal.getsignal(signal.SIGINT), signal.getsignal(signal.SIGTERM)), before
                )


class Imports(unittest.TestCase):
    def test_the_repository_tools_win_over_a_package_of_the_same_name(self):
        with tempfile.TemporaryDirectory() as temporary:
            package = Path(temporary)
            # Spelled as the stager imports it, not as a repository path.
            for part in "tools.lib.host".split("."):
                package /= part
                package.mkdir()
                (package / "__init__.py").write_text("", encoding="utf-8")
            (package / "git_bash.py").write_text(
                "raise SystemExit('decoy imported')\n", encoding="utf-8"
            )
            code = (
                "import runpy, sys; sys.path.insert(0, sys.argv[1]); "
                "runpy.run_path(sys.argv[2], run_name='loaded')"
            )
            done = subprocess.run(
                [sys.executable, "-I", "-c", code, temporary, str(TOOL)],
                capture_output=True,
                text=True,
                timeout=60,
            )
        self.assertEqual(done.returncode, 0, done.stderr)


if __name__ == "__main__":
    unittest.main()

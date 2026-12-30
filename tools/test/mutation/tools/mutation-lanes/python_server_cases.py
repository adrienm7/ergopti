# tools/test/mutation/tools/mutation-lanes/python_server_cases.py

"""
==============================================================================
MODULE: Python Mutation Server, Its Parts
DESCRIPTION:
What one test run by python_server.py gives, how a test file is read and which
processes are ended. Every process signaled here was started here.
==============================================================================
"""

from __future__ import annotations

import os
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "mutation"))

import python_server as server  # noqa: E402


def scratch(case: unittest.TestCase) -> Path:
    """A folder of the test's own."""
    folder = tempfile.TemporaryDirectory()
    case.addCleanup(folder.cleanup)
    return Path(os.path.realpath(folder.name))


def running(pid: int) -> bool:
    """Whether a process runs; a zombie has ended."""
    listed = subprocess.run(["ps", "-o", "stat=", "-p", str(pid)], capture_output=True, text=True)
    return listed.stdout.strip()[:1] not in ("", "Z")


def gone(pid: int) -> bool:
    """Waits a moment for a process to end."""
    deadline = time.monotonic() + 5
    while running(pid) and time.monotonic() < deadline:
        time.sleep(0.02)
    return not running(pid)


def sample(body: str, name: str = "Sample") -> type:
    """A test case class holding the given methods."""
    space: dict = {"unittest": unittest}
    exec(f"class {name}(unittest.TestCase):\n{body}", space)
    return space[name]


class Outcomes(unittest.TestCase):
    def test_the_last_line_names_the_error_and_stays_short(self) -> None:
        self.assertEqual(server.last_line("one\ntwo\n\n"), "two")
        self.assertEqual(server.last_line("x" * 301), "x" * 300)

    def test_nested_suites_give_their_cases_in_order(self) -> None:
        kind = sample(" def test_a(self): pass\n def test_b(self): pass\n")
        first, second = kind("test_a"), kind("test_b")
        nested = unittest.TestSuite([unittest.TestSuite([first]), second])
        self.assertEqual(list(server.flatten(nested)), [first, second])

    def test_a_case_says_why_it_is_red(self) -> None:
        kind = sample(
            " def test_green(self): pass\n"
            " def test_fails(self): self.assertEqual(1, 2)\n"
            " def test_breaks(self): raise KeyError('k')\n"
            " @unittest.expectedFailure\n"
            " def test_passes(self): pass\n"
        )
        self.assertIsNone(server.run_case(kind("test_green")))
        self.assertEqual(server.run_case(kind("test_fails")), "AssertionError: 1 != 2")
        self.assertEqual(server.run_case(kind("test_breaks")), "KeyError: 'k'")
        self.assertEqual(server.run_case(kind("test_passes")), "unexpected success")

    def test_a_case_skipped_whole_is_told_from_a_skipped_part(self) -> None:
        kind = sample(
            " def test_whole(self): self.skipTest('not here')\n"
            " def test_part(self):\n"
            "  with self.subTest(1): self.skipTest('this one')\n"
        )
        with self.assertRaisesRegex(server.Skipped, "^not here$"):
            server.run_case(kind("test_whole"))
        self.assertIsNone(server.run_case(kind("test_part")))

    def test_a_script_runs_as_the_command_line_does(self) -> None:
        folder = scratch(self)
        script = folder / "test_s.py"
        for text, why in (
            ("if __name__ != '__main__': raise SystemExit(9)\n", None),
            ("raise SystemExit()\n", None),
            ("raise SystemExit(0)\n", None),
            ("raise SystemExit(3)\n", "exit 3"),
        ):
            script.write_text(text, encoding="utf-8")
            self.assertEqual(server.run_script(str(script)), why, text)


class Loading(unittest.TestCase):
    def setUp(self) -> None:
        self.folder = scratch(self)
        argv, path, modules = list(sys.argv), list(sys.path), set(sys.modules)

        def restore() -> None:
            sys.argv, sys.path[:] = argv, path
            for name in set(sys.modules) - modules:
                del sys.modules[name]

        self.addCleanup(restore)

    def load(self, name: str, text: str):
        file = self.folder / name
        file.write_text(text, encoding="utf-8")
        return file, server.load_units(str(file))

    def test_unittest_cases_are_listed_one_by_one(self) -> None:
        file, units = self.load(
            "test_loaded_cases.py",
            "import unittest\nclass A(unittest.TestCase):\n"
            "    def test_one(self): pass\n    def test_é(self): self.fail('é')\n",
        )
        names = [name for name, _ in units]
        self.assertEqual(names, ["test_loaded_cases.A.test_one", "test_loaded_cases.A.test_é"])
        self.assertIsNone(units[0][1]())
        self.assertEqual(units[1][1](), "AssertionError: é")
        self.assertEqual(sys.argv, [str(file)])
        self.assertEqual(sys.path[0], str(self.folder))
        self.assertIn("test_loaded_cases", sys.modules)

    def test_a_script_is_one_whole(self) -> None:
        for text in (
            "raise SystemExit(5)\n",
            "def test_x():\n    pass\nif __name__ == '__main__':\n    raise SystemExit(5)\n",
        ):
            _, units = self.load("test_whole.py", text)
            self.assertEqual([name for name, _ in units], ["whole file"])
            self.assertEqual(units[0][1](), "exit 5")

    def test_functions_nothing_calls_are_refused(self) -> None:
        with self.assertRaisesRegex(ValueError, "nothing runs its test functions"):
            self.load("test_none.py", "import os\ndef test_x():\n    pass\n")

    def test_a_node_or_bash_check_is_run_by_its_command(self) -> None:
        for name, text in (("check.sh", "exit 7\n"), ("check.cjs", "process.exit(7);\n")):
            _, units = self.load(name, text)
            self.assertEqual([unit for unit, _ in units], ["whole file"])
            pid = os.fork()
            if not pid:
                try:
                    units[0][1]()
                finally:
                    os._exit(1)
            self.assertEqual(os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1]), 7, name)

    def test_only_the_modules_of_the_interpreter_are_its_library(self) -> None:
        import json.decoder  # noqa: F401

        self.load("test_local_module.py", "import unittest\nclass A(unittest.TestCase): pass\n")
        found = server.library_modules()
        self.assertIn("json.decoder", found)
        self.assertNotIn("test_local_module", found)
        self.assertNotIn("sys", found)


# A process that starts one of its own, in a session of its own, and waits.
PARENT = """import os, subprocess, sys, time
child = subprocess.Popen(["sleep", "30"], start_new_session=True)
open(sys.argv[1], "w").write(str(child.pid))
time.sleep(30)
"""


class Processes(unittest.TestCase):
    def fork(self, body) -> int:
        pid = server.fork_session(body)
        self.addCleanup(self.reap, pid)
        return pid

    def reap(self, pid: int) -> None:
        try:
            os.killpg(pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        try:
            os.waitpid(pid, 0)
        except ChildProcessError:
            pass

    def status(self, pid: int) -> int:
        deadline = time.monotonic() + 20
        while time.monotonic() < deadline:
            ended, status = os.waitpid(pid, os.WNOHANG)
            if ended:
                return os.waitstatus_to_exitcode(status)
            time.sleep(0.01)
        self.fail("the fork never ended")

    def test_a_fork_leads_its_session_and_ends_with_what_its_body_did(self) -> None:
        folder = scratch(self)
        out = folder / "out"

        def body() -> None:
            own = os.getsid(0) == os.getpid()
            default = signal.getsignal(signal.SIGTERM) == signal.SIG_DFL
            sys.stdout = out.open("w")
            print(own, default, end="")

        before = signal.signal(signal.SIGTERM, lambda *_: None)
        self.addCleanup(signal.signal, signal.SIGTERM, before)
        self.assertEqual(self.status(self.fork(body)), 0)
        self.assertEqual(out.read_text(), "True True")

        def broken() -> None:
            sys.stderr = out.open("w", buffering=1)
            raise KeyError("in the fork")

        self.assertEqual(self.status(self.fork(broken)), 1)
        self.assertIn("in the fork", out.read_text())

    def test_a_signal_to_an_ended_process_is_no_fault(self) -> None:
        pid = self.fork(lambda: None)
        self.status(pid)
        server.send_signal(os.kill, pid, signal.SIGKILL)
        server.end_group(pid)
        with self.assertRaises(PermissionError):
            server.send_signal(self.refuse, 1, 0)

    @staticmethod
    def refuse(target: int, number: int) -> None:
        raise PermissionError(target, number)

    def family(self) -> tuple[int, int]:
        """A fork waiting on a process that left its group."""
        folder = scratch(self)
        file = folder / "pid"
        pid = self.fork(lambda: os.execv(sys.executable, [sys.executable, "-c", PARENT, str(file)]))
        deadline = time.monotonic() + 20
        while not (file.exists() and file.read_text()) and time.monotonic() < deadline:
            time.sleep(0.01)
        child = int(file.read_text())
        self.addCleanup(self.stop, child)
        return pid, child

    @staticmethod
    def stop(pid: int) -> None:
        if running(pid):
            os.kill(pid, signal.SIGKILL)

    def test_the_descendants_are_listed_and_not_the_root(self) -> None:
        pid, child = self.family()
        self.assertEqual(server.descendants(pid), [child])

    def test_a_list_of_processes_that_fails_is_told(self) -> None:
        folder = scratch(self)
        listing = folder / "ps"
        listing.write_text("#!/bin/sh\nexit 1\n", encoding="utf-8")
        listing.chmod(0o755)
        found_first = mock.patch.dict(os.environ, PATH=f"{folder}{os.pathsep}{os.environ['PATH']}")
        with found_first, self.assertRaises(subprocess.CalledProcessError):
            server.descendants(os.getpid())

    def test_a_process_that_keeps_starting_others_leaves_none_behind(self) -> None:
        root, child = 100, 101
        born, frozen, killed = [root, child], set(), set()
        listings = iter(range(10))

        def listed(_: int) -> list[int]:
            next(listings)
            found = born[1:]
            # The root and its child start one more each time they are left running.
            born.extend(
                len(born) + root + turn
                for turn, pid in enumerate((root, child))
                if pid not in frozen
            )
            return found

        def told(_, target: int, number: int) -> None:
            (frozen if number == signal.SIGSTOP else killed).add(target)

        with mock.patch.multiple(server, descendants=listed, send_signal=told):
            server.end_session(root)
        self.assertEqual(killed, set(born))

    def test_ending_a_session_ends_what_left_its_group_too(self) -> None:
        pid, child = self.family()
        server.end_session(pid)
        self.assertEqual(self.status(pid), -signal.SIGKILL)
        self.assertTrue(gone(child))

    def test_what_an_ended_fork_left_in_its_group_is_killed(self) -> None:
        folder = scratch(self)
        file = folder / "pid"

        def body() -> None:
            file.write_text(str(os.spawnlp(os.P_NOWAIT, "sleep", "sleep", "30")))

        pid = self.fork(body)
        self.status(pid)
        left = int(file.read_text())
        self.addCleanup(self.stop, left)
        self.assertTrue(running(left))
        server.end_group(pid)
        self.assertTrue(gone(left))

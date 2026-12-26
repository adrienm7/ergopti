"""The AppImage network runtime stager: parsers, custody, closure and admission."""

import io
import os
import subprocess
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from stage_linux_network_runtime_mutation_support import PYTHON, STAGER, Base, stat_line


class Process(Base):
    REFUSAL = "Native process observation refused."

    def test_stat_line(self):
        self.assertEqual(
            STAGER.parse_process_fact(7, stat_line()),
            {"state": "S", "parent": 2, "group": 3, "session": 4, "birth": 99},
        )
        self.assertEqual(STAGER.parse_process_fact(7, stat_line(parent=0))["parent"], 0)
        self.assertEqual(STAGER.parse_process_fact(7, stat_line(parent=10))["parent"], 10)

    def test_malformed_stat_lines(self):
        for raw in (
            b"7 (a S 2",
            stat_line(pid=8),
            stat_line().rsplit(b" ", 1)[0],
            stat_line(state="SS"),
            stat_line(state="1"),
            stat_line(parent="02"),
            stat_line(parent="-1"),
            stat_line(group="x"),
        ):
            with self.subTest(raw=raw):
                self.refused(self.REFUSAL, STAGER.parse_process_fact, 7, raw)

    def test_own_fact_and_census(self):
        fact = STAGER.process_fact(os.getpid())
        self.assertEqual(fact["parent"], os.getppid())
        self.assertEqual(fact["group"], os.getpgrp())
        self.assertEqual(fact["session"], os.getsid(0))
        self.assertEqual(STAGER.current_proc_owner()["birth"], fact["birth"])
        child = subprocess.Popen(
            [PYTHON, "-c", "import sys; sys.stdin.read()"], stdin=subprocess.PIPE
        )
        try:
            self.assertIn(child.pid, STAGER.direct_children())
            self.assertNotIn(os.getpid(), STAGER.direct_children())
        finally:
            child.communicate()

    def status_file(self, status):
        real = Path.open

        def opening(path, *arguments, **options):
            if str(path) == "/proc/self/status":
                return io.BytesIO(status)
            return real(path, *arguments, **options)

        return mock.patch.object(Path, "open", opening)

    def test_pid_view_must_be_unambiguous(self):
        reason = "Native process census PID view unavailable."
        own = f"NSpid:\t{os.getpid()}\n".encode()
        with self.status_file(own + b"x" * (65536 - len(own))):
            STAGER.current_proc_owner()
        for status in (
            own + b"x" * (65537 - len(own)),
            b"Name: x\n",
            own + own,
            f"NSpid:\t1\t{os.getpid()}\n".encode(),
            b"NSpid:\t1\n",
        ):
            with self.status_file(status):
                self.refused(reason, STAGER.current_proc_owner)

    def census(self, entries, facts, births=(5, 5)):
        entries = [Path("/proc") / str(e) for e in entries]
        ticks = iter(births)

        def fact(pid):
            value = facts[pid]
            if isinstance(value, BaseException):
                raise value
            return value

        with (
            mock.patch.object(Path, "iterdir", lambda path: iter(entries)),
            mock.patch.object(STAGER, "process_fact", fact),
            mock.patch.object(STAGER, "current_proc_owner", lambda: {"birth": next(ticks)}),
        ):
            return STAGER.process_census()

    def test_census_rules(self):
        owner = os.getpid()
        mine = {"birth": 5}
        self.assertEqual(
            self.census(["self", owner, 3], {owner: mine, 3: FileNotFoundError()}),
            {owner: mine},
        )
        schema = "Native process census schema refused."
        self.refused(schema, self.census, [owner, "0"], {owner: mine})
        self.refused(schema, self.census, [owner, "01"], {owner: mine, 1: mine})
        self.refused(schema, self.census, [owner, owner], {owner: mine})
        self.refused(
            "Native process census unavailable.",
            self.census,
            [owner],
            {owner: PermissionError()},
        )
        gone = "Native process census owner unavailable."
        self.refused(gone, self.census, [], {})
        for births in ((4, 5), (5, 6)):
            self.refused(gone, self.census, [owner], {owner: mine}, births)

    def test_group_members_are_live_and_of_both_group_and_session(self):
        def fact(group, session, state="S"):
            return {"group": group, "session": session, "state": state}

        self.patch(
            "process_census",
            lambda: {
                1: fact(9, 9),
                2: fact(9, 8),
                3: fact(8, 9),
                4: fact(9, 9, "Z"),
                5: fact(9, 9, "X"),
                6: fact(9, 9, "x"),
                7: fact(9, 9, "R"),
            },
        )
        self.assertEqual(STAGER.group_live_members(9), [1, 7])

    def test_child_observation_does_not_reap(self):
        child = subprocess.Popen(
            [PYTHON, "-c", "import sys; sys.stdin.read()"], stdin=subprocess.PIPE
        )
        self.assertIsNone(STAGER.observe_child(child.pid))
        child.stdin.close()
        os.waitid(os.P_PID, child.pid, os.WEXITED | os.WNOWAIT)
        self.assertEqual(STAGER.observe_child(child.pid).si_pid, child.pid)
        self.assertEqual(STAGER.observe_child(child.pid).si_status, 0)
        self.assertEqual(child.wait(), 0)
        for result in (
            SimpleNamespace(si_pid=1, si_code=os.CLD_EXITED),
            SimpleNamespace(si_pid=5, si_code=os.CLD_STOPPED),
        ):
            with mock.patch.object(STAGER.os, "waitid", return_value=result):
                self.refused("Native child terminal observation refused.", STAGER.observe_child, 5)
        for code in (os.CLD_KILLED, os.CLD_DUMPED):
            result = SimpleNamespace(si_pid=5, si_code=code)
            with mock.patch.object(STAGER.os, "waitid", return_value=result):
                self.assertIs(STAGER.observe_child(5), result)

    def test_subreaper_reads_and_sets(self):
        original = STAGER.subreaper()
        self.addCleanup(STAGER.subreaper, original)
        self.assertEqual(STAGER.subreaper(True), original)
        self.assertEqual(STAGER.subreaper(), 1)
        self.assertEqual(STAGER.subreaper(False), 1)
        self.assertEqual(STAGER.subreaper(), 0)

    def test_subreaper_refusals(self):
        for failing in (37, 36):
            native = lambda option, *a, failing=failing: -1 if option == failing else 0
            fake = SimpleNamespace(prctl=mock.Mock(side_effect=native))
            with mock.patch.object(STAGER.ctypes, "CDLL", return_value=fake):
                self.refused("Native child ownership unavailable.", STAGER.subreaper, True)

    def test_command_labels(self):
        for arguments, label in (
            (["/usr/bin/curl", "--x"], "curl"),
            (["bash", "-c", "script", "/a/owned-step", "x"], "owned-step"),
            (["/bin/bash", "-c", "script"], "bash"),
            (["bash", "-e", "script", "name"], "bash"),
            (["/usr/bin/python3", "/a/tool.py", "x"], "tool.py"),
            (["python3"], "python3"),
            (["/a/bad name"], "unnamed"),
            (["x" * 65], "unnamed"),
            (["x" * 64], "x" * 64),
        ):
            self.assertEqual(STAGER.command_label(arguments), label, arguments)

    def test_refusal_lines(self):
        line = STAGER.refusal_line("Tray library absent.")
        self.assertEqual(line, "Native network packaging refused: Tray library absent.")
        self.assertTrue(STAGER.REFUSAL_LINE.fullmatch(line))
        self.assertIsNone(STAGER.REFUSAL_LINE.fullmatch(line + " /home/x"))


class Directories(Base):
    DESTINATION = "Native packaging destination refused."

    def test_regular_source(self):
        target = self.file("a")
        link = self.tmp / "l"
        link.symlink_to(target)
        self.assertEqual(STAGER.regular_source(str(link)), target)
        self.refused("Native packaging source refused.", STAGER.regular_source, self.tmp)

    def test_create_and_refuse(self):
        made = self.tmp / "a/b"
        self.assertEqual(STAGER.destination_directory(made), made)
        self.assertEqual(made.stat().st_mode & 0o700, 0o700)
        STAGER.destination_directory(made)
        self.refused(self.DESTINATION, STAGER.directory_fd, "relative", create=True)
        self.refused(self.DESTINATION, STAGER.directory_fd, self.tmp / "a/..", create=True)
        (self.tmp / "l").symlink_to(made)
        acquisition = "Native packaging directory acquisition refused."
        self.refused(acquisition, STAGER.directory_fd, self.tmp / "l", create=False)
        self.refused(acquisition, STAGER.directory_fd, self.tmp / "none", create=False)

    def test_descriptor_is_the_directory(self):
        descriptor = STAGER.directory_fd(self.tmp, create=False)
        self.addCleanup(os.close, descriptor)
        self.assertEqual(os.fstat(descriptor).st_ino, self.tmp.stat().st_ino)

    def test_no_descriptor_leaks(self):
        before = len(os.listdir("/proc/self/fd"))
        os.close(STAGER.directory_fd(self.tmp, create=False))
        with self.assertRaises(STAGER.RuntimeRefused):
            STAGER.directory_fd(self.tmp / "none", create=False)
        self.assertEqual(len(os.listdir("/proc/self/fd")), before)

    def test_owned_root(self):
        root = self.tmp / "app"
        root.mkdir()
        before = len(os.listdir("/proc/self/fd"))
        with STAGER.owned_root(str(root)) as yielded:
            self.assertEqual(yielded, root)
            self.assertEqual(STAGER.destination_directory(root / "usr/x"), root / "usr/x")
            self.assertEqual(
                os.stat(STAGER.inspection_prefix()).st_ino, (root / "usr").stat().st_ino
            )
            self.assertRegex(str(STAGER.inspection_prefix()), r"^/proc/self/fd/\d+/usr$")
            self.refused(
                "Native packaging destination outside owned root.",
                STAGER.destination_directory,
                self.tmp / "other",
            )
            self.refused("Duplicate native package root ownership.", self.enter, root)
        self.assertIsNone(STAGER._DESTINATION_ROOT)
        self.assertEqual(len(os.listdir("/proc/self/fd")), before)
        self.refused("Owned native package root unavailable.", STAGER.root_current)

    def enter(self, root):
        with STAGER.owned_root(root):
            pass

    def test_replaced_root_is_refused(self):
        root = self.tmp / "app"
        root.mkdir()
        with self.assertRaises(STAGER.RuntimeRefused) as caught, STAGER.owned_root(root):
            root.rename(self.tmp / "old")
            root.mkdir()
        self.assertEqual(str(caught.exception), "Owned native package root changed.")
        self.assertIsNone(STAGER._DESTINATION_ROOT)

    def test_body_errors_pass_through(self):
        with self.assertRaisesRegex(ValueError, "^body$"), STAGER.owned_root(self.tmp):
            raise ValueError("body")
        self.assertIsNone(STAGER._DESTINATION_ROOT)


if __name__ == "__main__":
    unittest.main()

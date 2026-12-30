# tools/test/linux_managed_http_phase_test.py
"""How a phase of the native Linux tests is started, stopped and declared over.

The network and update tests run real servers and real downloads. Their phase
publishes « closed » once no process is left, and only then: a server that outlives
it, a stop that is lost or a receipt written twice would let a red test pass, or
leave programs running on the computer. The commands below run for real; the
answers a kernel seldom gives come from a double of the process owner.
"""

import contextlib
import hashlib
import importlib.util
import io
import json
import os
import signal
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

TOOLS = Path(__file__).resolve().parents[1]
TOOL = TOOLS / "test/run-linux-managed-http-phase.py"
OWNER = TOOLS / "build/stage-linux-network-runtime.py"


def load(name, path):
    """Load a script whose name is no module name."""
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


tool = load("managed_http_phase", TOOL)

DOUBLE = "import sys\nglobals().update(vars(sys.modules['phase_owner_double']))\n"


class Refused(RuntimeError):
    """What the owner of processes raises when the kernel's answer is refused."""


def sha(data):
    """The digest a phase holds its inputs to."""
    return hashlib.sha256(data).hexdigest()


class Folder(unittest.TestCase):
    """A private folder, and the signals and globals of this process given back."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.work = Path(folder.name).resolve()
        self.receipt = self.work / "receipt"
        self.receipt.mkdir(mode=0o700)
        for name in (signal.SIGTERM, signal.SIGINT):
            self.addCleanup(signal.signal, name, signal.getsignal(name))
        for owner, name in ((sys, "argv"), (sys, "path")):
            self.addCleanup(setattr, owner, name, list(getattr(owner, name)))
        self.addCleanup(sys.modules.__setitem__, "__main__", sys.modules["__main__"])
        self.addCleanup(tool.retained_protocols.clear)

    def receipts(self):
        """The states published, each with its status and whether it was stopped."""
        found = {}
        for path in self.receipt.iterdir():
            value = json.loads(path.read_text(encoding="ascii"))
            self.assertEqual((value["schema"], path.stem), (1, value["state"]))
            found[value["state"]] = (value["status"], value["cancelled"])
        return found


class RealCommands(Folder):
    """Commands run for real, by the owner the native tests use."""

    def run_phase(self, *arguments, budget="20", act=None):
        """Run the launcher as its Node owner does."""
        process = subprocess.Popen(
            [
                *(sys.executable, "-B", str(TOOL), "--owner", str(OWNER)),
                *("--owner-sha256", sha(OWNER.read_bytes()), "--kind", "command"),
                *("--receipt", str(self.receipt), "--budget", budget, "--", *arguments),
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        if act:
            act(process)
        output, errors = process.communicate(timeout=60)
        return process.returncode, output, errors

    def test_a_command_ends_the_phase_with_its_own_verdict(self):
        self.assertEqual(self.run_phase("/bin/sh", "-c", "echo said"), (0, b"said\n", b""))
        self.assertEqual(self.receipts(), {"started": (None, False), "closed": (0, False)})

    def test_a_command_that_fails_or_dies_is_a_failed_phase(self):
        for script in ("exit 3", "kill -9 $$"):
            with self.subTest(script=script):
                self.assertEqual(self.run_phase("/bin/sh", "-c", script)[0], 1)
                self.assertEqual(self.receipts()["closed"], (1, False))
            for path in self.receipt.iterdir():
                path.unlink()

    def pids(self, *names):
        """The processes that wrote their number in these files, once all did."""
        end = time.monotonic() + 20
        while time.monotonic() < end:
            with contextlib.suppress(FileNotFoundError, ValueError):
                return [int((self.work / name).read_text()) for name in names]
            time.sleep(0.02)
        raise AssertionError("the processes never started")

    def assert_gone(self, pids):
        """None of these processes is left, not even unread by its parent."""
        for pid in pids:
            with self.assertRaises(ProcessLookupError):
                os.kill(pid, 0)

    def test_what_the_command_left_running_is_ended_and_fails_the_phase(self):
        # One stays in the group of the command, the other leaves it.
        script = (
            f"sleep 60 & echo $! > {self.work}/group; "
            f"setsid sh -c 'echo $$ > {self.work}/away; exec sleep 60' & "
            f"while [ ! -s {self.work}/away ]; do sleep 0.02; done"
        )
        code, _, errors = self.run_phase("/bin/sh", "-c", script)
        self.assertEqual((code, errors), (1, b""))
        self.assertEqual(self.receipts()["closed"], (1, False))
        self.assert_gone(self.pids("group", "away"))

    def test_past_its_budget_the_command_is_ended(self):
        script = f"echo $$ > {self.work}/own; exec sleep 60"
        start = time.monotonic()
        self.assertEqual(self.run_phase("/bin/sh", "-c", script, budget="0.5")[0], 1)
        self.assertLess(time.monotonic() - start, 20)
        self.assertEqual(self.receipts()["closed"], (1, False))
        self.assert_gone(self.pids("own"))

    def test_a_stop_ends_the_command_and_is_said(self):
        for name in (signal.SIGTERM, signal.SIGINT):
            script = f"echo $$ > {self.work}/own; exec sleep 60"

            def stop(process, _signal=name):
                self.stopped = self.pids("own")
                process.send_signal(_signal)

            with self.subTest(signal=name):
                self.assertEqual(self.run_phase("/bin/sh", "-c", script, act=stop)[0], 1)
                self.assertEqual(self.receipts()["closed"], (1, True))
                self.assert_gone(self.stopped)
            for path in (*self.receipt.iterdir(), self.work / "own"):
                path.unlink()

    def test_a_command_that_does_not_exist_is_a_failed_phase(self):
        self.assertEqual(self.run_phase("/nowhere/tool"), (1, b"", b""))
        self.assertEqual(self.receipts()["closed"], (1, False))


class Kernel:
    """A double of the process owner: one leader, and the children it adopts."""

    LEADER = 4242

    def __init__(self, **changes):
        self.calls = []
        self.children = []
        self.ends = 1
        self.code, self.status = os.CLD_EXITED, 0
        self.live = {}
        self.fact = {"birth": 7, "group": self.LEADER, "session": self.LEADER}
        self.children_before = []
        self.started = False
        self.reaped = []
        self.__dict__.update(changes)
        self.RuntimeRefused = Refused

    def direct_children(self):
        if not self.started:
            return list(self.children_before)
        return [pid for pid in (self.LEADER, *self.children) if pid not in self.reaped]

    def group_live_members(self, group):
        self.calls.append(("group", group))
        return list(self.live.get(group, []))

    def subreaper(self, enabled=None):
        self.calls.append(("subreaper", enabled))
        return 5

    def process_fact(self, pid):
        self.calls.append(("fact", pid))
        return dict(self.fact)

    def observe_child(self, pid):
        self.ends -= 1
        if pid == self.LEADER and self.ends >= 0:
            return None
        return SimpleNamespace(si_code=self.code, si_status=self.status)


class Commands(Folder):
    """The one command of a phase, watched through a double of the kernel."""

    def run_command(self, kernel, seconds=30, cancelled=lambda: False, wait=None):
        """Run command() with every system call answered by the double."""
        self.killed = []
        clock = {"now": 100.0}

        def popen(arguments, start_new_session):
            self.assertEqual((arguments, start_new_session), (["tool"], True))
            kernel.started = True
            return SimpleNamespace(pid=kernel.LEADER, returncode=None)

        def waitpid(pid, options):
            self.assertEqual(options, 0)
            kernel.reaped.append(pid)
            return pid, 0

        def sleep(duration):
            clock["now"] += duration
            if clock["now"] > 200:
                raise AssertionError("the phase waits for ever")

        def end(pid, name):
            self.killed.append((pid, name))
            kernel.live.pop(pid, None)
            kernel.ends = 0

        with (
            mock.patch.object(tool.subprocess, "Popen", popen),
            mock.patch.object(tool.os, "waitpid", wait or waitpid),
            mock.patch.object(tool.os, "kill", end),
            mock.patch.object(tool.os, "killpg", end),
            mock.patch.object(
                tool, "time", SimpleNamespace(monotonic=lambda: clock["now"], sleep=sleep)
            ),
        ):
            return tool.command(kernel, ["tool"], seconds, cancelled)

    def test_the_verdict_is_the_one_the_kernel_keeps(self):
        for code, status, wanted in (
            (os.CLD_EXITED, 0, 0),
            (os.CLD_EXITED, 3, 3),
            (os.CLD_KILLED, 9, -9),
            (os.CLD_DUMPED, 11, -11),
        ):
            kernel = Kernel(code=code, status=status, ends=3)
            with self.subTest(status=status):
                self.assertEqual(self.run_command(kernel), wanted)
                self.assertEqual((self.killed, kernel.reaped), ([], [kernel.LEADER]))
        # The adoption of lost children is taken first and given back last.
        reapers = [call for call in kernel.calls if call[0] == "subreaper"]
        self.assertEqual(reapers, [("subreaper", True), ("subreaper", 5)])
        self.assertEqual(kernel.calls[0], ("group", os.getpid()))
        self.assertEqual(kernel.calls[-1], ("subreaper", 5))

    def test_a_phase_with_a_child_already_starts_nothing(self):
        kernel = Kernel(children_before=[9])
        self.assertEqual(self.run_command(kernel), 1)
        self.assertFalse(kernel.started)
        self.assertNotIn(("subreaper", True), kernel.calls)

    def test_a_phase_already_stopped_or_late_starts_nothing(self):
        for changes in ({"cancelled": lambda: True}, {"seconds": 0}):
            kernel = Kernel()
            with self.subTest(changes=list(changes)):
                self.assertEqual(self.run_command(kernel, **changes), 1)
                self.assertFalse(kernel.started)
                self.assertEqual(kernel.calls[-1], ("subreaper", 5))

    def test_a_leader_that_is_no_longer_ours_is_never_trusted(self):
        for name in ("birth", "group", "session"):
            kernel = Kernel(ends=5)
            facts = iter([dict(kernel.fact), {**kernel.fact, name: 99}])
            kernel.process_fact = lambda _pid, _f=facts, _k=kernel: next(_f, dict(_k.fact))
            with self.subTest(name=name):
                self.assertEqual(self.run_command(kernel), 1)
                self.assertEqual(kernel.reaped, [kernel.LEADER])

    def test_what_is_left_of_the_group_is_ended_before_the_leader_is_read(self):
        kernel = Kernel(live={Kernel.LEADER: [Kernel.LEADER + 1]})
        self.assertEqual(self.run_command(kernel), 1, "a phase that needed help failed")
        self.assertEqual(self.killed, [(kernel.LEADER, signal.SIGKILL)])
        self.assertEqual(kernel.reaped, [kernel.LEADER])

    def test_an_adopted_child_is_ended_then_read(self):
        kernel = Kernel(children=[77])
        asked = {"left": 1}
        real = kernel.observe_child

        def observe(pid):
            if pid != 77:
                return real(pid)
            asked["left"] -= 1
            return None if asked["left"] >= 0 else SimpleNamespace(si_code=1, si_status=0)

        kernel.observe_child = observe
        self.assertEqual(self.run_command(kernel), 1)
        self.assertEqual(self.killed, [(77, signal.SIGKILL)])
        self.assertEqual(kernel.reaped, [77, kernel.LEADER])

    def test_an_adopted_child_that_ended_by_itself_changes_no_verdict(self):
        kernel = Kernel(children=[77])
        self.assertEqual(self.run_command(kernel), 0)
        self.assertEqual((self.killed, kernel.reaped), ([], [77, kernel.LEADER]))

    def test_a_refusal_of_the_kernel_is_waited_for_and_never_forgotten(self):
        for error in (Refused("census"), OSError("busy"), RuntimeError("other")):
            kernel = Kernel()
            real, state = kernel.group_live_members, {"left": 1}

            def members(group, _error=error, _state=state, _real=real, _kernel=kernel):
                if group == _kernel.LEADER and _state["left"]:
                    _state["left"] -= 1
                    raise _error
                return _real(group)

            kernel.group_live_members = members
            with self.subTest(error=error):
                self.assertEqual(self.run_command(kernel), 1)
                self.assertEqual(kernel.reaped, [kernel.LEADER])
                self.assertEqual(kernel.calls[-1], ("subreaper", 5))

    def test_a_child_read_as_another_is_a_refusal(self):
        kernel = Kernel()
        answers = iter([(1, 0)])

        def wait(pid, _options):
            answer = next(answers, (pid, 0))
            if answer[0] == pid:
                kernel.reaped.append(pid)
            return answer

        self.assertEqual(self.run_command(kernel, wait=wait), 1)
        self.assertEqual(kernel.reaped, [kernel.LEADER])

    def test_a_leader_the_kernel_no_longer_lists_is_a_refusal(self):
        kernel = Kernel()
        real, state = kernel.direct_children, {"lost": 1}

        def children():
            if kernel.started and state["lost"]:
                state["lost"] -= 1
                return []
            return real()

        kernel.direct_children = children
        self.assertEqual(self.run_command(kernel), 1)
        self.assertEqual(kernel.reaped, [kernel.LEADER])

    def test_a_stop_that_comes_at_the_very_end_is_a_failure(self):
        kernel = Kernel()
        self.assertEqual(self.run_command(kernel, cancelled=lambda: bool(kernel.reaped)), 1)


class Inputs(Folder):
    """What a phase reads and writes: exact files, through descriptors it closes."""

    def protocol(self):
        """A protocol over the receipt folder."""
        return tool.Protocol(self.receipt, "command")

    def test_a_source_is_read_whole_and_held_to_its_digest(self):
        path = self.work / "source"
        for data in (b"", b"x" * 70000, b"y" * 1048576):
            path.write_bytes(data)
            protocol = self.protocol()
            self.assertEqual(tool.source(path, sha(data), protocol), data)
            self.assertEqual([one["state"] for one in protocol.files], ["closed"])
            self.assertFalse(protocol.debt)

    def test_a_source_of_another_kind_size_or_content_is_refused(self):
        path = self.work / "source"
        path.write_bytes(b"x" * 1048577)
        link = self.work / "link"
        link.symlink_to(path)
        for place, digest, sentence in (
            (path, sha(path.read_bytes()), "Phase source admission refused"),
            (self.work, sha(b""), "Phase source admission refused"),
        ):
            protocol = self.protocol()
            with self.assertRaises(RuntimeError) as refusal:
                tool.source(place, digest, protocol)
            self.assertEqual(str(refusal.exception), sentence)
            self.assertEqual(protocol.files[0]["state"], "closed")
            with self.assertRaises(OSError):
                os.fstat(protocol.files[0]["fd"])
        with self.assertRaises(OSError):
            tool.source(link, sha(path.read_bytes()), self.protocol())
        path.write_bytes(b"x")
        with self.assertRaises(RuntimeError) as refusal:
            tool.source(path, sha(b"y"), self.protocol())
        self.assertEqual(str(refusal.exception), "Phase source identity refused")

    def test_a_source_that_grows_as_it_is_read_is_refused(self):
        path = self.work / "source"
        path.write_bytes(b"x")
        blocks = iter([b"x", b"more"])
        with mock.patch.object(tool.os, "read", lambda *_: next(blocks, b"")):
            with self.assertRaises(RuntimeError) as refusal:
                tool.source(path, sha(b"xmore"), self.protocol())
        self.assertEqual(str(refusal.exception), "Phase source identity refused")

    def closing(self, fails):
        """Make the closing of a descriptor fail, once it is closed for real."""
        real = os.close

        def close(descriptor):
            real(descriptor)
            if fails:
                raise OSError("close")

        return mock.patch.object(tool.os, "close", close)

    def test_a_descriptor_that_may_still_be_open_is_a_debt(self):
        path = self.work / "source"
        path.write_bytes(b"x")
        protocol = self.protocol()
        with self.closing(True), self.assertRaises(OSError):
            tool.source(path, sha(b"x"), protocol)
        self.assertEqual((protocol.debt, protocol.files[0]["state"]), (True, "uncertain-close"))
        # The first refusal is the one told.
        protocol = self.protocol()
        with self.closing(True), self.assertRaises(RuntimeError) as refusal:
            tool.source(path, sha(b"y"), protocol)
        self.assertEqual(str(refusal.exception), "Phase source identity refused")
        self.assertTrue(protocol.debt)
        protocol = self.protocol()
        with self.closing(True):
            protocol.publish("started", None, False)
        self.assertEqual((protocol.debt, protocol.files[0]["state"]), (True, "uncertain-close"))

    def test_receipts_go_to_a_folder_of_ours_alone(self):
        for mode in (0o750, 0o701):
            self.receipt.chmod(mode)
            with self.assertRaises(RuntimeError) as refusal:
                self.protocol()
            self.assertEqual(str(refusal.exception), "Private phase receipt directory refused")
        self.receipt.chmod(0o700)
        link = self.work / "link"
        link.symlink_to(self.receipt)
        plain = self.work / "plain"
        plain.touch(mode=0o700)
        plain.chmod(0o700)
        for place in (link, plain):
            with self.assertRaises(RuntimeError):
                tool.Protocol(place, "command")
        with mock.patch.object(tool.os, "geteuid", lambda: os.getuid() + 1):
            with self.assertRaises(RuntimeError):
                self.protocol()
        self.assertEqual(tool.retained_protocols, [])
        kept = self.protocol()
        self.assertEqual(tool.retained_protocols, [kept])

    def test_a_receipt_is_written_once_and_whole(self):
        protocol = self.protocol()
        protocol.publish("started", None, False)
        path = self.receipt / "started.json"
        value = {
            "schema": 1,
            "phase": "command",
            "pid": os.getpid(),
            "state": "started",
            "status": None,
            "cancelled": False,
        }
        self.assertEqual(path.read_text(), json.dumps(value, sort_keys=True) + "\n")
        self.assertEqual(path.stat().st_mode & 0o7777, 0o600)
        self.assertEqual(
            ([one["state"] for one in protocol.files], protocol.debt), (["closed"], False)
        )
        with self.assertRaises(FileExistsError):
            protocol.publish("started", 0, False)
        self.assertEqual(json.loads(path.read_text())["status"], None)
        (self.receipt / "closed.json").symlink_to(self.work / "elsewhere")
        with self.assertRaises(FileExistsError):
            protocol.publish("closed", 0, False)
        self.assertFalse((self.work / "elsewhere").exists())

    def test_a_diagnostic_belongs_to_a_failure(self):
        protocol = self.protocol()
        protocol.publish("diagnostic", 1, True, {"exception": "ValueError", "frames": []})
        value = json.loads((self.receipt / "diagnostic.json").read_text())
        self.assertEqual(value["primary"], {"exception": "ValueError", "frames": []})
        for state, status in (("closed", 1), ("other", 0)):
            protocol = self.protocol()
            with self.assertRaises(RuntimeError) as refusal:
                protocol.publish(state, status, False, {})
            self.assertEqual(str(refusal.exception), "Private diagnostic state refused")
            self.assertEqual((protocol.debt, protocol.files[0]["state"]), (True, "closed"))
        (self.receipt / "diagnostic.json").unlink()
        with self.assertRaises(RuntimeError):
            self.protocol().publish("diagnostic", 0, False, {})

    def altered(self, name, **changes):
        """A reading of a file whose facts are changed."""
        real = getattr(os, name)
        fields = ("st_mode", "st_uid", "st_nlink", "st_dev", "st_ino", "st_size")

        def read(*arguments, **options):
            fact = real(*arguments, **options)
            values = {key: getattr(fact, key) for key in fields}
            return SimpleNamespace(**{**values, **changes})

        return mock.patch.object(tool.os, name, read)

    def test_a_receipt_that_is_not_ours_alone_is_a_debt(self):
        stranger = os.geteuid() + 1
        fact = self.receipt.stat()
        cases = [
            ("fstat", change, "Private phase receipt admission refused")
            for change in (
                {"st_mode": 0o010600},
                {"st_mode": 0o100640},
                {"st_uid": stranger},
                {"st_nlink": 2},
            )
        ] + [
            ("stat", change, "Private phase receipt identity changed")
            for change in (
                {"st_mode": 0o100640},
                {"st_uid": stranger},
                {"st_nlink": 2},
                {"st_dev": fact.st_dev + 1},
                {"st_ino": 1},
            )
        ]
        for name, change, sentence in cases:
            protocol = self.protocol()
            with (
                self.subTest(name=name, change=change),
                self.altered(name, **change),
                self.assertRaises(RuntimeError) as refusal,
            ):
                protocol.publish("started", None, False)
            self.assertEqual(str(refusal.exception), sentence)
            self.assertEqual((protocol.debt, protocol.files[0]["state"]), (True, "closed"))
            (self.receipt / "started.json").unlink()

    def test_a_receipt_written_by_half_or_too_long_is_a_debt(self):
        protocol = self.protocol()
        with mock.patch.object(tool.os, "write", lambda _fd, data: len(data) - 1):
            with self.assertRaises(RuntimeError) as refusal:
                protocol.publish("started", None, False)
        self.assertEqual(str(refusal.exception), "Private phase receipt publication refused")
        self.assertTrue(protocol.debt)
        for extra, fits in ((0, True), (1, False)):
            for path in self.receipt.iterdir():
                path.unlink()
            protocol = self.protocol()
            empty = {**json.loads(self.first_receipt(protocol)), "primary": ""}
            size = len(json.dumps(empty, sort_keys=True)) + 1
            text = "x" * (1024 - size + extra)
            if fits:
                protocol.publish("diagnostic", 1, False, text)
                self.assertEqual((self.receipt / "diagnostic.json").stat().st_size, 1024)
            else:
                with self.assertRaises(RuntimeError):
                    protocol.publish("diagnostic", 1, False, text)

    def first_receipt(self, protocol):
        """The text of a diagnostic without its cause, to measure it."""
        value = {
            "schema": 1,
            "phase": protocol.kind,
            "pid": os.getpid(),
            "state": "diagnostic",
            "status": 1,
            "cancelled": False,
        }
        return json.dumps(value)

    def test_the_cause_told_is_a_kind_and_places_never_words(self):
        def fail(error, depth):
            if depth:
                return fail(error, depth - 1)
            raise error

        for error, kind in (
            (ValueError("a private word"), "ValueError"),
            (KeyboardInterrupt(), "KeyboardInterrupt"),
            (UnicodeDecodeError("utf-8", b"x", 0, 1, "private"), "OtherException"),
            (type("Private", (Exception,), {})(), "OtherException"),
        ):
            try:
                fail(error, 9)
            except BaseException as caught:
                told = tool.private_primary(caught)
            self.assertEqual(told["exception"], kind)
            self.assertEqual(len(told["frames"]), 6, "the last places are the useful ones")
            self.assertEqual({one["file"] for one in told["frames"]}, {Path(__file__).name})
            self.assertTrue(all(one["line"] > 1 for one in told["frames"]))
            self.assertNotIn("private", json.dumps(told))
        kinds = (RuntimeError, AssertionError, ValueError, TypeError, KeyError, OSError)
        more = (FileNotFoundError, PermissionError, ImportError, ModuleNotFoundError, SyntaxError)
        for kind in (*kinds, *more, UnicodeError, KeyboardInterrupt, SystemExit):
            self.assertEqual(
                tool.private_primary(kind()), {"exception": kind.__name__, "frames": []}
            )

    def test_a_place_that_could_say_something_private_is_not_told(self):
        for name, wanted in (
            ("/private/me/tool-1.py", "tool-1.py"),
            ("/private/me/my file.py", "unavailable"),
            ("/x/" + "a" * 80, "a" * 80),
            ("/x/" + "a" * 81, "unavailable"),
            ("", "unavailable"),
        ):
            try:
                exec(compile("raise ValueError", name, "exec"), {})
            except ValueError as error:
                frames = tool.private_primary(error)["frames"]
            self.assertEqual(frames[-1], {"file": wanted, "line": 1})
        for line, told in ((0, 0), (1, 1), (2147483647, 2147483647), (2147483648, 0), (-1, 0)):
            code = SimpleNamespace(co_filename="a.py")
            trace = SimpleNamespace(
                tb_frame=SimpleNamespace(f_code=code), tb_lineno=line, tb_next=None
            )
            base = SimpleNamespace(
                __traceback__=SimpleNamespace(__get__=lambda _error, _t=trace: _t)
            )
            with mock.patch.object(tool, "BaseException", base, create=True):
                self.assertEqual(
                    tool.private_primary(ValueError())["frames"], [{"file": "a.py", "line": told}]
                )


class Phases(Folder):
    """A whole phase over a double of the process owner."""

    def setUp(self):
        super().setUp()
        self.children = []
        self.reapers = []
        double = SimpleNamespace(
            direct_children=lambda: self.next_children(),
            subreaper=lambda enabled=None: self.reapers.append(enabled) or 5,
            RuntimeRefused=Refused,
            tests=self,
        )
        self.owner = self.work / "owner.py"
        self.owner.write_text(DOUBLE)
        patched = mock.patch.dict(sys.modules, {"phase_owner_double": double})
        patched.start()
        self.addCleanup(patched.stop)
        self.sleeps = []
        self.on_sleep = lambda _count: None

    def next_children(self):
        """What the double lists: one answer after another, then nobody."""
        answer = self.children.pop(0) if self.children else []
        if isinstance(answer, BaseException):
            raise answer
        return answer

    def fixture(self, text, name="fixture.py"):
        """Write the program a phase runs; its path then its digest."""
        path = self.work / name
        path.write_text(text)
        return path, sha(text.encode())

    def run_main(self, kind, /, *arguments, main=None, budget="20", **changes):
        """Run the launcher in this process: its status and what it wrote as errors."""
        given = {
            "--owner": str(self.owner),
            "--owner-sha256": sha(self.owner.read_bytes()),
            "--kind": kind,
            "--receipt": str(self.receipt),
            "--budget": budget,
            **{f"--{name.replace('_', '-')}": value for name, value in changes.items()},
        }
        words = [word for pair in given.items() if pair[1] is not None for word in pair]
        sys.argv = [str(TOOL), *words, *arguments]
        errors = io.StringIO()

        def sleep(duration):
            self.sleeps.append(duration)
            if len(self.sleeps) > 50:
                raise AssertionError("the phase waits for ever")
            self.on_sleep(len(self.sleeps))

        with (
            contextlib.redirect_stderr(errors),
            mock.patch.object(tool.time, "sleep", sleep),
        ):
            return (main or tool.main)(), errors.getvalue()

    def run_fixture(self, kind, text, *arguments, name="fixture.py", **changes):
        """Run a phase whose program is this text."""
        path, digest = self.fixture(text, name)
        return self.run_main(
            kind,
            *("--fixture-sha256", digest, "--", "python3", "-B", str(path), *arguments),
            **changes,
        )

    def refuses(self, sentence, kind, /, *arguments, **changes):
        """The launcher stops with this sentence, and tells the public nothing of it."""
        with self.assertRaises(RuntimeError) as refusal:
            self.run_main(kind, *arguments, main=tool.phase_main, **changes)
        self.assertEqual(str(refusal.exception), sentence)
        for path in self.receipt.iterdir():
            path.unlink()
        self.assertEqual(
            self.run_main(kind, *arguments, **changes),
            (1, "Owned native phase preparation refused; private state retained.\n"),
        )
        for path in self.receipt.iterdir():
            path.unlink()

    # ------------------------------------------------------------ what it is given

    def test_a_phase_refuses_what_it_cannot_hold_to(self):
        for budget in ("0", "-1", "1800.1", "nan"):
            self.refuses("Finite phase budget required", "command", "--", "x", budget=budget)
        admission = "Literal phase input admission refused"
        self.refuses(admission, "command", "--", "x", owner="owner.py")
        self.refuses(admission, "command", "--", "x", receipt="receipt")
        for digest in ("a" * 63, "a" * 65, "G" * 64):
            self.refuses(admission, "command", "--", "x", owner_sha256=digest)
        for words in ((), ("--",)):
            self.refuses("Literal phase command required", "command", *words)
        self.refuses("Phase source identity refused", "command", "--", "x", owner_sha256="a" * 64)
        self.assertEqual(self.reapers, [], "nothing was owned yet")

    def test_a_phase_asks_for_each_of_its_words(self):
        for name in ("owner", "owner_sha256", "kind", "receipt", "budget"):
            errors = io.StringIO()
            with contextlib.redirect_stderr(errors), self.assertRaises(SystemExit) as end:
                self.run_main("command", "--", "x", main=tool.phase_main, **{name: None})
            self.assertEqual(end.exception.code, 2, name)
        with self.assertRaises(SystemExit), contextlib.redirect_stderr(io.StringIO()):
            self.run_main("other", "--", "x", main=tool.phase_main)

    def test_a_phase_with_children_already_is_refused(self):
        self.children = [[9], [9]]
        self.refuses("Exclusive phase owner required", "command", "--", "x")

    def test_a_command_receives_its_words_and_its_budget(self):
        seen = []

        def command(owner, arguments, seconds, cancelled):
            seen.append((owner.RuntimeRefused, arguments, seconds, cancelled()))
            return 0

        with mock.patch.object(tool, "command", command):
            for words in (("--", "a", "--", "b"), ("a", "--", "b")):
                self.assertEqual(self.run_main("command", *words, budget="1800")[0], 0)
                self.assertEqual(seen.pop(), (Refused, ["a", "--", "b"], 1800.0, False))
                self.assertEqual(self.receipts(), {"started": (None, False), "closed": (0, False)})
                for path in self.receipt.iterdir():
                    path.unlink()
        self.assertEqual(self.reapers, [None, 5, None, 5], "what was there is given back")

    def test_a_program_is_named_whole_and_held_to_its_digest(self):
        path, digest = self.fixture("tests.ran = True\n")
        self.ran = False
        for words in (
            ("python3", "-B"),
            ("python3", "-E", str(path)),
            ("python3", "-B", "fixture.py"),
        ):
            answer = self.run_main("public30", "--fixture-sha256", digest, "--", *words)
            self.assertEqual(answer, (1, ""), words)
            self.assertEqual(self.receipts()["closed"], (1, False))
            for one in self.receipt.iterdir():
                one.unlink()
        for given in ((), ("--fixture-sha256", "a" * 63), ("--fixture-sha256", sha(b"other"))):
            self.assertEqual(
                self.run_main("public30", *given, "--", "python3", "-B", str(path))[0], 1
            )
            for one in self.receipt.iterdir():
                one.unlink()
        self.assertFalse(self.ran)

    # ------------------------------------------------------------ what it runs

    KINDS = (("public30", "fixture.py"), ("archive", "run_updater_archive_pipeline.py"))

    def test_a_program_runs_as_the_main_one_with_its_own_words(self):
        text = (
            "import sys\nfrom phase_owner_double import tests\n"
            "tests.seen = (__name__, __package__, __file__, list(sys.argv), sys.path[0])\n"
            "tests.main_is_it = sys.modules['__main__'].__dict__ is globals()\n"
        )
        for kind, name in self.KINDS:
            with self.subTest(kind=kind):
                self.assertEqual(self.run_fixture(kind, text, "one", "two", name=name), (0, ""))
                path = str(self.work / name)
                self.assertEqual(
                    self.seen, ("__main__", None, path, [path, "one", "two"], str(self.work))
                )
                self.assertTrue(self.main_is_it)
                self.assertEqual(self.receipts()["closed"], (0, False))
            for one in self.receipt.iterdir():
                one.unlink()

    def test_the_way_a_program_ends_is_the_verdict(self):
        for kind, name in self.KINDS:
            for ending, status in (
                ("sys.exit()", 0),
                ("sys.exit(0)", 0),
                ("sys.exit(3)", 1),
                ("sys.exit('words')", 1),
                ("raise ValueError('private')", 1),
            ):
                with self.subTest(kind=kind, ending=ending):
                    self.assertEqual(
                        self.run_fixture(kind, f"import sys\n{ending}\n", name=name), (status, "")
                    )
                    self.assertEqual(self.receipts()["closed"], (status, False))
                    told = "diagnostic" in self.receipts()
                    self.assertEqual(told, kind == "archive" and "Value" in ending)
                for one in self.receipt.iterdir():
                    one.unlink()

    def test_only_the_archive_program_runs_as_an_archive(self):
        self.assertEqual(self.run_fixture("archive", "tests.ran = True\n")[0], 1)
        self.assertEqual(self.receipts()["diagnostic"], (1, False))
        primary = json.loads((self.receipt / "diagnostic.json").read_text())["primary"]
        self.assertEqual(primary["exception"], "RuntimeError")
        self.assertEqual(primary["frames"][-1]["file"], TOOL.name)

    def test_a_stop_reaches_a_program_and_is_said(self):
        text = "import os, signal\nos.kill(os.getpid(), signal.{})\nfor _ in range(9): pass\n"
        for name in ("SIGTERM", "SIGINT"):
            with self.subTest(signal=name):
                self.assertEqual(self.run_fixture("public30", text.format(name))[0], 1)
                self.assertEqual(self.receipts()["closed"], (1, True))
            for one in self.receipt.iterdir():
                one.unlink()
        # The archive only remembers it: its guardian decides when to stop.
        after = text + "import phase_owner_double\nphase_owner_double.tests.reached = True\n"
        for name in ("SIGTERM", "SIGINT"):
            self.reached = False
            answer = self.run_fixture(
                "archive", after.format(name), name="run_updater_archive_pipeline.py"
            )
            self.assertEqual((answer[0], self.reached), (1, True))
            self.assertEqual(self.receipts()["closed"], (1, True))
            for one in self.receipt.iterdir():
                one.unlink()

    def test_a_stop_before_the_program_starts_it_never(self):
        real = tool.Protocol.publish

        def publish(protocol, state, *given):
            real(protocol, state, *given)
            if state == "started":
                os.kill(os.getpid(), signal.SIGTERM)

        text = "from phase_owner_double import tests\ntests.ran = True\n"
        for kind, name in (*self.KINDS, ("output18", "fixture.py")):
            self.ran = False
            with self.subTest(kind=kind), mock.patch.object(tool.Protocol, "publish", publish):
                self.assertEqual(self.run_fixture(kind, text, name=name)[0], 1)
            self.assertEqual((self.ran, self.receipts()["closed"]), (False, (1, True)))
            for one in self.receipt.iterdir():
                one.unlink()

    GUARDIAN = (
        "from phase_owner_double import tests\n"
        "import os, signal\n"
        "def reap_available(child, state):\n    tests.calls.append(('reap', child, state))\n"
        "def retire_remaining(child, state):\n"
        "    tests.calls.append(('retire', child, state))\n    return 'retired'\n"
        "def main(arguments):\n"
    )

    def test_the_output_guardian_is_stopped_between_two_readings(self):
        self.calls = []
        quiet = self.GUARDIAN + "    tests.calls.append(arguments)\n    return 0\n"
        self.assertEqual(self.run_fixture("output18", quiet, "one"), (0, ""))
        self.assertEqual(self.calls, [["one"]])
        for one in self.receipt.iterdir():
            one.unlink()
        self.calls = []
        stopped = self.GUARDIAN + (
            "    reap_available(1, 'a')\n    os.kill(os.getpid(), signal.SIGTERM)\n"
            "    try:\n        reap_available(2, 'b')\n    except KeyboardInterrupt:\n"
            "        tests.calls.append('stopped')\n"
            "    reap_available(3, 'c')\n"
            "    tests.calls.append(retire_remaining(4, 'd'))\n    return 0\n"
        )
        self.assertEqual(self.run_fixture("output18", stopped)[0], 1)
        self.assertEqual(
            self.calls,
            [
                ("reap", 1, "a"),
                ("reap", 2, "b"),
                "stopped",
                ("reap", 3, "c"),
                ("retire", 4, "d"),
                "retired",
            ],
        )
        self.assertEqual(self.receipts()["closed"], (1, True))
        for one in self.receipt.iterdir():
            one.unlink()
        self.calls = []
        # Once it gives its children back, a stop no longer interrupts it.
        late = self.GUARDIAN + (
            "    retire_remaining(1, 'a')\n    os.kill(os.getpid(), signal.SIGTERM)\n"
            "    reap_available(2, 'b')\n    tests.calls.append('whole')\n    return 0\n"
        )
        self.run_fixture("output18", late)
        self.assertEqual(self.calls[-1], "whole")

    ARCHIVE = (
        "from phase_owner_double import tests\nimport os, signal\n"
        "TEXT = {text!r}\n"
        "guardian = {{'__name__': {name!r}, 'tests': tests, 'os': os, 'signal': signal}}\n"
        "exec(TEXT, guardian)\n"
        "{after}"
    )

    def run_archive(self, body, after, name="pipeline_original_native_guardian"):
        """Run an archive program that loads a guardian, then does something with it."""
        self.calls = []
        text = self.ARCHIVE.format(text=self.GUARDIAN + body, name=name, after=after)
        answer = self.run_fixture("archive", text, name="run_updater_archive_pipeline.py")
        closed = self.receipts()["closed"]
        for one in self.receipt.iterdir():
            one.unlink()
        return answer[0], closed

    def test_the_archive_guardian_is_stopped_between_two_readings(self):
        body = (
            "    reap_available(1, 'a')\n    os.kill(os.getpid(), signal.SIGTERM)\n"
            "    try:\n        reap_available(2, 'b')\n    except KeyboardInterrupt:\n"
            "        tests.calls.append('stopped')\n    reap_available(3, 'c')\n"
            "    return retire_remaining(4, 'd')\n"
        )
        after = "tests.calls.append(guardian['main'](['one']))\n"
        self.assertEqual(self.run_archive(body, after), (1, (1, True)))
        self.assertEqual(
            self.calls,
            [
                ("reap", 1, "a"),
                ("reap", 2, "b"),
                "stopped",
                ("reap", 3, "c"),
                ("retire", 4, "d"),
                "retired",
            ],
        )
        # Another part of the program is loaded as it is.
        self.run_archive(body, after, name="other")
        self.assertNotIn("stopped", self.calls)

    def test_a_stopped_archive_admits_no_further_guardian(self):
        after = (
            "guardian['main'](['one'])\nos.kill(os.getpid(), signal.SIGTERM)\n"
            "guardian['main'](['two'])\n"
        )
        body = "    tests.calls.append(arguments)\n"
        self.assertEqual(self.run_archive(body, after), (1, (1, True)))
        self.assertEqual(self.calls, [["one"]])

    def test_each_guardian_starts_anew(self):
        body = (
            "    retire_remaining(1, 'a')\n    if arguments == ['two']:\n"
            "        tests.calls.append('second')\n"
        )
        after = "guardian['main'](['one'])\nguardian['main'](['two'])\n"
        self.assertEqual(self.run_archive(body, after), (0, (0, False)))
        self.assertEqual(self.calls[-1], "second")

    # ------------------------------------------------------------ when it is over

    def test_a_phase_waits_for_its_last_child_and_says_so_once(self):
        self.children = [[], [9], [9], []]
        self.assertEqual(self.run_fixture("public30", "pass\n")[0], 0)
        self.assertEqual(self.sleeps, [0.05, 0.05])
        self.assertEqual(self.receipts()["retained"], (1, False))
        self.assertEqual(self.receipts()["closed"], (0, False))

    def test_a_census_that_fails_once_fails_the_phase(self):
        self.children = [[], Refused("census"), []]
        self.assertEqual(self.run_fixture("public30", "pass\n")[0], 1)
        self.assertEqual(self.receipts()["closed"], (1, False))

    def test_a_program_that_keeps_a_thread_or_a_server_is_not_over(self):
        thread = (
            "import threading\nfrom phase_owner_double import tests\n"
            "tests.gate = threading.Event()\n"
            "threading.Thread(target=tests.gate.wait, daemon=True).start()\n"
        )
        server = "class {}:\n    root = 1\n    resources_closed = {}\n"
        owned = "RETAINED_TLS_OWNERS = [1]\nfrom phase_owner_double import tests\ntests.kept = RETAINED_TLS_OWNERS\n"
        cases = [
            ("public30", "fixture.py", thread, lambda: self.gate.set()),
            ("archive", "run_updater_archive_pipeline.py", thread, lambda: self.gate.set()),
            ("archive", "run_updater_archive_pipeline.py", owned, lambda: self.kept.clear()),
        ]
        for name in ("NativePublicControls", "PerHopControls"):
            text = server.format(name, "False") + (
                f"from phase_owner_double import tests\ntests.kept = {name}\n"
            )
            cases.append(
                (
                    "public30",
                    "fixture.py",
                    text,
                    lambda: setattr(self.kept, "resources_closed", True),
                )
            )
        for kind, name, text, let_go in cases:
            self.sleeps.clear()

            def after(count, _let_go=let_go):
                if count == 2:
                    _let_go()
                    end = time.monotonic() + 5
                    while threading.active_count() > 1 and time.monotonic() < end:
                        threading.Event().wait(0.01)

            self.on_sleep = after
            with self.subTest(kind=kind, text=text[:30]):
                self.assertEqual(self.run_fixture(kind, text, name=name)[0], 0)
                self.assertEqual(len(self.sleeps), 2)
                self.assertEqual(self.receipts()["closed"], (0, False))
                self.assertEqual(self.receipts()["retained"], (1, False))
            for one in self.receipt.iterdir():
                one.unlink()

    def test_a_class_without_a_server_holds_nothing(self):
        text = "class NativePublicControls:\n    resources_closed = False\n"
        self.assertEqual(self.run_fixture("public30", text)[0], 0)
        self.assertNotIn("retained", self.receipts())

    def test_after_the_last_receipt_a_late_stop_changes_nothing(self):
        self.assertEqual(self.run_fixture("public30", "pass\n")[0], 0)
        for name in (signal.SIGTERM, signal.SIGINT):
            self.assertEqual(signal.getsignal(name), signal.SIG_IGN)

    def test_a_refused_preparation_waits_for_its_open_files(self):
        self.children = [[9]]
        waits = []

        def sleep(duration):
            waits.append(duration)
            for protocol in tool.retained_protocols:
                protocol.debt = len(waits) < 2

        def source(_path, _expected, protocol):
            protocol.debt = True
            raise RuntimeError("private")

        sys.argv = [
            *(str(TOOL), "--owner", str(self.owner), "--owner-sha256", "a" * 64),
            *("--kind", "command", "--receipt", str(self.receipt), "--budget", "1", "--", "x"),
        ]
        errors = io.StringIO()
        with (
            contextlib.redirect_stderr(errors),
            mock.patch.object(tool, "source", source),
            mock.patch.object(tool.time, "sleep", sleep),
        ):
            self.assertEqual(tool.main(), 1)
        self.assertEqual(waits, [0.05, 0.05])
        self.assertNotIn("private\n", errors.getvalue())


if __name__ == "__main__":
    unittest.main()

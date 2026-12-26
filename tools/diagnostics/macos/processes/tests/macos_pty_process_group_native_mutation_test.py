#!/usr/bin/env python3
# tools/diagnostics/macos/processes/tests/macos_pty_process_group_native_mutation_test.py
"""Exercise the portable rules of the Darwin PTY receiving gate with fake kernels.

libproc, the process group owner, the child processes and the wrapper are all
faked: no process is started and no signal reaches the system. The real Darwin
receiving (waitable zombie, EPERM probe, descendant retirement) stays native.
"""

import contextlib
import ctypes
import errno
import importlib.util
import json
import os
import signal
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

DIAGNOSTICS = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(DIAGNOSTICS))
SPEC = importlib.util.spec_from_file_location(
    "macos_pty_process_group_native",
    DIAGNOSTICS / "macos/processes/macos_pty_process_group_native.py",
)
pty = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(pty)

LEADER_PID, CHILD_PID = 4100, 4200


class Clock:
    def __init__(self, step=0.0):
        self.now, self.step, self.naps = 100.0, step, []

    def monotonic(self):
        self.now += self.step
        return self.now

    def sleep(self, seconds):
        self.naps.append(seconds)
        self.now += seconds


class Helpers(unittest.TestCase):
    def test_require_raises_only_on_a_false_condition(self):
        pty.require(True, "no")
        with self.assertRaisesRegex(RuntimeError, "^why$"):
            pty.require(False, "why")

    def test_exclusive_json_refuses_to_overwrite(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "a.json"
            pty.exclusive_json(path, {"a": 1})
            self.assertEqual(path.read_bytes(), b'{\n  "a": 1\n}\n')
            with self.assertRaises(FileExistsError):
                pty.exclusive_json(path, {})

    def identity(self, count, code, **fields):
        seen = []

        def proc_pidinfo(pid, flavor, argument, pointer, size):
            self.assertEqual(ctypes.get_errno(), 0)
            seen.append((pid, flavor, argument, size))
            info = pointer._obj
            for name, value in fields.items():
                setattr(info, name, value)
            ctypes.set_errno(code)
            return ctypes.sizeof(info) if count is None else count

        native = SimpleNamespace(library=SimpleNamespace(proc_pidinfo=proc_pidinfo))
        ctypes.set_errno(errno.ESRCH)
        result = pty.native_identity(native, 7)
        self.assertEqual(seen, [(7, 3, 1, 136)])
        return result

    def test_native_identity_reads_the_birth_record(self):
        fields = dict(pid=7, ppid=2, pgid=3, start_sec=4, start_usec=5, status=6)
        self.assertEqual(self.identity(None, 0, **fields), fields)
        self.assertIsNone(self.identity(0, errno.ESRCH))

    def test_native_identity_refuses_an_unavailable_record(self):
        for count, code, pid in ((0, errno.EPERM, 7), (12, errno.ESRCH, 7), (None, 0, 8)):
            with (
                self.subTest(count=count, code=code, pid=pid),
                self.assertRaisesRegex(RuntimeError, "^Native child identity unavailable$"),
            ):
                self.identity(count, code, pid=pid)

    def test_same_birth_needs_pid_and_both_start_times(self):
        left = {"pid": 1, "start_sec": 2, "start_usec": 3, "status": 4}
        self.assertTrue(pty.same_birth(left, {**left, "status": 5}))
        self.assertFalse(pty.same_birth(left, None))
        for key in ("pid", "start_sec", "start_usec"):
            self.assertFalse(pty.same_birth(left, {**left, key: 9}), key)

    def test_wait_until_returns_the_value_or_times_out(self):
        clock = Clock()
        values = iter([0, "", "done"])
        with mock.patch.object(pty, "time", clock):
            self.assertEqual(pty.wait_until(lambda: next(values), 1, "late"), "done")
        self.assertEqual(clock.naps, [0.01, 0.01])
        clock = Clock()
        with mock.patch.object(pty, "time", clock), self.assertRaisesRegex(RuntimeError, "^late$"):
            pty.wait_until(lambda: False, 0.025, "late")
        self.assertEqual(len(clock.naps), 3)

    def test_the_deadline_itself_is_too_late(self):
        readings = iter([0, 1])
        naps = []
        clock = SimpleNamespace(monotonic=lambda: next(readings), sleep=naps.append)
        with mock.patch.object(pty, "time", clock), self.assertRaisesRegex(RuntimeError, "^late$"):
            pty.wait_until(lambda: False, 1, "late")
        self.assertEqual(naps, [])


class World:
    """A fake child, its group owner, kernel and wrapper for one receiving row."""

    def __init__(self, mode, container):
        self.mode, self.container = mode, container
        self.process = SimpleNamespace(pid=LEADER_PID, returncode=None)
        self.process.poll = lambda: self.process.returncode
        self.process.wait = self.reap
        self.reap_timeouts, self.signals_sent, self.settled = [], [], []
        self.group_pid = LEADER_PID
        self.observation = SimpleNamespace(si_code=os.CLD_EXITED, si_status=78)
        self.live = [CHILD_PID]
        self.birth = dict(
            pid=CHILD_PID, ppid=LEADER_PID, pgid=LEADER_PID, start_sec=1, start_usec=2, status=2
        )
        self.packet = {"pid": CHILD_PID, "ppid": LEADER_PID, "pgid": LEADER_PID}
        self.lookups = 0
        self.probe_errors = {0: errno.EPERM, 1: errno.ESRCH}
        self.probes = 0

    def reap(self, timeout=None):
        self.reap_timeouts.append(timeout)
        self.process.returncode = 78
        return 78

    def identity(self, _native, pid):
        self.lookups += 1
        # Alive while the wrapper signals it, gone once cleanup looks for it.
        return None if self.gone else dict(self.birth) if self.birth else None

    gone = False
    kill_takes = 0.0

    def killpg(self, group, signum):
        self.signals_sent.append((group, signum))
        if signum == 0:
            code = self.probe_errors.get(self.probes)
            self.probes += 1
            if code:
                raise OSError(code, "probe")
        if signum == signal.SIGKILL:
            self.gone = True
            self.clock.now += self.kill_takes

    def group(self, process, native):
        world = self

        class Group:
            def __init__(self):
                self.process = process

            def wait_for_exit(self, timeout):
                world.waited = timeout

            def observe_exit(self):
                return world.observation

            def settle(self, timeout):
                world.settled.append(timeout)
                world.reap()
                world.gone = True
                return True

        return Group()

    def popen(self, arguments, **options):
        self.arguments, self.options = arguments, options
        if self.mode == "descendant":
            (self.container / "descendant-ready.json").write_text(json.dumps(self.packet))
        return self.process


ZOMBIE = """
import os, subprocess, signal, sys
proc = subprocess.Popen(sys.argv[1:], start_new_session=True)
master, slave = os.openpty()
for probe in range(2):
    try:
        os.killpg(proc.pid, 0)
    except OSError:
        pass
    if probe == 0:
        proc.poll()
code = proc.wait()
os.close(master)
os.close(slave)
sys.exit(code)
"""

DESCENDANT = """
import os, subprocess, signal, sys
seen = []
def forward_signal(signum, frame):
    seen.append(signum)
proc = subprocess.Popen(sys.argv[1:], start_new_session=True)
for signum in seen:
    os.killpg(proc.pid, signum)
os.killpg(proc.pid, signal.SIGKILL)
proc.poll()
sys.exit(proc.wait())
"""


class ReceivingRows(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.container = Path(temporary.name)

    def receive(self, mode, wrapper=None, clock=None, **changes):
        world = World(mode, self.container)
        for name, value in changes.items():
            setattr(world, name, value)
        self.world = world
        clock = clock or Clock(0.001)
        world.clock = clock
        descriptors = iter([(91, 92)])
        self.closed = []
        patches = [
            mock.patch.object(pty.subprocess, "Popen", world.popen),
            mock.patch.object(pty.os, "killpg", world.killpg),
            mock.patch.object(pty.os, "openpty", lambda: next(descriptors)),
            mock.patch.object(pty.os, "close", self.closed.append),
            mock.patch.object(pty.os, "getpgid", lambda pid: world.group_pid),
            mock.patch.object(pty, "OwnedProcessGroup", world.group),
            mock.patch.object(pty, "native_identity", world.identity),
            mock.patch.object(pty.signal, "getsignal", lambda sig: "previous"),
            mock.patch.object(pty.signal, "signal"),
            mock.patch.object(pty, "time", clock),
        ]
        native = SimpleNamespace(live_members=lambda group, leader: world.live)
        argv = sys.argv
        with contextlib.ExitStack() as stack:
            for patch in patches:
                mocked = stack.enter_context(patch)
                if patch.attribute == "signal":
                    self.restored = mocked
            result = pty.receive(
                wrapper or (ZOMBIE if mode == "zombie" else DESCENDANT),
                mode,
                self.container,
                native,
            )
            self.assertIs(pty.subprocess.Popen.__self__, world)
        self.assertIs(sys.argv, argv)
        return result

    def observations(self):
        return json.loads((self.container / "observations.json").read_bytes())

    def refused(self, mode, message, **options):
        with self.assertRaisesRegex(RuntimeError, message):
            self.receive(mode, **options)

    def refused_early(self, mode, **options):
        """A wrapper that never reached the waitable boundary still cannot pass.

        The gate then indexes its empty event list, so only the retained
        observations name the cause.
        """
        with self.assertRaises((IndexError, RuntimeError)):
            self.receive(mode, **options)

    def fresh(self):
        for path in self.container.iterdir():
            path.unlink()


class Receiving(ReceivingRows):
    def test_zombie_row(self):
        result = self.receive("zombie")
        world = self.world
        self.assertEqual(world.arguments, [sys.executable, "-B", "-c", "import sys;sys.exit(78)"])
        self.assertEqual(world.options, {"start_new_session": True})
        self.assertEqual(world.waited, 3)
        self.assertEqual(world.reap_timeouts, [2])
        self.assertEqual(self.closed, [91, 92])
        events = [
            {"kind": "spawn", "pid": LEADER_PID, "group_id": LEADER_PID},
            {"kind": "waitable_exit", "pid": LEADER_PID, "status": 78, "reaped": False},
            {"kind": "signal", "group_id": LEADER_PID, "signal": 0, "errno": errno.EPERM},
            {"kind": "poll", "pid": LEADER_PID, "result": None},
            {"kind": "signal", "group_id": LEADER_PID, "signal": 0, "errno": errno.ESRCH},
            {"kind": "wait", "pid": LEADER_PID, "result": 78},
        ]
        elapsed = result.pop("elapsed_ms")
        self.assertTrue(0 < elapsed < 100, elapsed)
        self.assertEqual(
            result,
            {
                "mode": "zombie",
                "wrapper_exit": 78,
                "child_exit": 78,
                "descendant_birth": None,
                "events": events,
                "resources_retired": True,
            },
        )
        self.assertEqual(
            self.observations(),
            {
                "mode": "zombie",
                "wrapper_exit": 78,
                "exception": None,
                "descendant_birth": None,
                "events": events,
                "owned_descriptors_remaining": [],
                "leader_exit": 78,
            },
        )
        self.assertEqual(
            self.restored.call_args_list,
            [mock.call(sig, "previous") for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP)],
        )

    def test_descendant_row(self):
        result = self.receive("descendant")
        world = self.world
        self.assertEqual(world.arguments[:4], [sys.executable, "-B", "-c", pty.LEADER])
        self.assertEqual(
            world.arguments[4:],
            [
                str(self.container / "descendant-ready.json"),
                str(self.container / "leader-exit-permit"),
                pty.DESCENDANT,
            ],
        )
        self.assertTrue((self.container / "leader-exit-permit").is_file())
        self.assertEqual(
            world.signals_sent, [(LEADER_PID, signal.SIGTERM), (LEADER_PID, signal.SIGKILL)]
        )
        self.assertEqual(result["descendant_birth"], world.birth)
        self.assertEqual(result["mode"], "descendant")

    def test_unreaped_leader_and_open_descriptors_are_cleaned(self):
        wrapper = "import os, subprocess, sys\nsubprocess.Popen(sys.argv[1:])\nos.openpty()\nraise KeyError('x')\n"
        self.refused_early("zombie", wrapper=wrapper)
        self.assertEqual(self.world.settled, [1])
        self.assertEqual(self.closed, [91, 92])
        record = self.observations()
        self.assertEqual(record["exception"], {"type": "KeyError", "message": "'x'"})
        self.assertIsNone(record["wrapper_exit"])
        self.assertEqual(record["owned_descriptors_remaining"], [])

    def test_uncertain_cleanup_refuses(self):
        wrapper = "import subprocess, sys\nsubprocess.Popen(sys.argv[1:])\n"
        real_group = World.group

        def stubborn(world, process, native):
            group = real_group(world, process, native)
            group.settle = lambda timeout: False
            return group

        with (
            mock.patch.object(World, "group", stubborn),
            self.assertRaisesRegex(
                RuntimeError, "^Exact reserved native group cleanup remained uncertain$"
            ),
        ):
            self.receive("zombie", wrapper=wrapper)

    def test_surviving_descendant_blocks_the_receipt(self):
        clock = Clock()

        def forever(world, _native, _pid):
            return dict(world.birth)

        with (
            mock.patch.object(World, "identity", forever),
            self.assertRaisesRegex(RuntimeError, "^Owned descendant did not retire"),
        ):
            self.receive("descendant", clock=clock)
        self.assertGreaterEqual(clock.now, 110)
        self.assertLess(clock.now, 110.1)
        self.assertFalse((self.container / "observations.json").exists())


if __name__ == "__main__":
    unittest.main()

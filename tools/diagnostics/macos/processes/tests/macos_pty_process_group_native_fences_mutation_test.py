#!/usr/bin/env python3
# tools/diagnostics/macos/processes/tests/macos_pty_process_group_native_fences_mutation_test.py
"""Exact messages and boundaries of the PTY receiving rows."""

import errno
import json
import os
import signal
import unittest
from types import SimpleNamespace
from unittest import mock

from macos_pty_process_group_native_mutation_test import (
    CHILD_PID,
    DESCENDANT,
    LEADER_PID,
    ZOMBIE,
    Clock,
    ReceivingRows,
    World,
)

TWICE = """
import os, subprocess, sys
first = subprocess.Popen(sys.argv[1:], start_new_session=True)
second = subprocess.Popen(sys.argv[1:], start_new_session=True)
"""


class Fences(ReceivingRows):
    """Exact refusals the broader rows above do not separate."""

    def message(self):
        return self.observations()["exception"]["message"]

    def test_wrapper_sees_its_own_identity_and_the_real_process_values(self):
        wrapper = ZOMBIE.replace(
            "sys.exit(code)",
            "assert sys.argv[0] == 'owned-pty-wrapper'\n"
            "assert sys._getframe().f_code.co_filename == 'actual-pty-wrapper'\n"
            "assert proc.poll() == 78\n"
            "sys.exit(proc.returncode)",
        )
        self.assertEqual(self.receive("zombie", wrapper=wrapper)["wrapper_exit"], 78)

    def test_descendant_events_and_elapsed_time(self):
        result = self.receive("descendant", clock=Clock(), kill_takes=6.5)
        self.assertEqual(result["elapsed_ms"], 6500.0)
        signals = [e for e in result["events"] if e["kind"] == "signal"]
        self.assertEqual(
            signals,
            [
                {"kind": "signal", "group_id": LEADER_PID, "signal": sig, "errno": 0}
                for sig in (signal.SIGTERM, signal.SIGKILL)
            ],
        )

    def delayed(self, after):
        ready = self.container / "descendant-ready.json"
        clock = Clock()
        sleep = clock.sleep

        def later(seconds):
            sleep(0.5)
            if clock.now >= 100 + after:
                ready.write_text(
                    json.dumps({"pid": CHILD_PID, "ppid": LEADER_PID, "pgid": LEADER_PID})
                )

        clock.sleep = later
        silent = lambda world, arguments, **options: world.process
        with mock.patch.object(World, "popen", silent):
            return self.receive("descendant", clock=clock)

    def test_descendant_readiness_is_awaited_for_three_seconds(self):
        self.delayed(2.5)
        self.fresh()
        with self.assertRaises((IndexError, RuntimeError)):
            self.delayed(3.5)
        self.assertEqual(self.message(), "Owned descendant did not acknowledge readiness")

    def test_the_exit_permit_is_exclusive(self):
        (self.container / "leader-exit-permit").touch()
        self.refused_early("descendant")
        self.assertEqual(self.observations()["exception"]["type"], "FileExistsError")

    def test_exact_acquisition_refusals(self):
        self.refused_early("zombie", group_pid=1)
        self.assertEqual(self.message(), "Child did not acquire its own native group")
        self.fresh()
        self.refused_early(
            "zombie", observation=SimpleNamespace(si_code=os.CLD_EXITED, si_status=1)
        )
        self.assertEqual(
            self.message(), "Synthetic leader did not retain its exact exit78 reservation"
        )

    def test_a_second_child_is_never_accepted(self):
        preserved = "^Actual child exit78 was not preserved after native retirement$"
        real = World.popen
        spawned = []

        def second_is_another(world, arguments, **options):
            spawned.append(real(world, arguments, **options))
            other = SimpleNamespace(pid=LEADER_PID, returncode=5)
            return spawned[-1] if len(spawned) == 1 else other

        with mock.patch.object(World, "popen", second_is_another):
            self.refused("zombie", preserved, wrapper=TWICE)
        # The retained exit is the first acquired child's, not the latest one's.
        self.assertEqual(self.observations()["leader_exit"], 78)
        self.fresh()
        self.refused_early("zombie", wrapper=TWICE + "os.killpg(first.pid, 0)\n")
        self.assertEqual(self.message(), "Wrapper attempted to signal an unowned group")

    def test_the_leader_exit_is_the_reaped_one(self):
        def one(world, timeout=None):
            world.process.returncode = 1
            return 1

        wrapper = "import subprocess, sys\nsubprocess.Popen(sys.argv[1:]).wait()\nsys.exit(78)\n"
        with mock.patch.object(World, "reap", one):
            self.refused(
                "zombie",
                "^Actual child exit78 was not preserved after native retirement$",
                wrapper=wrapper,
            )
        self.assertEqual(self.observations()["leader_exit"], 1)

    def test_a_reaped_leader_disqualifies_the_control(self):
        real = World.group

        def reaping(world, process, native):
            group = real(world, process, native)
            group.wait_for_exit = lambda timeout: world.reap()
            return group

        with mock.patch.object(World, "group", reaping):
            self.refused("zombie", "^The control did not reach a genuine unreaped leader$")

    def test_a_descendant_that_left_the_group_is_never_signalled(self):
        seen = []

        def once_elsewhere(world, _native, _pid):
            seen.append(1)
            if world.gone:
                return None
            return {**world.birth, "pgid": 1} if len(seen) == 2 else dict(world.birth)

        with mock.patch.object(World, "identity", once_elsewhere):
            self.refused_early("descendant")
        self.assertEqual(self.message(), "The acquired descendant no longer owns this native group")

    def test_exact_verdict_messages(self):
        for message, options in (
            (
                "This Darwin host did not reproduce zombie-only EPERM; proof remains unqualified",
                {"probe_errors": {}},
            ),
            (
                "Exact leader reaping did not produce the independent group disappearance "
                "observation",
                {"probe_errors": {0: errno.EPERM}},
            ),
        ):
            self.refused("zombie", "^" + message + "$", **options)
            self.fresh()
        self.refused(
            "descendant",
            "^The real owned TERM-resistant descendant did not receive TERM then KILL exactly$",
            wrapper=DESCENDANT.replace("os.killpg(proc.pid, signum)", "pass"),
        )
        self.fresh()
        self.refused(
            "descendant",
            "^Wrapper did not achieve bounded native descendant retirement$",
            clock=Clock(),
            kill_takes=7.0,
        )
        self.fresh()
        with mock.patch.object(World, "identity", lambda world, *_: dict(world.birth)):
            self.refused(
                "descendant",
                "^Owned descendant did not retire; no terminal receipt can be published$",
                clock=Clock(),
            )


if __name__ == "__main__":
    unittest.main()

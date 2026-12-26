#!/usr/bin/env python3
# tools/diagnostics/macos/processes/tests/macos_pty_process_group_native_refusals_mutation_test.py
"""Each wrong native fact of the PTY receiving gate has its own refusal."""

import errno
import os
import unittest
from types import SimpleNamespace
from unittest import mock

from macos_pty_process_group_native_mutation_test import (
    DESCENDANT,
    ZOMBIE,
    Clock,
    ReceivingRows,
    World,
)


class Refusals(ReceivingRows):
    """Each wrong native fact has its own refusal."""

    def test_child_outside_its_own_group_is_refused(self):
        self.refused_early("zombie", group_pid=1)
        self.assertIn("own native group", self.observations()["exception"]["message"])

    def test_leader_must_keep_exit_78(self):
        for code, status in ((os.CLD_KILLED, 78), (os.CLD_EXITED, 1)):
            self.fresh()
            self.refused_early(
                "zombie", observation=SimpleNamespace(si_code=code, si_status=status)
            )
            self.assertIn("exit78 reservation", self.observations()["exception"]["message"])

    def test_descendant_must_be_the_leaders_own_child(self):
        birth = World("descendant", self.container).birth
        packet = World("descendant", self.container).packet
        cases = [{"birth": {**birth, key: 1}} for key in ("ppid", "pgid")]
        cases += [{"packet": {**packet, key: 1}} for key in ("ppid", "pgid")]
        cases.append({"birth": None})
        for change in cases:
            self.fresh()
            with self.subTest(change=change):
                self.refused_early("descendant", **change)
                self.assertEqual(
                    self.observations()["exception"]["message"],
                    "Descendant was not the acquired leader's native child",
                )

    def test_descendant_must_be_live_at_the_boundary(self):
        self.refused("descendant", ".", live=[])
        self.assertEqual(
            self.observations()["exception"]["message"],
            "Owned descendant not live at the leader boundary",
        )

    def test_signals_to_other_groups_or_without_a_descendant_are_refused(self):
        other = ZOMBIE.replace("os.killpg(proc.pid, 0)", "os.killpg(1, 0)")
        self.refused_early("zombie", wrapper=other)
        self.assertEqual(
            self.observations()["exception"]["message"],
            "Wrapper attempted to signal an unowned group",
        )
        self.assertEqual(self.world.signals_sent, [])
        self.fresh()
        real = ZOMBIE.replace("os.killpg(proc.pid, 0)", "os.killpg(proc.pid, 15)")
        self.refused_early("zombie", wrapper=real)
        self.assertEqual(
            self.observations()["exception"]["message"],
            "A zombie-only case cannot authorize a real signal",
        )

    def test_signal_requires_the_same_descendant_in_the_group(self):
        birth = World("descendant", self.container).birth
        for change in ({"start_sec": 9}, {"pgid": 1}):
            self.fresh()
            seen = []

            def later(world, _native, _pid):
                seen.append(1)
                if world.gone:
                    return None
                if len(seen) == 1:
                    return dict(birth)
                world.gone = True
                return {**birth, **change}

            with mock.patch.object(World, "identity", later):
                self.refused_early("descendant")
            self.assertEqual(
                self.observations()["exception"]["message"],
                "The acquired descendant no longer owns this native group",
            )

    def test_zombie_verdict_needs_eperm_then_esrch_and_no_signal(self):
        self.refused("zombie", "^This Darwin host did not reproduce", probe_errors={1: errno.ESRCH})
        self.fresh()
        self.refused("zombie", "^Exact leader reaping did not", probe_errors={0: errno.EPERM})
        self.fresh()
        self.refused(
            "zombie", "^Exact leader reaping did not", probe_errors={0: errno.EPERM, 1: errno.EPERM}
        )

    def test_descendant_verdict_needs_term_then_kill_within_seven_seconds(self):
        self.refused(
            "descendant",
            "^The real owned TERM-resistant descendant",
            wrapper=DESCENDANT.replace("os.killpg(proc.pid, signum)", "pass"),
        )
        self.fresh()
        self.receive("descendant", clock=Clock(), kill_takes=6.5)
        self.fresh()
        self.refused(
            "descendant", "^Wrapper did not achieve bounded", clock=Clock(), kill_takes=7.0
        )

    def test_wrapper_must_return_the_child_exit(self):
        replaced = ZOMBIE.replace("sys.exit(code)", "sys.exit(1)")
        self.refused("zombie", "^Wrapper replaced the actual child exit: None$", wrapper=replaced)
        self.fresh()
        raised = ZOMBIE.replace("sys.exit(code)", "raise KeyError('x')")
        self.refused(
            "zombie",
            "^Wrapper replaced the actual child exit: \\{'type': 'KeyError'",
            wrapper=raised,
        )


if __name__ == "__main__":
    unittest.main()

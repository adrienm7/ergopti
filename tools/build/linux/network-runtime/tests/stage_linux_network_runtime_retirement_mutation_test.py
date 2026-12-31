# tools/build/linux/network-runtime/tests/stage_linux_network_runtime_retirement_mutation_test.py
"""The command owner's reservation, retirement and restoration, under injected faults.

Covers: Reservation, Retirement, Acquisition. Each TestCase runs real children,
one at a time.
"""

import contextlib
import io
import os
import signal
import subprocess
import time
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from stage_linux_network_runtime_mutation_support import PYTHON, STAGER, Base

LOST = "Native command reservation lost."
LATE = "Native packaging command deadline or cancellation refused."
PENDING = "Native command retirement pending; owned inputs retained.\n"
ACQUISITION = "Native acquisition retirement pending; owned inputs retained.\n"
CLEANUP = "Native command resource cleanup refused; owned inputs retained.\n"
REAL_POPEN = subprocess.Popen


class Clock:
    """A monotonic clock the test moves, with a bounded number of pauses."""

    def __init__(self):
        self.now = time.monotonic()
        self.pauses = []

    def monotonic(self):
        return self.now

    def sleep(self, seconds):
        self.pauses.append(seconds)
        # A retirement that never finishes fails here instead of hanging.
        if len(self.pauses) > 250:
            raise AssertionError("retirement never finished")
        time.sleep(min(seconds, 0.02))


class Owner(Base):
    """Real children; only the observations named by a test are falsified."""

    def setUp(self):
        super().setUp()
        self.addCleanup(STAGER.subreaper, STAGER.subreaper())
        STAGER.subreaper(False)
        self.spawned = []
        # Registered first, so it still holds while the leftovers are reaped.
        self.ignore_foreign_exits()
        self.addCleanup(self.reap_leftovers)
        self.clock = self.patch("time", Clock())
        self.after_spawn = lambda: None

        def popen(*arguments, **options):
            process = REAL_POPEN(*arguments, **options)
            self.spawned.append(process)
            self.after_spawn()
            return process

        patcher = mock.patch.object(STAGER.subprocess, "Popen", popen)
        patcher.start()
        self.addCleanup(patcher.stop)

    def ignore_foreign_exits(self):
        """Another test's process exiting mid-census is not what these cases judge.

        Reading its stat file then answers « no such process », which the census
        does not yet accept as a vanished entry.
        """
        real = STAGER.process_fact

        def fact(pid):
            try:
                return real(pid)
            except ProcessLookupError as error:
                if any(pid == process.pid for process in self.spawned):
                    raise
                raise FileNotFoundError(pid) from error

        self.patch("process_fact", fact)

    def reap_leftovers(self):
        """Never leave a child of this test behind, whatever a run did."""
        for pid in STAGER.direct_children():
            os.kill(pid, signal.SIGKILL)
            os.waitpid(pid, 0)

    def run_code(self, code, **options):
        with contextlib.redirect_stderr(io.StringIO()) as self.stderr:
            return STAGER.run([PYTHON, "-c", code], **options)

    def refused_run(self, reason, code="pass", **options):
        self.refused(reason, self.run_code, code, **options)
        self.assertEqual(STAGER.direct_children(), [])

    def tamper(self, field, when):
        """Falsify one field of the leader's kernel fact on the chosen reads."""
        real, self.reads = STAGER.process_fact, 0

        def fact(pid):
            observed = real(pid)
            if self.spawned and pid == self.spawned[0].pid:
                self.reads += 1
                if when(self.reads):
                    return {**observed, field: observed[field] + 1}
            return observed

        self.patch("process_fact", fact)


class Reservation(Owner):
    def test_a_leader_that_is_no_longer_the_spawned_one_is_refused(self):
        for field, read in (("group", 2), ("session", 2), ("birth", 2)):
            with self.subTest(field=field, read=read):
                self.spawned.clear()
                real = STAGER.process_fact
                self.tamper(field, lambda count, read=read: count == read)
                self.refused_run(LOST, "import time; time.sleep(0.2)")
                STAGER.process_fact = real

    def test_the_first_observation_of_the_leader_is_the_reference(self):
        self.tamper("birth", lambda count: count == 1 or len(self.clock.pauses) >= 2)
        self.refused_run(LOST, "import time; time.sleep(0.2)")

    def test_a_lost_reservation_is_named_even_when_the_budget_ran_out(self):
        self.tamper("group", lambda count: count == 2)

        def expire():
            self.clock.now += 1000

        self.after_spawn = expire
        self.refused_run(LOST)

    def test_a_failure_stays_the_reason_when_the_deadline_passes_during_retirement(self):
        def lost(count):
            if count == 3:
                self.clock.now += 1000
            return count == 3

        self.tamper("group", lost)
        self.refused_run(LOST, "import time; time.sleep(30)")

    def test_an_unreadable_first_observation_is_retried_until_the_child_is_retired(self):
        real = STAGER.process_fact
        failures = []

        def fact(pid):
            if self.spawned and pid == self.spawned[0].pid and not failures:
                failures.append(pid)
                raise PermissionError("observation")
            return real(pid)

        self.patch("process_fact", fact)
        with self.assertRaises(PermissionError):
            self.run_code("import time; time.sleep(30)")
        self.assertEqual(STAGER.direct_children(), [])

    def test_nothing_is_read_or_signalled_while_the_reservation_is_lost(self):
        """Debt: the leader's identity cannot be confirmed, so it is only waited for."""
        self.tamper("birth", lambda count: count > 1 and len(self.clock.pauses) < 3)
        real_census, real_killpg = STAGER.group_live_members, os.killpg
        acted = []

        def census(group):
            if self.spawned:
                acted.append(("census", len(self.clock.pauses)))
            return real_census(group)

        self.patch("group_live_members", census)
        with mock.patch.object(
            STAGER.os,
            "killpg",
            lambda *a: acted.append(("signal", len(self.clock.pauses))) or real_killpg(*a),
        ):
            self.refused_run(LOST, "import time; time.sleep(30)")
        self.assertEqual([item for item in acted if item[1] < 3], [])
        self.assertIn(("signal", 3), acted)

    def test_a_reservation_lost_during_the_census_is_not_signalled(self):
        lost = []
        self.tamper("birth", lambda count: bool(lost) and not self.clock.pauses)
        real_census, real_killpg = STAGER.group_live_members, os.killpg
        signals = []

        def census(group):
            members = real_census(group)
            if self.spawned:
                lost.append(True)
            return members

        self.patch("group_live_members", census)
        self.patch("_STAGE_DEADLINE", self.clock.now + 5)

        def expire():
            self.clock.now += 5

        self.after_spawn = expire
        with mock.patch.object(
            STAGER.os,
            "killpg",
            lambda *a: signals.append(len(self.clock.pauses)) or real_killpg(*a),
        ):
            self.refused_run(LATE, "import time; time.sleep(30)")
        self.assertNotIn(0, signals)
        self.assertTrue(signals)


class Retirement(Owner):
    def test_a_finished_command_is_reaped_closed_and_not_signalled(self):
        with mock.patch.object(STAGER.os, "killpg") as killpg:
            self.assertEqual(self.run_code("print(1, end='')"), "1")
        killpg.assert_not_called()
        process = self.spawned[0]
        self.assertEqual(process.returncode, 0)
        self.assertTrue(process.stdout.closed and process.stderr.closed)
        self.assertEqual(STAGER.subreaper(), 0)
        self.assertEqual((self.stderr.getvalue(), self.clock.pauses), ("", []))

    def test_a_failed_command_keeps_its_exit_status(self):
        with self.assertRaises(STAGER.RuntimeRefused):
            self.run_code("raise SystemExit(3)")
        self.assertEqual(self.spawned[0].returncode, 3)

    def test_the_poller_is_closed(self):
        made = []
        real = STAGER.selectors.DefaultSelector

        def selector():
            made.append(real())
            return made[-1]

        with mock.patch.object(STAGER.selectors, "DefaultSelector", selector):
            self.run_code("pass")
        self.assertIsNone(made[0].get_map())

    def test_a_dead_adopted_descendant_is_reaped_without_refusal(self):
        code = (
            "import os, time\nif os.fork() == 0:\n    os.setsid(); os._exit(0)\ntime.sleep(0.3)\n"
        )
        self.assertEqual(self.run_code(code), "")
        self.assertEqual(self.stderr.getvalue(), "")
        self.assertEqual(STAGER.direct_children(), [])

    def faulted_waitpid(self, chosen):
        """Answer « nothing reaped » once, leaving the child for the next round."""
        real, faults = os.waitpid, []

        def waitpid(pid, options):
            if not faults and chosen(pid):
                faults.append(pid)
                return 0, 0
            return real(pid, options)

        return mock.patch.object(STAGER.os, "waitpid", waitpid)

    def test_an_unconfirmed_adopted_reap_is_debt_and_then_refused(self):
        code = (
            "import os, time\nif os.fork() == 0:\n    os.setsid(); os._exit(0)\ntime.sleep(0.3)\n"
        )
        with self.faulted_waitpid(lambda pid: pid != self.spawned[0].pid):
            self.refused_run("Native adopted child retirement refused.", code)
        self.assertEqual(self.stderr.getvalue(), PENDING)

    def test_an_unconfirmed_leader_reap_is_refused(self):
        with self.faulted_waitpid(lambda pid: True):
            self.refused_run("Native leader retirement refused.")
        self.assertEqual(self.stderr.getvalue(), PENDING)

    def census_faults(self, count):
        """Hide the leader from the child census the first times after the spawn."""
        real, left = STAGER.direct_children, [count]

        def children():
            if self.spawned and left[0]:
                left[0] -= 1
                return []
            return real()

        self.patch("direct_children", children)

    def test_debt_is_announced_once_and_retried_after_a_short_pause(self):
        self.census_faults(3)
        self.refused_run(LOST)
        self.assertEqual(self.stderr.getvalue(), PENDING)
        self.assertGreaterEqual(len(self.clock.pauses), 3)
        self.assertTrue(all(0 < pause <= 0.05 for pause in self.clock.pauses))

    def test_retirement_debt_does_not_replace_an_earlier_refusal(self):
        self.census_faults(1)

        def expire():
            self.clock.now += 1000

        self.after_spawn = expire
        self.refused_run(LATE)

    def test_reading_is_polled_briefly_and_never_past_the_deadline(self):
        real = STAGER.selectors.DefaultSelector
        waits = []

        def selector():
            made = real()
            select = made.select
            made.select = lambda timeout: waits.append(timeout) or select(timeout)
            return made

        with mock.patch.object(STAGER.selectors, "DefaultSelector", selector):
            self.run_code("print()", budget_seconds=30)
            self.assertTrue(waits and all(0 <= wait <= 0.05 for wait in waits), waits)
            waits.clear()
            self.run_code("print()", budget_seconds=0.01)
        self.assertTrue(waits and all(abs(wait - 0.01) < 1e-6 for wait in waits), waits)

    def test_a_cancellation_is_obeyed_well_before_the_deadline(self):
        self.patch("time", time)
        started = time.monotonic()
        self.refused_run(
            LATE,
            f"import os,signal,time; os.kill(os.getppid(), {int(signal.SIGTERM)}); time.sleep(30)",
            budget_seconds=25,
        )
        self.assertLess(time.monotonic() - started, 12)


class Deadline(Owner):
    def test_a_budget_already_spent_starts_nothing(self):
        self.refused_run("Native packaging deadline refused.", budget_seconds=0)
        self.assertEqual(self.spawned, [])

    def test_a_command_has_twenty_seconds_unless_told_otherwise(self):
        def expire():
            self.clock.now += 20

        self.after_spawn = expire
        self.refused_run(LATE)

    def test_a_command_is_late_at_the_deadline_itself(self):
        def expire():
            self.clock.now += 5

        self.after_spawn = expire
        self.refused_run(LATE, budget_seconds=5)

    def test_a_success_inside_the_stage_deadline_is_returned(self):
        self.patch("_STAGE_DEADLINE", self.clock.now + 100)
        self.assertEqual(self.run_code("print(2, end='')"), "2")

    def test_a_success_that_lands_on_the_stage_deadline_is_refused(self):
        self.patch("_STAGE_DEADLINE", self.clock.now + 5)
        real = STAGER.selectors.DefaultSelector
        clock = self.clock

        def selector():
            made = real()
            close = made.close

            def closing():
                clock.now = STAGER._STAGE_DEADLINE
                close()

            made.close = closing
            return made

        with (
            mock.patch.object(STAGER.selectors, "DefaultSelector", selector),
            self.assertRaises(STAGER.RuntimeRefused) as caught,
        ):
            self.run_code("pass")
        self.assertTrue(str(caught.exception).startswith("Native packaging command refused: "))


class Cleanup(Owner):
    def broken_restore(self):
        real = STAGER.subreaper

        def subreaper(enabled=None):
            if enabled == 0 and self.spawned:
                raise STAGER.RuntimeRefused("restore")
            return real(enabled)

        self.patch("subreaper", subreaper)

    def test_a_resource_that_cannot_be_restored_refuses_the_result(self):
        self.broken_restore()
        self.refused_run("Native command resource cleanup refused.")
        self.assertEqual(self.stderr.getvalue(), CLEANUP)

    def test_cleanup_debt_does_not_replace_the_deadline_refusal(self):
        self.broken_restore()

        def expire():
            self.clock.now += 1000

        self.after_spawn = expire
        self.refused_run(LATE)
        self.assertEqual(self.stderr.getvalue(), CLEANUP)

    def test_missing_child_ownership_is_reported_alone(self):
        unavailable = "Native child ownership unavailable."
        native = SimpleNamespace(prctl=mock.Mock(return_value=-1))
        with mock.patch.object(STAGER.ctypes, "CDLL", return_value=native):
            self.refused_run(unavailable)
        self.assertEqual(self.stderr.getvalue(), "")
        self.assertEqual(self.spawned, [])

    def test_without_child_ownership_no_process_is_killed(self):
        others = []
        self.addCleanup(lambda: [(p.kill(), p.wait()) for p in others])

        def subreaper(enabled=None):
            others.append(REAL_POPEN([PYTHON, "-c", "import time; time.sleep(30)"]))
            raise STAGER.RuntimeRefused("unavailable")

        self.patch("subreaper", subreaper)
        self.refused("unavailable", self.run_code, "pass")
        self.assertIsNone(others[0].poll())

    def test_a_census_refusal_comes_before_anything_is_acquired(self):
        real, calls = STAGER.group_live_members, []

        def census(group):
            calls.append(group)
            if len(calls) == 1:
                raise STAGER.RuntimeRefused("census")
            return real(group)

        self.patch("group_live_members", census)
        self.refused_run("census")
        self.assertEqual(self.spawned, [])


class Acquisition(Owner):
    """A spawn that fails after forking: the orphan is retired before returning."""

    def spawn_then_fail(self, code):
        orphans = []

        def popen(*arguments, **options):
            orphans.append(REAL_POPEN([PYTHON, "-c", code]))
            if code == "pass":
                os.waitid(os.P_PID, orphans[0].pid, os.WEXITED | os.WNOWAIT)
            raise OSError("spawn failed")

        patcher = mock.patch.object(STAGER.subprocess, "Popen", popen)
        patcher.start()
        self.addCleanup(patcher.stop)
        return orphans

    def failed_spawn(self):
        with self.assertRaisesRegex(OSError, "^spawn failed$"):
            self.run_code("pass")
        self.assertEqual(STAGER.direct_children(), [])
        self.assertEqual(STAGER.subreaper(), 0)

    def test_a_live_orphan_is_killed_and_reaped(self):
        orphans = self.spawn_then_fail("import time; time.sleep(30)")
        self.failed_spawn()
        self.assertFalse(Path(f"/proc/{orphans[0].pid}").exists())
        self.assertEqual(self.stderr.getvalue(), "")
        self.assertTrue(self.clock.pauses)
        self.assertTrue(all(0 < pause <= 0.05 for pause in self.clock.pauses))

    def test_a_dead_orphan_is_reaped_silently(self):
        self.spawn_then_fail("pass")
        self.failed_spawn()
        self.assertEqual(self.stderr.getvalue(), "")

    def test_an_unconfirmed_orphan_reap_is_announced_once_and_retried(self):
        self.spawn_then_fail("pass")
        real, faults = os.waitpid, []

        def waitpid(pid, options):
            if len(faults) < 2:
                faults.append(pid)
                return 0, 0
            return real(pid, options)

        with mock.patch.object(STAGER.os, "waitpid", waitpid):
            self.failed_spawn()
        self.assertEqual(self.stderr.getvalue(), ACQUISITION)
        # Two unconfirmed rounds, then the round that reaps.
        self.assertEqual(len(self.clock.pauses), 3)


if __name__ == "__main__":
    unittest.main()

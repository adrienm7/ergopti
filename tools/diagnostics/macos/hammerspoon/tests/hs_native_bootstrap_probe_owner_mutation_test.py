# tools/diagnostics/macos/hammerspoon/tests/hs_native_bootstrap_probe_owner_mutation_test.py
"""Refuse a foreign, repeated or unacknowledged native startup owner by name."""

import sys
from pathlib import Path
import signal
import subprocess
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS  # noqa: E402  (the generated projection)

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import hs_native_bootstrap_probe as probe

APP = PRODUCTS["app.file_stem"]
DOMAIN = f"{PRODUCTS['reverse_dns']}.{PRODUCTS['app.slug']}.hammerspoon"
FOREIGN = "Foreign native process debt refuses preference restoration"


class Clock:
    """Time that only moves when the owner sleeps."""

    def __init__(self):
        self.now, self.naps = 100.0, []

    def monotonic(self):
        return self.now

    def sleep(self, seconds):
        self.naps.append(seconds)
        if len(self.naps) > 200:
            raise AssertionError("waited without bound")
        self.now += seconds


class Case(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.app = self.root / f"{APP}.app"
        self.live = []
        self.launchers = []
        self.owner = probe.NativeStartupBootstrap(
            self.app, self.root, DOMAIN, self.processes, lambda *a, **k: None
        )

    def processes(self, executable):
        if executable == self.app / f"Contents/MacOS/{APP}":
            return list(self.launchers)
        return list(self.live)

    def refused(self, message, action, kind=ValueError):
        with self.assertRaises(kind) as caught:
            action()
        self.assertEqual(str(caught.exception), message)


class Identity(Case):
    def receipt(self, phase="ready", **changes):
        value = dict(
            self.owner.identity,
            schema_version=1,
            contract="hs.startup.native-feature",
            phase=phase,
            pid=1,
        )
        if phase == "settled":
            value.update(complete=True, cleanup_acknowledged=True, errors=[])
        value.update(changes)
        return value

    def admit(self, receipt, phase="ready"):
        return self.owner.validate_owner(receipt, phase)

    def test_every_launch_has_its_own_nonce(self):
        self.assertRegex(self.owner.nonce, "^[0-9a-f]{32}$")

    def test_each_refusal_is_named(self):
        self.live = [1]
        self.assertEqual(self.admit(self.receipt()), 1)
        self.refused(
            "The native startup identity has incomplete fields",
            lambda: self.admit(self.receipt(extra=1)),
        )
        self.refused(
            "The native startup identity differs: nonce",
            lambda: self.admit(self.receipt(nonce="x")),
        )
        self.refused(
            "The native startup feature did not settle its exact owners",
            lambda: self.admit(self.receipt("settled", errors=["x"]), "settled"),
        )
        self.launchers = [9]
        self.refused(
            "A managed launcher appeared during standalone feature admission",
            lambda: self.admit(self.receipt()),
        )
        self.launchers = []
        self.owner.pid = 5
        self.refused(
            "The native startup runtime changed after admission",
            lambda: self.admit(self.receipt()),
        )

    def test_only_the_positive_live_process_is_the_owner(self):
        for pid, live in ((0, [0]), (-1, [-1]), (1, [2]), (True, [True])):
            self.live = live
            with self.subTest(pid=pid):
                self.refused(
                    "The native startup runtime is not the exact live owner",
                    lambda value=pid: self.admit(self.receipt(pid=value)),
                )


class Waiting(Case):
    TIMED_OUT = "The native startup receipt timed out or its owner changed"

    def wait(self, clock, timeout=10):
        with mock.patch.object(probe, "time", clock):
            return self.owner.wait_receipt(self.root / "late.json", timeout)

    def arrives(self, clock, after):
        real = clock.sleep

        def sleep(seconds):
            real(seconds)
            if len(clock.naps) == after:
                (self.root / "late.json").write_text('{"a": 1}')

        clock.sleep = sleep
        return clock

    def test_a_receipt_is_awaited_while_the_owner_is_live(self):
        for pid, live in ((None, []), (None, [7]), (7, [7])):
            self.owner.pid, self.live = pid, live
            clock = self.arrives(Clock(), 2)
            with self.subTest(pid=pid, live=live):
                self.assertEqual(self.wait(clock), {"a": 1})
                self.assertEqual(clock.naps, [0.05, 0.05])
            (self.root / "late.json").unlink()

    def test_a_second_or_replaced_owner_ends_the_wait(self):
        for pid, live in ((None, [7, 8]), (7, []), (7, [8]), (7, [7, 8])):
            self.owner.pid, self.live = pid, live
            with self.subTest(pid=pid, live=live):
                self.refused(self.TIMED_OUT, lambda: self.wait(Clock()), RuntimeError)

    def test_the_deadline_itself_is_already_too_late(self):
        clock = Clock()
        clock.sleep = lambda seconds: setattr(clock, "now", clock.now + 10)
        (self.root / "none").write_text("")
        readings = []
        clock.monotonic = lambda: (readings.append(clock.now), clock.now)[1]
        self.refused(self.TIMED_OUT, lambda: self.wait(clock), RuntimeError)
        self.assertEqual(readings, [100.0, 100.0, 110.0])

    def test_a_receipt_read_at_the_deadline_is_refused(self):
        (self.root / "late.json").write_text("{}")
        clock = Clock()
        readings = iter([100.0, 109.0, 110.0])
        clock.monotonic = lambda: next(readings)
        self.refused(
            "The native startup receipt timed out before admission",
            lambda: self.wait(clock),
            RuntimeError,
        )


class Retirement(Case):
    def setUp(self):
        super().setUp()
        self.owner.launch_attempted = True
        self.clock = Clock()
        self.signals = []
        self.dies_on = signal.SIGTERM
        self.after = lambda: None
        self.live = [7]

    def kill(self, pid, number):
        self.signals.append((pid, number, self.clock.now))
        if number == self.dies_on:
            self.live = []

    def retire(self, kill=None):
        with (
            mock.patch.object(probe, "time", self.clock),
            mock.patch.object(probe.os, "kill", kill or self.kill),
        ):
            self.owner.retire()

    def test_nothing_live_needs_no_signal(self):
        self.live = []
        self.retire()
        self.assertEqual(self.signals, [])

    def test_only_the_single_owned_runtime_is_signalled(self):
        for launched, pid, live in (
            (False, None, [7]),
            (True, None, [7, 8]),
            (True, 8, [7]),
        ):
            self.owner.launch_attempted, self.owner.pid, self.live = launched, pid, live
            with self.subTest(launched=launched, pid=pid, live=live):
                self.refused(FOREIGN, self.retire, RuntimeError)
                self.assertEqual(self.signals, [])
        self.owner.launch_attempted, self.owner.pid, self.live = True, 7, [7]
        self.retire()
        self.assertEqual(self.signals, [(7, signal.SIGTERM, 100.0)])

    def test_a_process_already_gone_is_accepted_and_a_successor_is_not(self):
        def gone(pid, number):
            self.live = []
            raise ProcessLookupError

        self.retire(gone)

        def replaced(pid, number):
            self.live = [8]
            raise ProcessLookupError

        self.live = [7]
        self.refused(
            "Native process ownership changed before retirement",
            lambda: self.retire(replaced),
            RuntimeError,
        )

    def test_a_stubborn_process_is_killed_after_two_seconds(self):
        self.dies_on = signal.SIGKILL
        self.retire()
        self.assertEqual([row[1] for row in self.signals], [signal.SIGTERM, signal.SIGKILL])
        self.assertAlmostEqual(self.signals[1][2] - 100.0, 2.0, delta=0.06)
        self.assertEqual(set(self.clock.naps), {0.05})

    def test_a_successor_during_retirement_is_never_killed(self):
        def replaced(pid, number):
            self.signals.append(number)
            self.live = [8]

        self.refused(
            "Native process ownership changed during retirement",
            lambda: self.retire(replaced),
            RuntimeError,
        )
        self.assertEqual(self.signals, [signal.SIGTERM])

    def test_a_process_surviving_the_kill_is_reported_two_seconds_later(self):
        self.dies_on = None
        self.refused(
            "Native process retirement did not acknowledge exact exit", self.retire, RuntimeError
        )
        self.assertAlmostEqual(self.clock.now - self.signals[1][2], 2.0, delta=0.11)

    def test_both_two_second_budgets_end_on_their_last_instant(self):
        self.dies_on = None
        self.clock.sleep = lambda _: setattr(self.clock, "now", self.clock.now + 1.0)
        self.refused(
            "Native process retirement did not acknowledge exact exit", self.retire, RuntimeError
        )
        self.assertEqual((self.signals[1][2], self.clock.now), (102.0, 104.0))

    def test_an_exit_shortly_after_the_kill_is_awaited(self):
        self.dies_on = None
        real = self.clock.sleep

        def sleep(seconds):
            real(seconds)
            if len(self.signals) == 2 and self.clock.now - self.signals[1][2] > 1:
                self.live = []

        self.clock.sleep = sleep
        self.retire()
        self.assertEqual(len(self.signals), 2)
        self.assertEqual(set(self.clock.naps), {0.05})


class Preference(unittest.TestCase):
    KEY = "MJConfigFile"

    def setUp(self):
        self.domain = {"other": 1}
        self.calls = []
        self.codes = {}
        self.ignored = set()
        self.preference = probe.StartupPreference(DOMAIN, self.run_defaults)

    def run_defaults(self, arguments, **options):
        import plistlib

        self.calls.append((arguments, options))
        command = arguments[1]
        if command == "export":
            return subprocess.CompletedProcess(arguments, 0, plistlib.dumps(self.domain), b"")
        if command not in self.ignored:
            if command == "write":
                self.domain[arguments[3]] = arguments[5]
            elif command == "import":
                self.domain.update(plistlib.loads(options["input"]))
            else:
                self.domain.pop(arguments[3], None)
        return subprocess.CompletedProcess(arguments, self.codes.get(command, 0), b"", b"")

    def commands(self, name):
        return [(args, opts) for args, opts in self.calls if args[1] == name]

    def refused(self, message):
        with self.assertRaises(RuntimeError) as caught:
            self.preference.restore()
        self.assertEqual(str(caught.exception), message)

    UNACKNOWLEDGED = "The native startup preference did not acknowledge restoration"

    def test_a_restore_without_publication_touches_nothing(self):
        self.preference.restore()
        self.assertEqual(self.calls, [])

    def test_publication_and_restoration_commands(self):
        self.preference.configure("/x/init.lua")
        ((write, options),) = self.commands("write")
        self.assertEqual(
            write,
            ["/usr/bin/defaults", "write", DOMAIN, self.KEY, "-string", "/x/init.lua"],
        )
        self.assertEqual(options, {"capture_output": True, "timeout": 10})
        with self.assertRaisesRegex(RuntimeError, "already has an owner$"):
            self.preference.configure("/x/init.lua")
        self.preference.restore()
        ((imported, options),) = self.commands("import")
        self.assertEqual(imported, ["/usr/bin/defaults", "import", DOMAIN, "-"])
        self.assertIs(options["capture_output"], True)
        ((deleted, options),) = self.commands("delete")
        self.assertIs(options["capture_output"], True)
        self.assertEqual(self.domain, {"other": 1})

    def test_a_key_already_back_or_gone_is_accepted(self):
        for original, current in (("old", "old"), (None, None)):
            self.setUp()
            if original:
                self.domain[self.KEY] = original
            self.preference.configure("/x/init.lua")
            self.domain.pop(self.KEY)
            if current:
                self.domain[self.KEY] = current
            with self.subTest(original=original):
                self.preference.restore()
                self.assertEqual(self.domain.get(self.KEY), original)

    def test_every_unacknowledged_restoration_is_refused(self):
        for original, codes, ignored in (
            (None, {"import": 1}, set()),
            (None, {"delete": 1}, set()),
            ("old", {}, {"import"}),
        ):
            self.setUp()
            if original:
                self.domain[self.KEY] = original
            self.preference.configure("/x/init.lua")
            self.codes, self.ignored = codes, ignored
            with self.subTest(codes=codes, ignored=ignored):
                self.refused(self.UNACKNOWLEDGED)


if __name__ == "__main__":
    unittest.main()

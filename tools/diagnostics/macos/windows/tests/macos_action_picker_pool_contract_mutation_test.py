#!/usr/bin/env python3
# tools/diagnostics/macos/windows/tests/macos_action_picker_pool_contract_mutation_test.py
"""Log, supervision and retirement rules shared by the native pool receivers."""

import importlib.util
import json
import sys
import tempfile
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import rel

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

DIAGNOSTICS = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(DIAGNOSTICS))

LOGS = ("launch.stdout", "launch.stderr", "console.txt")
FAILURE_WORDS = (
    "an error here",
    "Exception",
    "ERRRUN",
    "x NOREF/REFNIL",
    "C stack overflow",
    "NSInvalidArgumentException raised",
    "Assertion Failure",
)
SRC = rel("ergoptia.macos").removesuffix("macos")


def load(name):
    """Load one macOS diagnostic under its own module name, whatever its subject folder."""
    (source,) = (DIAGNOSTICS / "macos").glob(f"*/{name}.py")
    spec = importlib.util.spec_from_file_location(name, source)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class Clock:
    def __init__(self, on_sleep=None):
        self.now, self.naps, self.on_sleep = 100.0, [], on_sleep

    def monotonic(self):
        return self.now

    def sleep(self, seconds):
        self.naps.append(seconds)
        self.now += seconds
        if self.on_sleep:
            self.on_sleep(len(self.naps))


class SupervisionContract:
    """Rules common to one private-observer receiver. Subclasses supply literals."""

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()

    def logs(self, folder=None):
        folder = folder or self.root
        for name in LOGS:
            (folder / name).write_text("quiet errors_total=0\n", encoding="utf-8")
        return folder

    def refused(self, message, action):
        with self.assertRaises(ValueError) as caught:
            action()
        self.assertEqual(str(caught.exception), message)

    # Logs

    def test_log_rules(self):
        check = self.probe.check_logs
        self.logs()
        check(self.root)
        for name in LOGS:
            path = self.root / name
            path.unlink()
            self.refused(self.message("missing") + name, lambda: check(self.root))
            path.symlink_to(self.root / "elsewhere")
            (self.root / "elsewhere").write_text("")
            self.refused(self.message("missing") + name, lambda: check(self.root))
            path.unlink()
            path.write_bytes(b"a" * (1024 * 1024))
            check(self.root)
            path.write_bytes(b"a" * (1024 * 1024 + 1))
            self.refused(
                self.message("oversized") + self.oversized_suffix(name), lambda: check(self.root)
            )
            for word in FAILURE_WORDS:
                path.write_text("ok\n" + word + "\n", encoding="utf-8")
                self.refused(self.message("failure") + name, lambda: check(self.root))
            path.write_text("")

    def oversized_suffix(self, name):
        return ""

    # Supervision

    def group(self, exits=()):
        answers = list(exits)
        return SimpleNamespace(
            process=SimpleNamespace(pid=711),
            observe_exit=lambda: answers.pop(0) if answers else None,
        )

    def publish(self, folder, value=None, size=None):
        text = json.dumps(value or self.receipt())
        if size is not None:
            text += " " * (size - len(text.encode()))
        (folder / "result.json").write_text(text, encoding="utf-8")

    def supervise(self, group=None, unchanged=None, clock=None, **options):
        clock = clock or Clock()
        with mock.patch.object(self.probe, "time", clock):
            return self.probe.supervise(
                group or self.group(),
                self.root,
                "1.1.1",
                "n" * 32,
                "a" * 40,
                "arm64",
                "b" * 64,
                unchanged or (lambda: None),
                **options,
            )

    def test_supervision_returns_the_receipt_after_a_second_live_interval(self):
        self.logs()
        self.publish(self.root, size=self.result_bound)
        steps, clock = [], Clock()
        result = self.supervise(unchanged=lambda: steps.append(len(clock.naps)), clock=clock)
        self.assertEqual(
            result,
            {
                "native_execution": "executed",
                "native_process_observed": True,
                "result": self.receipt(),
            },
        )
        self.assertEqual(clock.naps, [0.5])
        self.assertEqual(steps, [0, 1])

    def test_supervision_waits_for_the_receipt_within_its_default_deadline(self):
        self.logs()
        clock = Clock(lambda count: count == 3 and self.publish(self.root))
        self.supervise(clock=clock)
        self.assertEqual(clock.naps, [0.05, 0.05, 0.05, 0.5])
        (self.root / "result.json").unlink()
        clock = Clock()
        clock.sleep = lambda seconds: setattr(clock, "now", clock.now + self.deadline / 2)
        sleeps = []
        clock.monotonic = lambda: (sleeps.append(clock.now), clock.now)[1]
        self.refused(self.message("deadline"), lambda: self.supervise(clock=clock))
        # Start, then one reading per loop: the second half reaches the deadline.
        self.assertEqual(sleeps, [100.0, 100.0, 100.0 + self.deadline / 2, 100.0 + self.deadline])

    def test_supervision_refusals(self):
        self.logs()
        self.publish(self.root)
        self.refused(self.message("exited"), lambda: self.supervise(self.group([0])))
        self.refused(self.message("exited_after"), lambda: self.supervise(self.group([None, 0])))
        self.publish(self.root, size=self.result_bound + 1)
        self.refused(self.message("redirected"), self.supervise)
        real = self.root / "real.json"
        self.publish(self.root)
        (self.root / "result.json").rename(real)
        (self.root / "result.json").symlink_to(real)
        self.refused(self.message("redirected"), self.supervise)
        (self.root / "result.json").unlink()

    def test_receipt_or_logs_changed_during_the_second_interval(self):
        path = self.root / "result.json"

        def appended(_):
            path.write_bytes(path.read_bytes() + b"\n")

        def linked(_):
            path.rename(self.root / "moved")
            path.symlink_to(self.root / "moved")

        for change in (appended, linked):
            self.logs()
            self.publish(self.root)
            self.refused(self.message("changed"), lambda: self.supervise(clock=Clock(change)))
            path.unlink()
        self.publish(self.root)
        late = Clock(lambda _: (self.root / "console.txt").write_text("error"))
        self.refused(self.message("failure") + "console.txt", lambda: self.supervise(clock=late))
        self.logs()
        (self.root / "console.txt").write_text("error")
        self.refused(self.message("failure") + "console.txt", self.supervise)

    # Retirement

    def retirement(self):
        return {
            "status": "ok",
            "native_execution": "executed",
            "native_process_observed": True,
            "operation_error": None,
            "cleanup_errors": [],
            "native_owner": {
                "closed": True,
                "reservation_lost": False,
                "live_group_members": [],
                "worker_pid": 711,
                "group_id": 711,
            },
        }

    def test_retirement_needs_every_owner_and_observation_fact(self):
        self.assertEqual(self.probe.validate_retirement(self.retirement()), 711)
        one = self.retirement()
        one["native_owner"].update(worker_pid=1, group_id=1)
        self.assertEqual(self.probe.validate_retirement(one), 1)
        owner = (
            {"closed": 1},
            {"reservation_lost": None},
            {"live_group_members": [9]},
            {"worker_pid": True, "group_id": True},
            {"worker_pid": 0, "group_id": 0},
            {"group_id": 712},
            {"group_id": 711.0},
        )
        for change in owner:
            receipt = self.retirement()
            receipt["native_owner"].update(change)
            with self.subTest(change=change):
                self.refused(self.message("owner"), lambda: self.probe.validate_retirement(receipt))
        receipt = self.retirement()
        receipt["native_owner"] = None
        self.refused(self.message("owner"), lambda: self.probe.validate_retirement(receipt))
        for change in (
            {"status": "error"},
            {"native_execution": "unexecuted"},
            {"native_process_observed": 1},
            {"operation_error": ""},
            {"cleanup_errors": ["x"]},
        ):
            receipt = {**self.retirement(), **change}
            with self.subTest(change=change):
                self.refused(
                    self.message("incomplete"), lambda: self.probe.validate_retirement(receipt)
                )

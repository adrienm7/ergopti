# tools/diagnostics/native_global_switcher/native_controller_owner_mutation_test.py
"""Exact refusal, latch and evidence controls; capabilities are controlled fakes."""

import tempfile
from pathlib import Path
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from native_controller_owner import ProbeControllerOwner
from test_native_controller_owner import Capsule


class OwnerMutations(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.scratch = Path(directory.name)
        self.native = object()
        self.acquisitions = []
        self.owner = ProbeControllerOwner(
            self.native, SimpleNamespace(acquire_owned=self.acquire), self.scratch
        )

    def acquire(self, arguments, native, register, **options):
        self.assertIs(native, self.native)
        capability = Capsule(101 + len(self.acquisitions))
        self.acquisitions.append((arguments, options, capability))
        register(capability)
        return capability

    def settled_receipt(self, status="observed"):
        return {
            "coverage": "isolated_fixture_only",
            "hs_pid": self.owner.hs.process.pid,
            "status": status,
            "cleanup_debt": False,
            "tasks_retired": True,
            "tap_retired": True,
            "timer_retired": True,
            "session_retired": True,
        }

    def test_initial_state_is_unlatched(self):
        self.assertEqual(self.owner.capabilities, [])
        self.assertIsNone(self.owner.hs)
        self.assertIs(self.owner.cancel_requested, False)
        self.assertIsNone(self.owner.pending_reason)
        self.assertIs(self.owner.qualification_refused, False)

    def test_cancel_reports_marker_outcome_and_reason(self):
        self.assertIs(self.owner.request_cancel("why"), True)
        self.assertEqual(self.owner.pending_reason, "why")
        self.assertIs(self.owner.cancel_requested, True)
        self.assertIs(self.owner.qualification_refused, False)
        self.assertIs(self.owner.request_cancel("again"), True)
        with patch.object(Path, "touch", side_effect=OSError("no")):
            self.assertIs(self.owner.request_cancel("third"), False)
        self.assertEqual(self.owner.pending_reason, "cancel_marker_refused")
        self.assertIs(self.owner.qualification_refused, True)

    def test_roles_options_and_refusals_of_acquisition(self):
        adopted = []
        first = self.owner.acquire("build_tool", ["a"], stdout=1)
        second = self.owner.acquire_external(["b"], self.native, adopted.append, stderr=2)
        self.assertEqual(
            self.owner.capabilities, [("build_tool", first), ("inventory_tool", second)]
        )
        self.assertEqual(adopted, [second])
        self.assertIsNone(self.owner.hs)
        self.assertEqual([row[1] for row in self.acquisitions], [{"stdout": 1}, {"stderr": 2}])
        with self.assertRaisesRegex(RuntimeError, "^Foreign native owner refused$"):
            self.owner.acquire_external(["c"], object(), adopted.append)
        self.owner.request_cancel("stop")
        message = "^Acquisition refused after controller cancellation$"
        with self.assertRaisesRegex(RuntimeError, message):
            self.owner.acquire("build_tool", ["c"])
        with self.assertRaisesRegex(RuntimeError, message):
            self.owner.acquire_external(["c"], self.native, adopted.append)
        self.assertEqual(len(self.acquisitions), 2)

    def test_settlement_predicate_is_an_exact_boolean(self):
        self.assertIs(self.owner.hammerspoon_is_physically_settled(None), True)
        self.owner.acquire("hammerspoon", ["a"])
        for status in ("observed", "refused", "blocked_accessibility"):
            receipt = self.settled_receipt(status)
            self.assertIs(self.owner.hammerspoon_is_physically_settled(receipt), True)
        for change in (
            {"status": "pending"},
            {"coverage": "x"},
            {"hs_pid": 1},
            {"hs_pid": 101.0},
        ):
            receipt = dict(self.settled_receipt(), **change)
            self.assertIs(self.owner.hammerspoon_is_physically_settled(receipt), False)
        self.assertIs(self.owner.hammerspoon_is_physically_settled(None), False)

    def test_unsettled_hammerspoon_holds_only_input_roles(self):
        hs = self.owner.acquire("hammerspoon", ["a"])
        first = self.owner.acquire("fixture_a", ["a"])
        second = self.owner.acquire("fixture_b", ["a"])
        tool = self.owner.acquire("build_tool", ["a"])
        self.assertIs(self.owner.retirement_step(None), False)
        self.assertEqual((hs.calls, first.calls, second.calls, tool.calls), (0, 0, 0, 1))

    def test_reaped_capability_is_never_settled_twice(self):
        tool = self.owner.acquire("build_tool", ["a"])
        self.assertIs(self.owner.retirement_step(None), True)
        self.assertIs(self.owner.retirement_step(None), True)
        self.assertEqual(tool.calls, 1)
        self.assertIsNone(self.owner.pending_reason)

    def test_retirement_refusal_is_named_for_both_false_and_exception(self):
        tool = self.owner.acquire("build_tool", ["a"])
        for failure in (False, KeyboardInterrupt()):
            self.owner.pending_reason = None
            tool.refusal = failure
            self.assertIs(self.owner.retirement_step(None), False)
            self.assertEqual(self.owner.pending_reason, "native_group_retirement_refused")

    def run_loop(self, read, current, publish=lambda _: None, pause=None):
        """Drive the retirement loop with a pause that releases the blocked capsule."""
        pauses = []

        def default_pause(seconds):
            pauses.append(seconds)
            tool.refusal = None

        tool = self.owner.acquire("build_tool", ["a"])
        tool.refusal = False
        reasons = []
        original = self.owner.request_cancel

        def recording(reason):
            reasons.append(reason)
            return original(reason)

        self.owner.request_cancel = recording
        result = self.owner.retire_until_settled(read, current, publish, pause or default_pause)
        return result, reasons, pauses

    def test_clean_loop_requests_no_cancellation_and_paces_retries(self):
        result, reasons, pauses = self.run_loop(lambda: "receipt", lambda: True)
        self.assertEqual(result, "receipt")
        self.assertEqual(reasons, [])
        self.assertEqual(pauses, [0.05])
        self.assertIs(self.owner.qualification_refused, False)

    def test_throwing_receipt_reader_disqualifies(self):
        def read():
            raise KeyboardInterrupt()

        result, reasons, _ = self.run_loop(read, lambda: True)
        self.assertIsNone(result)
        self.assertEqual(set(reasons), {"receipt_read_refused"})
        self.assertIs(self.owner.qualification_refused, True)

    def test_unsettled_runtime_requests_cooperative_cleanup(self):
        self.owner.acquire("hammerspoon", ["a"])
        receipts = [None]
        result, reasons, _ = self.run_loop(
            lambda: receipts[0],
            lambda: True,
            publish=lambda _: receipts.__setitem__(0, self.settled_receipt()),
        )
        self.assertIn("native_cleanup_pending", reasons)
        self.assertEqual(result["status"], "observed")

    def test_settled_runtime_does_not_cancel(self):
        self.owner.acquire("hammerspoon", ["a"])
        receipt = self.settled_receipt()
        _, reasons, _ = self.run_loop(lambda: receipt, lambda: True)
        self.assertEqual(reasons, [])

    def test_revoked_or_truthy_or_throwing_source_check_cancels(self):
        def boom():
            raise KeyboardInterrupt()

        for current in (lambda: False, lambda: 1, boom):
            self.setUp()
            _, reasons, _ = self.run_loop(lambda: None, current)
            self.assertEqual(set(reasons), {"source_pins_revoked"})

    def test_publish_and_pause_refusals_disqualify(self):
        def publish(_):
            raise KeyboardInterrupt()

        _, reasons, _ = self.run_loop(lambda: None, lambda: True, publish=publish)
        self.assertEqual(reasons, ["evidence_publish_refused"])
        self.assertIs(self.owner.qualification_refused, True)
        self.setUp()

        def pause(_):
            for _role, capability in self.owner.capabilities:
                capability.refusal = None
            raise KeyboardInterrupt()

        _, reasons, _ = self.run_loop(lambda: None, lambda: True, pause=pause)
        self.assertEqual(reasons, ["controller_pause_refused"])
        self.assertIs(self.owner.qualification_refused, True)

    def test_receipts_pair_each_role_with_its_native_receipt(self):
        self.owner.acquire("build_tool", ["a"])
        self.assertEqual(
            self.owner.receipts(),
            [{"role": "build_tool", "native": {"worker_pid": 101, "closed": False}}],
        )


if __name__ == "__main__":
    unittest.main(verbosity=2)

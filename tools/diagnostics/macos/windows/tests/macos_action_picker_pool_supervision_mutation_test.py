#!/usr/bin/env python3
# tools/diagnostics/macos/windows/tests/macos_action_picker_pool_supervision_mutation_test.py
"""Refuse a bad first observation in the three controller-pool supervisions.

A receipt or a log that is bad when first seen is refused on the spot: the
later live interval must not get a chance to erase what was observed.
"""

import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
import macos_action_picker_pool_mutation_test as action
import macos_layout_manager_pool_mutation_test as layout
import macos_permission_dialog_pool_mutation_test as permission

RECEIVERS = (action.ActionPicker, layout.LayoutManager, permission.PermissionDialog)


class FirstObservation(unittest.TestCase):
    """One refusal per receiver, before any second interval."""

    def observe(self, contract, receipt_value, dirty):
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            contract.logs(folder)
            if dirty:
                (folder / "console.txt").write_text("error\n", encoding="utf-8")
            contract.publish(folder, receipt_value)
            naps = []

            def sleep(seconds):
                naps.append(seconds)
                # The log is cleared before anything can read it a second time.
                contract.logs(folder)

            clock = SimpleNamespace(monotonic=lambda: 0.0, sleep=sleep)
            group = SimpleNamespace(process=SimpleNamespace(pid=711), observe_exit=lambda: None)
            unchanged = mock.Mock()
            with mock.patch.object(contract.probe, "time", clock):
                with self.assertRaises(ValueError) as caught:
                    contract.probe.supervise(
                        group, folder, "1.1.1", "n" * 32, "a" * 40, "arm64", "b" * 64, unchanged
                    )
            self.assertEqual(naps, [])
            unchanged.assert_not_called()
            return str(caught.exception)

    def test_a_receipt_with_a_wrong_fact_is_refused_when_first_read(self):
        for receiver in RECEIVERS:
            contract = receiver("setUp")
            value = contract.receipt()
            value["same_ucc_exact"] = False
            with self.subTest(label=contract.label):
                self.assertEqual(
                    self.observe(contract, value, dirty=False),
                    f"{contract.label} native identity or measurement differs: same_ucc_exact",
                )

    def test_a_native_failure_logged_before_admission_is_refused_at_once(self):
        for receiver in RECEIVERS:
            contract = receiver("setUp")
            with self.subTest(label=contract.label):
                self.assertEqual(
                    self.observe(contract, contract.receipt(), dirty=True),
                    f"{contract.label} native runtime failure in console.txt",
                )


if __name__ == "__main__":
    unittest.main()

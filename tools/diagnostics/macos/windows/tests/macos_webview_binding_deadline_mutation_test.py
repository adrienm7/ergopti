#!/usr/bin/env python3
# tools/diagnostics/macos/windows/tests/macos_webview_binding_deadline_mutation_test.py
"""A receipt that is still missing when the deadline is reached is refused."""

import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
import macos_action_picker_pool_mutation_test as pool

binding = pool.load("macos_webview_binding")


class Deadline(unittest.TestCase):
    """The default deadline is 60 seconds, and reaching it is already too late."""

    def test_the_sixtieth_second_is_the_last_reading(self):
        for function, message in (
            (binding.supervise, "Native binding observation exceeded its deadline"),
            (binding.supervise_raw, "Raw native observation exceeded its deadline"),
        ):
            clock = pool.Clock()
            naps = []

            def sleep(seconds, clock=clock, naps=naps):
                naps.append(seconds)
                if len(naps) > 1:
                    raise AssertionError("waited past the deadline")
                clock.now += 60

            clock.sleep = sleep
            group = SimpleNamespace(process=SimpleNamespace(pid=711), observe_exit=lambda: None)
            with (
                self.subTest(message=message),
                mock.patch.object(binding, "time", clock),
                mock.patch.object(Path, "exists", lambda _: False),
            ):
                with self.assertRaises(ValueError) as caught:
                    function(group, Path("/nowhere"), "1.1.1", "n" * 32, "a" * 40, lambda: None)
                self.assertEqual(str(caught.exception), message)
                self.assertEqual(naps, [0.05])


if __name__ == "__main__":
    unittest.main()

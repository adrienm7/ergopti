#!/usr/bin/env python3
# tools/diagnostics/macos/text-input/macos_tsm_refusal_order_mutation_test.py
"""An unanswered message before a refusal is seen, whatever their texts share."""

import importlib.util
import unittest
from pathlib import Path

SOURCE = Path(__file__).resolve().parent / "macos_tsm_refusal.py"
SPEC = importlib.util.spec_from_file_location("macos_tsm_refusal", SOURCE)
tsm = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(tsm)

REFUSAL = "Native selection was not observed before the fixture deadline"
MESSAGE = (
    "TSMSendMessageToUIServer: CFMessagePortSendRequest FAILED(-1) "
    "to send to port com.apple.tsm.uiserver"
)


class Order(unittest.TestCase):
    def test_a_refusal_repeating_the_start_of_an_earlier_line_comes_after_it(self):
        receipt = tsm.evaluate(f"{REFUSAL} {MESSAGE}\n{REFUSAL}\n")
        self.assertEqual(receipt["state"], "tsm_uiserver_unanswered")


if __name__ == "__main__":
    unittest.main()

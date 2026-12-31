#!/usr/bin/env python3
# tools/diagnostics/macos/text-input/macos_tsm_refusal_agent_mutation_test.py
"""Only the TextInputMenuAgent service itself describes that agent."""

import importlib.util
import unittest
from pathlib import Path

SOURCE = Path(__file__).resolve().parent / "macos_tsm_refusal.py"
SPEC = importlib.util.spec_from_file_location("macos_tsm_refusal", SOURCE)
tsm = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(tsm)


class AgentService(unittest.TestCase):
    def test_a_service_whose_label_only_ends_like_the_agent_is_not_reported(self):
        snapshot = "\n".join(
            [
                "phase=before at=1",
                "## gui/501/org.example.com.apple.TextInputMenuAgent",
                "  pid = 13",
                "## gui/501/com.apple.TextInputMenuAgent",
                "  state = running",
                "## gui/501/org.example.com.apple.TextInputMenuAgent",
                "  runs = 7",
            ]
        )
        self.assertEqual(tsm.agent_phases(snapshot), [{"phase": "before", "state": "running"}])


if __name__ == "__main__":
    unittest.main()

# tools/diagnostics/macos/hammerspoon/tests/hs_karabiner_config_probe_refusal_mutation_test.py
"""Project each native refusal onto its public code, and nothing else."""

import json
import unittest
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import hs_karabiner_config_probe as probe

LEGACY = "legacy migration context "
CODES = (
    ("karabiner output path must be a non-empty string", "destination_invalid"),
    ("generated config must be a table", "generated_profile_shape"),
    ("generated config must contain profiles", "generated_profile_shape"),
    ("generated managed rules must use one generation token", "generated_token_cohort"),
    ("existing config must be a table", "existing_profile_shape"),
    ("existing config must contain profiles", "existing_profile_shape"),
    (LEGACY + "must be a table", "legacy_context_type"),
    (LEGACY + "requires a shared data directory", "legacy_context_data"),
    (LEGACY + "requires a non-canonical combo set", "legacy_context_combos"),
    (LEGACY + "requires three script-control slots", "legacy_context_slots"),
    (LEGACY + "requires the historical physical-key log path", "legacy_context_log"),
    (LEGACY + "requires static rule anchors", "legacy_context_anchors"),
    ("legacy combo catalogue has a missing or duplicate id", "legacy_combo_identity"),
    ("generated profile 2 must be a table", "generated_profile_shape"),
    ("existing profile 2 must be a table", "existing_profile_shape"),
    ("generated rule 3 must be a table", "generated_rule_type"),
    ("generated rule 3 must contain manipulators", "generated_rule_manipulators"),
    ("generated rule 3 manipulator 4 lacks managed conditions", "generated_conditions_missing"),
    (
        "generated rule 3 manipulator 4 contains an invalid condition",
        "generated_condition_type",
    ),
    (
        "generated rule 3 manipulator 4 contains a foreign runtime condition",
        "generated_condition_cohort",
    ),
    ("existing profile 2 complex_modifications.rules must be a table", "existing_rules_array"),
    (
        "legacy rule fingerprint 2 must have a non-empty description",
        "legacy_fingerprint_description",
    ),
    ("legacy rule fingerprint 2 must be untagged", "legacy_fingerprint_tag"),
    ("legacy rule fingerprint 2 must contain manipulators", "legacy_fingerprint_manipulators"),
    ("legacy rule fingerprint 2 manipulator 3 is malformed", "legacy_fingerprint_graph"),
    ("legacy tap/hold catalogue must be a dense array", "legacy_catalogue_array"),
)
UNCLASSIFIED = "unclassified native error omitted"


class Projection(unittest.TestCase):
    def test_every_producer_message_has_its_own_code(self):
        for detail, code in CODES:
            with self.subTest(detail=detail):
                self.assertEqual(
                    probe.native_failure_error("Native merge refused: " + detail),
                    f"Native merge refused [{code}]",
                )

    def test_only_the_merge_stage_gets_a_merge_code(self):
        for stage in (
            "Native rule build refused",
            "Native publication refused",
            "Owned source restoration refused",
        ):
            with self.subTest(stage=stage):
                self.assertEqual(
                    probe.native_failure_error(stage + ": generated config must be a table"),
                    stage + " (detail omitted)",
                )

    def test_fixed_messages_and_unowned_values(self):
        message = "Equal native JSON values did not become independent trees"
        self.assertEqual(probe.native_failure_error("/a.lua:3: " + message), message)
        for value in (None, 7, "", "private"):
            with self.subTest(value=value):
                self.assertEqual(probe.native_failure_error(value), UNCLASSIFIED)

    def test_nothing_past_the_input_bound_is_read(self):
        message = "The actual merge source receipt differs"
        prefix = ":1: "
        padding = "p" * (2048 - len(prefix) - len(message))
        self.assertEqual(probe.native_failure_error(padding + prefix + message), message)
        self.assertEqual(probe.native_failure_error("p" + padding + prefix + message), UNCLASSIFIED)

    def summary(self, errors, variants):
        value = dict.fromkeys(probe.NATIVE_FAILURE_FLAGS, True)
        value.update(errors=errors, variants=variants)
        return json.loads(probe.native_failure_summary(value))

    def test_uncountable_observations_are_marked_invalid(self):
        for errors in ({"a": 1}, 7):
            with self.subTest(errors=errors):
                summary = self.summary(errors, {"a": 1})
                self.assertEqual(
                    (
                        summary["error_count"],
                        summary["errors"],
                        summary["errors_omitted"],
                        summary["variant_count"],
                    ),
                    ("invalid", [], "invalid", "invalid"),
                )

    def test_nothing_is_reported_omitted_below_the_error_bound(self):
        self.assertEqual(self.summary(["x"], [])["errors_omitted"], 0)


if __name__ == "__main__":
    unittest.main()

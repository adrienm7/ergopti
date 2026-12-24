# tools/diagnostics/hs_karabiner_config_probe_test.py
"""Reject altered native graphs, incomplete cohorts and changed private sources."""

import copy
import json
from pathlib import Path
import tempfile
import unittest
from unittest import mock

import hs_karabiner_config_probe as probe
import hs_native_bootstrap_probe as bootstrap

NONCE = "a" * 32
EXECUTABLE = probe.INSTALLED_EXECUTABLE
DOMAIN = "fr.ergopti.ergoptia.hammerspoon"


def graph():
    """Declare an independent published graph, including every condition witness."""
    config = {
        "profiles": [
            {
                "complex_modifications": {"rules": []},
                "devices": [{"identifiers": {"is_keyboard": True}, "simple_modifications": []}],
                "name": "Default profile",
                "selected": True,
                "virtual_hid_keyboard": {"country_code": 0, "keyboard_type_v2": "ansi"},
            }
        ]
    }
    rules = config["profiles"][0]["complex_modifications"]["rules"]
    for mode, value in (("normal", 1), ("pause", 2)):
        rules.append(
            {
                "description": f"[ErgoptiPlus managed:{NONCE}:{mode}] fixture",
                "manipulators": [
                    {
                        "type": "basic",
                        "from": {"key_code": "a"},
                        "to": [{"key_code": "b"}],
                        "conditions": [
                            {
                                "type": "variable_if",
                                "name": "ergopti_mode_" + NONCE,
                                "value": value,
                            },
                            {"type": "variable_if", "name": "ergopti_revoked_" + NONCE, "value": 0},
                        ],
                    }
                    for _ in range(30)
                ],
            }
        )
    return config


def receipt():
    """Provide all eight independently declared preset and switch observations."""
    variants = []
    for preset in ("default", "recommended"):
        for tap_holds in (False, True):
            for combinations in (False, True):
                variants.append(
                    {
                        "preset": preset,
                        "tap_holds": tap_holds,
                        "combinations": combinations,
                        "config": graph(),
                        "repeated_unchanged": True,
                        "elapsed_ms": 1200 + len(variants),
                    }
                )
    return {
        "schema_version": 1,
        "contract": "karabiner.build-publish",
        "nonce": NONCE,
        "pid": 42,
        "executable": str(EXECUTABLE),
        "bundle_id": DOMAIN,
        "version": "1.1.1",
        "publication_scope": "private-file-only",
        "complete": True,
        "lease_initialized": False,
        "private_source_restored": True,
        "codec_independent": True,
        "native_equal_values_shared": True,
        "variants": variants,
        "errors": [],
    }


class NativeReceiptTests(unittest.TestCase):
    """A native pass flag cannot replace measured conditions or preserved profiles."""

    def judge(self, value):
        return probe.validate_receipt(value, NONCE, 42, EXECUTABLE, DOMAIN)

    def test_full_graph_still_needs_preference_restoration(self):
        summary = self.judge(receipt())
        self.assertEqual(summary["manipulator_count"], 480)
        with self.assertRaises(ValueError):
            probe.validate_summary(summary)
        summary["preference_restored"] = True
        probe.validate_summary(summary)

    def test_each_identity_and_measured_observation_is_required(self):
        source = receipt()
        for field in source:
            with self.subTest(missing=field):
                changed = copy.deepcopy(source)
                del changed[field]
                with self.assertRaises(ValueError):
                    self.judge(changed)
        for field, replacement in {
            "pid": 43,
            "nonce": "b" * 32,
            "bundle_id": "foreign",
            "version": "0.0.0",
            "publication_scope": "runtime-active",
            "complete": False,
            "lease_initialized": True,
            "private_source_restored": False,
            "codec_independent": False,
            "native_equal_values_shared": False,
            "errors": ["native callback error"],
        }.items():
            with self.subTest(field=field):
                changed = receipt()
                changed[field] = replacement
                with self.assertRaises(ValueError):
                    self.judge(changed)

    def observe_refusal(self, value):
        """Exercise the bootstrap's receipt reader and judge before the privacy owner."""
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "feature.json"
            path.write_text(json.dumps(value))
            with self.assertRaises(ValueError) as caught:
                self.judge(bootstrap.read_receipt(path))
        self.assertIs(type(caught.exception), ValueError)
        self.assertIsNone(caught.exception.__cause__)
        return caught.exception, bootstrap.bounded_refusal(caught.exception)

    def test_incomplete_actual_receipt_exposes_only_admitted_native_failure_evidence(self):
        value = receipt()
        value.update(
            complete=False,
            variants=[],
            errors=[
                "/private/native-source.lua:66: Native rule build refused: "
                "generated rule 3 manipulator 12 has inconsistent managed conditions\n"
                "stack traceback: private-child-argv https://host/path?signature=secret"
            ],
        )
        failure, detail = self.observe_refusal(value)
        self.assertTrue(
            str(failure).startswith("Native Karabiner identity or observation differs: complete")
        )
        self.assertIn("native_failure=", detail)
        summary = json.loads(detail.split("native_failure=", 1)[1])
        self.assertEqual(summary["variant_count"], 0)
        self.assertEqual(summary["variant_expected"], 8)
        self.assertEqual(summary["error_count"], 1)
        self.assertEqual(summary["flags"]["complete"], False)
        self.assertEqual(summary["flags"]["private_source_restored"], True)
        self.assertEqual(
            summary["errors"],
            [
                "Native rule build refused: generated rule 3 manipulator 12 has inconsistent managed conditions"
            ],
        )
        for private in (
            "/private/native-source.lua",
            "private-child-argv",
            "https://host",
            "signature=secret",
        ):
            self.assertNotIn(private, detail)

    def test_actual_publication_refusal_boundaries_expose_only_closed_public_codes(self):
        cases = (
            (
                "generated config must contain exactly one selected profile, found 0",
                "generated_profile_selection",
            ),
            (
                "generated selected profile must contain complex_modifications.rules",
                "generated_complex_rules",
            ),
            ("generated managed rules must be a dense array", "generated_rules_array"),
            ("generated rule 3 lacks an exact managed tag", "generated_rule_tag"),
            (
                "generated rule 3 manipulator 12 contains a foreign managed condition",
                "generated_condition_namespace",
            ),
            (
                "generated rule 3 manipulator 12: private-runtime-reference-error",
                "generated_runtime_references",
            ),
            ("parent preparation failed: private-provider-error", "destination_parent"),
            ("JSON encode failed: private-provider-error", "encode_refused"),
            (
                "owned karabiner.json could not be read: private-provider-error",
                "source_read_refused",
            ),
            ("write failed: private-provider-error", "write_refused"),
        )
        for actual_reason, expected_code in cases:
            with self.subTest(actual_reason=actual_reason):
                value = receipt()
                value.update(
                    complete=False,
                    variants=[],
                    errors=[
                        "/private/native-probe.lua:68: Native publication refused: "
                        + actual_reason
                        + "\nstack traceback: private-child-argv https://host/private?signature=secret"
                    ],
                )
                failure, detail = self.observe_refusal(value)
                self.assertTrue(
                    str(failure).startswith(
                        "Native Karabiner identity or observation differs: complete"
                    )
                )
                summary = json.loads(detail.split("native_failure=", 1)[1])
                self.assertEqual(
                    summary["errors"], [f"Native publication refused [{expected_code}]"]
                )
                self.assertEqual(summary["variant_count"], 0)
                self.assertEqual(summary["variant_expected"], 8)
                self.assertEqual(summary["flags"]["complete"], False)
                self.assertEqual(summary["flags"]["lease_initialized"], False)
                self.assertEqual(summary["flags"]["private_source_restored"], True)
                self.assertLessEqual(len(detail), 2048)
                for private in (
                    "/private/",
                    "private-provider",
                    "private-user",
                    "private-child",
                    "https://",
                    "signature=secret",
                ):
                    self.assertNotIn(private, detail)

    def test_publication_reason_codes_require_exact_producer_boundaries(self):
        for text in (
            "private-user sentence generated managed rules must be a dense array",
            "generated managed rules must be a dense array private-user-suffix",
            "generated rule 9999999 lacks an exact managed tag",
            "generated profile secret must be a table",
        ):
            with self.subTest(text=text):
                value = receipt()
                value.update(complete=False, errors=["Native publication refused: " + text])
                _, detail = self.observe_refusal(value)
                summary = json.loads(detail.split("native_failure=", 1)[1])
                self.assertEqual(summary["errors"], ["Native publication refused (detail omitted)"])
                self.assertNotIn("private-user", detail)
                self.assertNotIn("secret", detail)

    def test_foreign_or_malformed_identity_never_exposes_receipt_failure_details(self):
        for field, replacement in {
            "schema_version": 2,
            "contract": "foreign",
            "nonce": "b" * 32,
            "pid": 43,
            "executable": "/private/foreign",
            "bundle_id": "foreign",
            "version": "0.0.0",
            "publication_scope": "runtime-active",
            "private_extra": "secret",
        }.items():
            with self.subTest(field=field):
                value = receipt()
                value.update(
                    complete=False, errors=["Native publication refused: private-user-contents"]
                )
                value[field] = replacement
                _, detail = self.observe_refusal(value)
                self.assertNotIn("native_failure=", detail)
                self.assertNotIn("Native publication refused", detail)
                self.assertNotIn("private-user-contents", detail)

    def test_failure_summary_omits_unowned_text_and_bounds_actual_error_inventory(self):
        value = receipt()
        value.update(
            complete=False,
            codec_independent="private-flag",
            variants=[{"config": "private-configuration"}],
            errors=[
                "Native publication refused: private-user-contents\r\n::error::injected"
                + " secret " * 1000
                for _ in range(200)
            ],
        )
        _, detail = self.observe_refusal(value)
        self.assertIn("native_failure=", detail)
        summary = json.loads(detail.split("native_failure=", 1)[1])
        self.assertEqual(summary["error_count"], 200)
        self.assertEqual(summary["variant_count"], 1)
        self.assertEqual(summary["flags"]["codec_independent"], "invalid")
        self.assertEqual(summary["errors"], ["Native publication refused (detail omitted)"] * 4)
        self.assertEqual(summary["errors_omitted"], 196)
        self.assertLessEqual(len(detail), 2048)
        for private in (
            "private-user-contents",
            "private-configuration",
            "private-flag",
            "::error::",
            "secret",
        ):
            self.assertNotIn(private, detail)

    def test_malformed_failure_observations_do_not_render_arbitrary_json_values(self):
        for changes in (
            {"errors": {"private-map": "secret"}},
            {"variants": "private-variants", "errors": [None, {"private-map": "secret"}, 7]},
            {"errors": ["unowned private sentence"]},
        ):
            with self.subTest(changes=changes):
                value = receipt()
                value.update(complete=False, **changes)
                _, detail = self.observe_refusal(value)
                self.assertIn("native_failure=", detail)
                self.assertNotIn("private-", detail)
                self.assertNotIn("private sentence", detail)
                self.assertNotIn("secret", detail)
                self.assertLessEqual(len(detail), 2048)

    def test_supplementary_owner_keeps_primary_evidence_after_exact_cleanup(self):
        from hs_native_bootstrap_probe_test import NativeFixture

        with tempfile.TemporaryDirectory() as folder:
            fixture = NativeFixture(Path(folder))
            fixture.feature_mutation = lambda value: value.update(
                complete=False,
                variants=[],
                errors=["Identical native rules were not confirmed unchanged"],
            )
            with self.assertRaises(ValueError) as caught:
                fixture.observe(self, "karabiner_config")
            self.assertIs(type(caught.exception), ValueError)
            self.assertIsNone(caught.exception.__cause__)
            detail = bootstrap.bounded_refusal(caught.exception)
            self.assertIn("Identical native rules were not confirmed unchanged", detail)
            self.assertEqual(fixture.owners, [])
            self.assertEqual(
                fixture.preferences[bootstrap.CONFIG_KEY], fixture.initial[bootstrap.CONFIG_KEY]
            )
            self.assertEqual(fixture.preferences["late-unrelated"], "keep")

    def test_supplementary_cleanup_debt_stays_fatal_with_original_cause(self):
        from hs_native_bootstrap_probe_test import NativeFixture

        with tempfile.TemporaryDirectory() as folder:
            fixture = NativeFixture(Path(folder))
            fixture.feature_mutation = lambda value: value.update(
                complete=False,
                variants=[],
                errors=["Identical native rules were not confirmed unchanged"],
            )
            cleanup = RuntimeError("exact owner retirement refused")
            with mock.patch.object(fixture.owner, "retire", side_effect=cleanup):
                with self.assertRaises(RuntimeError) as caught:
                    fixture.observe(self, "karabiner_config")
            self.assertIs(type(caught.exception), RuntimeError)
            self.assertIs(caught.exception.__cause__, cleanup)
            detail = bootstrap.bounded_refusal(caught.exception)
            self.assertIn("Identical native rules were not confirmed unchanged", detail)
            self.assertIn("cleanup refused: exact owner retirement refused", detail)
            self.assertEqual(fixture.owners, [42])
            self.assertNotEqual(
                fixture.preferences[bootstrap.CONFIG_KEY], fixture.initial[bootstrap.CONFIG_KEY]
            )

    def test_every_variant_carries_its_measured_duration(self):
        for change in (
            lambda variant: variant.pop("elapsed_ms"),
            lambda variant: variant.update(elapsed_ms=-1),
            lambda variant: variant.update(elapsed_ms=1.5),
            lambda variant: variant.update(elapsed_ms=True),
        ):
            value = receipt()
            change(value["variants"][-1])
            with self.assertRaisesRegex(ValueError, "variant"):
                self.judge(value)
        source = Path(probe.__file__).with_name("hs_karabiner_config_native.lua").read_text()
        self.assertIn("elapsed_ms = elapsed_ms", source)
        self.assertIn('record_progress(receipt_path .. ".progress"', source)

    def test_duplicate_or_missing_variant_never_counts_as_full_coverage(self):
        for change in (lambda v: v.pop(), lambda v: v.__setitem__(0, copy.deepcopy(v[1]))):
            value = receipt()
            change(value["variants"])
            with self.assertRaisesRegex(ValueError, "coverage"):
                self.judge(value)

    def test_all_condition_rows_are_judged_including_last_variant_last_manipulator(self):
        for change in (
            lambda rows: rows.append(copy.deepcopy(rows[0])),
            lambda rows: rows[0].__setitem__("value", 2),
            lambda rows: rows[0].__setitem__("value", True),
            lambda rows: rows[1].__setitem__("value", 1),
            lambda rows: rows[1].__setitem__("name", "ergopti_revoked_" + "b" * 32),
            lambda rows: rows.pop(),
        ):
            value = receipt()
            # The final pause rule expects 2; change the earlier normal rule's
            # final manipulator so value=2 is always an actual disagreement.
            rows = value["variants"][-1]["config"]["profiles"][0]["complex_modifications"]["rules"][
                0
            ]["manipulators"][-1]["conditions"]
            change(rows)
            with self.assertRaisesRegex(ValueError, "conditions"):
                self.judge(value)

    def test_nothing_of_the_former_file_survives_the_publication(self):
        former = probe.INITIAL_CONFIG
        for change in (
            lambda config: config.__setitem__("global", former["global"]),
            lambda config: config["profiles"].insert(0, copy.deepcopy(former["profiles"][0])),
            lambda config: config["profiles"][0].__setitem__("selected", 1),
            lambda config: config["profiles"][0]["complex_modifications"].__setitem__(
                "parameters", {"basic.to_if_alone_timeout_milliseconds": 913}
            ),
            lambda config: config["profiles"][0]["complex_modifications"]["rules"].insert(
                0, copy.deepcopy(probe.USER_RULE)
            ),
        ):
            value = receipt()
            change(value["variants"][3]["config"])
            with self.assertRaises(ValueError):
                self.judge(value)

    def test_selected_profile_admits_only_the_owned_virtual_keyboard_form(self):
        # Hosted release run 39153736606 published this exact field and the
        # former key-set check refused it as changed profile metadata.
        for form in probe.VIRTUAL_KEYBOARD_FORMS:
            value = receipt()
            for variant in value["variants"]:
                variant["config"]["profiles"][0]["virtual_hid_keyboard"]["keyboard_type_v2"] = form
            self.assertEqual(self.judge(value)["variant_count"], 8)
        for change in (
            lambda selected: selected.pop("virtual_hid_keyboard"),
            lambda selected: selected.__setitem__("virtual_hid_keyboard", "ansi"),
            lambda selected: selected["virtual_hid_keyboard"].__setitem__(
                "keyboard_type_v2", "jis"
            ),
            lambda selected: selected["virtual_hid_keyboard"].__setitem__("country_code", 1),
            lambda selected: selected.__setitem__("parameters", {}),
            lambda selected: selected["virtual_hid_keyboard"].__setitem__(
                "keyboard_type_v2", "iso"
            ),
        ):
            value = receipt()
            change(value["variants"][5]["config"]["profiles"][0])
            with self.assertRaises(ValueError):
                self.judge(value)

    def test_vacuous_graph_and_unacknowledged_publication_are_rejected(self):
        value = receipt()
        value["variants"][0]["repeated_unchanged"] = False
        with self.assertRaises(ValueError):
            self.judge(value)
        value = receipt()
        value["variants"][0]["config"]["profiles"][0]["complex_modifications"]["rules"] = []
        with self.assertRaisesRegex(ValueError, "vacuous"):
            self.judge(value)


if __name__ == "__main__":
    unittest.main()

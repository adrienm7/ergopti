# tools/diagnostics/macos/hammerspoon/tests/hs_karabiner_config_probe_receipt_mutation_test.py
"""Name every refusal of the Karabiner receipt and summary judges.

The private source the native fixture starts from is spelled here, so the judge
is held to it instead of to whatever its own constants say.
"""

import sys
import json
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS, repo_root  # noqa: E402  (the generated projection)

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import hs_karabiner_config_probe as probe

NONCE = "a" * 32
DOMAIN = f"{PRODUCTS['reverse_dns']}.{PRODUCTS['app.slug']}.hammerspoon"
# The managed rule tag keeps the application's former name.
FORMER_APP = json.loads((repo_root() / "manifest" / "products.json").read_text(encoding="utf-8"))[
    "products"
]["app"]["former"][0]["file_stem"]
EXECUTABLE = probe.INSTALLED_EXECUTABLE


def user_rule():
    return {
        "description": "Private native qualification user rule",
        "manipulators": [
            {"type": "basic", "from": {"key_code": "f23"}, "to": [{"key_code": "f24"}]}
        ],
    }


def profile(name, selected):
    return {
        "name": name,
        "selected": selected,
        "complex_modifications": {
            "parameters": {"basic.to_if_alone_timeout_milliseconds": 913},
            "rules": [user_rule()],
        },
    }


def managed(mode, count, nonce=NONCE):
    value = {"normal": 1, "pause": 2}[mode]
    return {
        "description": f"[{FORMER_APP} managed:{nonce}:{mode}] fixture",
        "manipulators": [
            {
                "conditions": [
                    {"type": "variable_if", "name": "ergopti_mode_" + NONCE, "value": value},
                    {"type": "variable_if", "name": "ergopti_revoked_" + NONCE, "value": 0},
                ]
            }
            for _ in range(count)
        ],
    }


def graph(form="ansi", count=15):
    selected = profile("Default", True)
    selected["virtual_hid_keyboard"] = {"keyboard_type_v2": form}
    rules = selected["complex_modifications"]["rules"]
    rules += [managed("normal", count), managed("pause", count)]
    return {"global": {"show_in_menu_bar": False}, "profiles": [profile("Work", False), selected]}


def receipt(form="ansi", count=15):
    variants = [
        {
            "preset": preset,
            "tap_holds": tap_holds,
            "combinations": combinations,
            "config": graph(form, count),
            "exact_source_snapshot": True,
            "repeated_unchanged": True,
            "elapsed_ms": 0,
        }
        for preset in ("default", "recommended")
        for tap_holds in (False, True)
        for combinations in (False, True)
    ]
    return {
        "schema_version": 1,
        "contract": "karabiner.build-merge",
        "nonce": NONCE,
        "pid": 42,
        "executable": EXECUTABLE,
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


def judge(value):
    return probe.validate_receipt(value, NONCE, 42, EXECUTABLE, DOMAIN)


class Case(unittest.TestCase):
    def refused(self, message, action):
        with self.assertRaises(ValueError) as caught:
            action()
        self.assertEqual(str(caught.exception).split("; native_failure=")[0], message)


class GraphRefusals(Case):
    """Each altered observation is refused under its own name."""

    def test_the_smallest_complete_graph_is_admitted_in_both_keyboard_forms(self):
        for form in ("ansi", "iso"):
            self.assertEqual(judge(receipt(form))["manipulator_count"], 240)

    def test_receipt_level_refusals(self):
        self.refused("Malformed native Karabiner receipt inventory", lambda: judge([]))
        value = receipt()
        value["errors"] = ["x"]
        self.refused(
            "Native Karabiner generation or restoration failed", lambda: judge(dict(value))
        )

    def alter(self, message, change):
        value = receipt()
        change(value["variants"][2])
        self.refused(message, lambda: judge(value))

    def test_variant_refusals(self):
        timing = "Native Karabiner variant switches are not Boolean"
        self.alter(timing, lambda v: v.update(tap_holds=int(v["tap_holds"])))
        self.alter(timing, lambda v: v.update(combinations=int(v["combinations"])))
        unconfirmed = "Native Karabiner publication did not confirm its source or no-op"
        self.alter(unconfirmed, lambda v: v.update(repeated_unchanged=1))

    def config(self, message, change):
        self.alter(message, lambda variant: change(variant["config"]))

    def test_profile_refusals(self):
        root = "Foreign Karabiner root settings changed"
        self.config(root, lambda c: c.update(extra=1))
        count = "Foreign Karabiner profiles changed"
        self.config(count, lambda c: c["profiles"].append(profile("Third", False)))
        unselected = "Unselected profile or global preferences changed"
        self.config(unselected, lambda c: c["global"].update(extra=1))
        metadata = "Selected profile metadata changed"
        self.config(metadata, lambda c: c["profiles"][1].update(extra=1))
        form = "Selected profile virtual keyboard form is not the owned ANSI or ISO field"
        self.config(form, lambda c: c["profiles"][1].update(virtual_hid_keyboard={}))
        identity = "Selected profile identity changed"
        self.config(identity, lambda c: c["profiles"][1].update(name="Other"))
        self.config(identity, lambda c: c["profiles"][1].update(selected=1))
        foreign = "Foreign complex modification settings changed"
        self.config(foreign, lambda c: c["profiles"][1]["complex_modifications"].update(extra=1))
        timing = "Personal timing settings changed"
        self.config(
            timing,
            lambda c: c["profiles"][1]["complex_modifications"]["parameters"].clear(),
        )

    def rules(self, message, change):
        self.config(message, lambda c: change(c["profiles"][1]["complex_modifications"]["rules"]))

    def test_managed_rule_refusals(self):
        self.rules("The exact personal rule was lost or duplicated", lambda r: r.pop(0))
        self.rules("Published native managed rule is not an object", lambda r: r.append("rule"))
        tag = "Native managed rule lost its exact private token tag"
        self.rules(tag, lambda r: r[1].pop("description"))
        self.rules(tag, lambda r: r.__setitem__(1, managed("normal", 15, "b" * 32)))
        empty = "Native managed rule has no actual manipulators"
        self.rules(empty, lambda r: r[1].update(manipulators=[]))
        self.rules(empty, lambda r: r[1].update(manipulators="one"))
        conditions = "Native manipulator lacks actual condition objects"
        self.rules(conditions, lambda r: r[1]["manipulators"].append("manipulator"))
        self.rules(conditions, lambda r: r[1]["manipulators"][0].update(conditions=["row"]))
        self.rules(conditions, lambda r: r[1]["manipulators"][0].pop("conditions"))

    def test_a_condition_from_another_generation_is_refused(self):
        foreign = "Native managed conditions include a foreign generation"
        for name in ("ergopti_mode_", "ergopti_revoked_"):
            row = {"type": "variable_if", "name": name + "b" * 32, "value": 0}
            with self.subTest(name=name):
                self.rules(
                    foreign, lambda r: r[2]["manipulators"][0]["conditions"].append(dict(row))
                )

    def test_a_condition_on_an_unrelated_variable_is_admitted(self):
        value = receipt()
        rules = value["variants"][0]["config"]["profiles"][1]["complex_modifications"]["rules"]
        rules[1]["manipulators"][0]["conditions"].append(
            {"type": "variable_if", "name": "user_variable", "value": 1}
        )
        self.assertEqual(judge(value)["manipulator_count"], 240)

    def test_a_missing_mode_and_a_disagreeing_keyboard_form_are_refused(self):
        vacuous = "Native generated rule graph is vacuous or missing a mode"

        def only_normal(rules):
            rules[1:] = [managed("normal", 40)]

        self.rules(vacuous, only_normal)
        self.refused(vacuous, lambda: judge(receipt(count=14)))
        self.config(
            "Native variants disagree on the registered virtual keyboard form",
            lambda c: c["profiles"][1]["virtual_hid_keyboard"].update(keyboard_type_v2="iso"),
        )

    def test_typed_equality_reaches_inside_arrays(self):
        self.assertFalse(probe.typed_equal([1], [True]))
        self.assertFalse(probe.typed_equal([[0]], [[False]]))


class SummaryRefusals(Case):
    def summary(self, **changes):
        return {**judge(receipt()), "preference_restored": True, **changes}

    def test_boundaries_are_admitted(self):
        probe.validate_summary(self.summary())
        probe.validate_summary(self.summary(pid=1))

    def test_each_refusal_is_named(self):
        cases = (
            ("Invalid native Karabiner nonce", ("nonce", 7), ("nonce", "A" * 32)),
            ("Invalid native Karabiner PID", ("pid", 0), ("pid", -1), ("pid", True)),
            (
                "Missing measured native Karabiner manipulators",
                ("manipulator_count", 239),
                ("manipulator_count", 240.0),
            ),
            ("Foreign packaged Karabiner qualification executable", ("executable", "/x")),
            ("Incomplete native Karabiner summary: variant_count", ("variant_count", 7)),
        )
        for message, *changes in cases:
            for key, value in changes:
                with self.subTest(key=key, value=value):
                    self.refused(
                        message,
                        lambda k=key, v=value: probe.validate_summary(self.summary(**{k: v})),
                    )
        self.refused("Malformed native Karabiner summary", lambda: probe.validate_summary([]))


if __name__ == "__main__":
    unittest.main()

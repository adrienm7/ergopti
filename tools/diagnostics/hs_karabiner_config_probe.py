# tools/diagnostics/hs_karabiner_config_probe.py
"""Judge real packaged JSON generation and publication in one private file."""

import itertools
import json
from pathlib import Path
import re

from hs_delayed_timer_probe import (
    INSTALLED_EXECUTABLE,
    CONTRACT as TIMER_CONTRACT,
)

CONTRACT = json.loads(Path(__file__).with_name("hs_karabiner_config_contract.json").read_text())
USER_RULE = {
    "description": "Private native qualification user rule",
    "manipulators": [{"type": "basic", "from": {"key_code": "f23"}, "to": [{"key_code": "f24"}]}],
}
INITIAL_CONFIG = {
    "global": {"show_in_menu_bar": False},
    "profiles": [
        {
            "name": name,
            "selected": selected,
            "complex_modifications": {
                "parameters": {"basic.to_if_alone_timeout_milliseconds": 913},
                "rules": [USER_RULE],
            },
        }
        for name, selected in (("Work", False), ("Default", True))
    ],
}
# The published file is the generated document, whole: Ergopti is the only writer
# of the file its own runtime reads (ADR 011), so nothing of what the private
# file held before may survive in it. The virtual keyboard's ANSI or ISO form
# follows the registered layout (fix 72a34a2ca9).
PROFILE_FIELDS = {"complex_modifications", "devices", "name", "selected", "virtual_hid_keyboard"}
VIRTUAL_KEYBOARD_FIELD = "virtual_hid_keyboard"
VIRTUAL_KEYBOARD_FORMS = ("ansi", "iso")
VARIANTS = list(itertools.product(CONTRACT["presets"], CONTRACT["switches"], CONTRACT["switches"]))
IDENTITY_FIELDS = {
    "schema_version",
    "contract",
    "nonce",
    "pid",
    "executable",
    "bundle_id",
    "version",
}
RECEIPT_FIELDS = IDENTITY_FIELDS | {
    "publication_scope",
    "complete",
    "lease_initialized",
    "private_source_restored",
    "codec_independent",
    "native_equal_values_shared",
    "variants",
    "errors",
}
SUMMARY_FIELDS = set(CONTRACT["summary_fixed"]) | {
    "version",
    "nonce",
    "pid",
    "executable",
    "variant_count",
    "manipulator_count",
}


NATIVE_FAILURE_FLAGS = (
    "complete",
    "lease_initialized",
    "private_source_restored",
    "codec_independent",
    "native_equal_values_shared",
)
NATIVE_FAILURE_ERROR_LIMIT = 4
NATIVE_FAILURE_INPUT_LIMIT = 2048


def native_publication_refusal_code(detail):
    """Project exact generator refusal boundaries into closed public diagnostic codes.

    These are observations, never admission or recovery authority. No arbitrary
    source/provider text, profile label, description, path or rule payload escapes.
    """
    constants = {
        "owned karabiner output path must be a non-empty string": "destination_invalid",
        "generated config must be a table": "generated_profile_shape",
        "generated config must contain profiles": "generated_profile_shape",
        "generated selected profile must contain complex_modifications.rules": "generated_complex_rules",
        "generated managed rules must be a dense array": "generated_rules_array",
        "generated managed rules must use one generation token": "generated_token_cohort",
    }
    if detail in constants:
        return constants[detail]
    # Only these exact producer prefixes have an opaque native/provider suffix.
    # Retain the boundary, not any byte of that suffix.
    for prefix, code in (
        ("parent preparation failed: ", "destination_parent"),
        ("JSON encode failed: ", "encode_refused"),
        ("owned karabiner.json could not be read: ", "source_read_refused"),
        ("write failed: ", "write_refused"),
    ):
        if detail.startswith(prefix):
            return code
    number = r"[1-9][0-9]{0,5}"
    count = r"(?:0|[1-9][0-9]{0,5})"
    patterns = (
        (rf"generated profile {number} must be a table", "generated_profile_shape"),
        (
            rf"generated config must contain exactly one selected profile, found {count}",
            "generated_profile_selection",
        ),
        (rf"generated rule {number} must be a table", "generated_rule_type"),
        (rf"generated rule {number} lacks an exact managed tag", "generated_rule_tag"),
        (rf"generated rule {number} must contain manipulators", "generated_rule_manipulators"),
        (
            rf"generated rule {number} manipulator {number} lacks managed conditions",
            "generated_conditions_missing",
        ),
        (
            rf"generated rule {number} manipulator {number} contains an invalid condition",
            "generated_condition_type",
        ),
        (
            rf"generated rule {number} manipulator {number} contains a foreign runtime condition",
            "generated_condition_cohort",
        ),
        (
            rf"generated rule {number} manipulator {number} contains a foreign managed condition",
            "generated_condition_namespace",
        ),
    )
    for pattern, code in patterns:
        if re.fullmatch(pattern, detail):
            return code
    # This producer envelope wraps private runtime references and variables.
    # Report the public refusal boundary without projecting any wrapped bytes.
    if re.match(rf"generated rule {number} manipulator {number}: ", detail):
        return "generated_runtime_references"
    return None


def native_failure_error(value):
    """Expose only public probe stages or fixed messages, never arbitrary Lua text."""
    if type(value) is not str:
        return "unclassified native error omitted"
    # The native xpcall traceback starts with a source location and its primary
    # assertion. Do not retain that location, subsequent frames or unowned data.
    first = value[:NATIVE_FAILURE_INPUT_LIMIT].splitlines()[0] if value else ""
    first = re.sub(r"^.*:[0-9]+: ", "", first, count=1)
    for message in (
        "Equal native JSON values did not become independent trees",
        "Identical native rules were not confirmed unchanged",
    ):
        if first == message:
            return message
    for stage in (
        "Native rule build refused",
        "Native publication refused",
        "Owned source restoration refused",
    ):
        prefix = stage + ": "
        if first.startswith(prefix):
            detail = first[len(prefix) :]
            if re.fullmatch(
                r"generated rule [1-9][0-9]{0,5} manipulator [1-9][0-9]{0,5} "
                r"has inconsistent managed conditions",
                detail,
            ):
                return prefix + detail
            if stage == "Native publication refused":
                code = native_publication_refusal_code(detail)
                if code is not None:
                    return stage + " [" + code + "]"
            return stage + " (detail omitted)"
    return "unclassified native error omitted"


def native_failure_summary(result):
    """Describe an identity-admitted refusal without walking any configuration."""
    errors = result["errors"]
    variants = result["variants"]
    error_count = len(errors) if type(errors) is list else "invalid"
    return json.dumps(
        {
            "variant_count": len(variants) if type(variants) is list else "invalid",
            "variant_expected": len(VARIANTS),
            "error_count": error_count,
            "flags": {
                key: result[key] if type(result[key]) is bool else "invalid"
                for key in NATIVE_FAILURE_FLAGS
            },
            "errors": [native_failure_error(value) for value in errors[:NATIVE_FAILURE_ERROR_LIMIT]]
            if type(errors) is list
            else [],
            "errors_omitted": max(0, error_count - NATIVE_FAILURE_ERROR_LIMIT)
            if type(error_count) is int
            else "invalid",
        },
        separators=(",", ":"),
    )


def typed_equal(left, right):
    """Keep JSON Boolean, number, array and object identities distinct."""
    if type(left) is not type(right):
        return False
    if isinstance(left, dict):
        return set(left) == set(right) and all(
            typed_equal(value, right[key]) for key, value in left.items()
        )
    if isinstance(left, list):
        return len(left) == len(right) and all(typed_equal(a, b) for a, b in zip(left, right))
    return left == right


def validate_receipt(result, nonce, pid, executable, bundle_id):
    """Inspect every actually published rule instead of trusting a pass flag."""
    if not isinstance(result, dict) or set(result) != RECEIPT_FIELDS:
        raise ValueError("Malformed native Karabiner receipt inventory")
    identity = {
        "schema_version": 1,
        "contract": CONTRACT["contract"],
        "nonce": nonce,
        "pid": pid,
        "executable": str(executable),
        "bundle_id": bundle_id,
        "version": TIMER_CONTRACT["runtime_version"],
    }
    fixed = {
        **identity,
        "publication_scope": "private-file-only",
        "complete": True,
        "lease_initialized": False,
        "private_source_restored": True,
        "codec_independent": True,
        "native_equal_values_shared": True,
    }
    for key, expected in fixed.items():
        if type(result[key]) is not type(expected) or result[key] != expected:
            detail = f"Native Karabiner identity or observation differs: {key}"
            # Inventory, every runtime identity and private-only publication are
            # admitted first. Foreign receipts must reveal no observed details.
            if key in NATIVE_FAILURE_FLAGS:
                detail += "; native_failure=" + native_failure_summary(result)
            raise ValueError(detail)
    if result["errors"] != [] or not isinstance(result["variants"], list):
        raise ValueError(
            "Native Karabiner generation or restoration failed; native_failure="
            + native_failure_summary(result)
        )
    seen = []
    manipulator_count = 0
    virtual_forms = set()
    for variant in result["variants"]:
        if not isinstance(variant, dict) or set(variant) != {
            "preset",
            "tap_holds",
            "combinations",
            "config",
            "repeated_unchanged",
            "elapsed_ms",
        }:
            raise ValueError("Malformed native Karabiner variant inventory")
        if type(variant["elapsed_ms"]) is not int or variant["elapsed_ms"] < 0:
            raise ValueError("Native Karabiner variant timing is not a measured duration")
        if type(variant["tap_holds"]) is not bool or type(variant["combinations"]) is not bool:
            raise ValueError("Native Karabiner variant switches are not Boolean")
        seen.append((variant["preset"], variant["tap_holds"], variant["combinations"]))
        if variant["repeated_unchanged"] is not True:
            raise ValueError("Native Karabiner publication did not confirm its no-op")
        config = variant["config"]
        if not isinstance(config, dict) or set(config) != {"profiles"}:
            raise ValueError("The published document is not the generated one alone")
        profiles = config["profiles"]
        if not isinstance(profiles, list) or len(profiles) != 1:
            raise ValueError("The published document must hold one profile")
        selected = profiles[0]
        if not isinstance(selected, dict) or set(selected) != PROFILE_FIELDS:
            raise ValueError("Generated profile fields changed")
        virtual = selected[VIRTUAL_KEYBOARD_FIELD]
        if (
            not isinstance(virtual, dict)
            or set(virtual) != {"country_code", "keyboard_type_v2"}
            or not typed_equal(virtual["country_code"], 0)
            or virtual["keyboard_type_v2"] not in VIRTUAL_KEYBOARD_FORMS
        ):
            raise ValueError("The virtual keyboard is not the generated ANSI or ISO one")
        virtual_forms.add(virtual["keyboard_type_v2"])
        if selected["name"] != "Default profile" or selected["selected"] is not True:
            raise ValueError("Generated profile identity changed")
        complex_modifications = selected["complex_modifications"]
        if not isinstance(complex_modifications, dict) or set(complex_modifications) != {"rules"}:
            raise ValueError("Generated complex modification fields changed")
        rules = complex_modifications["rules"]
        if not isinstance(rules, list):
            raise ValueError("Generated rules are not a list")
        count = 0
        modes = set()
        for rule in rules:
            if not isinstance(rule, dict):
                raise ValueError("Published native managed rule is not an object")
            tag = re.match(
                r"^\[ErgoptiPlus managed:([0-9a-f]{32}):(normal|pause)\] ",
                rule.get("description", ""),
            )
            if not tag or tag[1] != nonce:
                raise ValueError("Native managed rule lost its exact private token tag")
            mode = tag[2]
            modes.add(mode)
            manipulators = rule.get("manipulators")
            if not isinstance(manipulators, list) or not manipulators:
                raise ValueError("Native managed rule has no actual manipulators")
            for manipulator in manipulators:
                conditions = (
                    manipulator.get("conditions") if isinstance(manipulator, dict) else None
                )
                if not isinstance(conditions, list) or not all(
                    isinstance(row, dict) for row in conditions
                ):
                    raise ValueError("Native manipulator lacks actual condition objects")
                expected = {
                    "ergopti_mode_" + nonce: CONTRACT["mode_values"][mode],
                    "ergopti_revoked_" + nonce: CONTRACT["revoked_value"],
                }
                for name, value in expected.items():
                    found = [row for row in conditions if row.get("name") == name]
                    if (
                        len(found) != 1
                        or found[0].get("type") != "variable_if"
                        or type(found[0].get("value")) is not int
                        or found[0]["value"] != value
                    ):
                        raise ValueError(
                            "Native managed conditions are duplicated, missing or inconsistent"
                        )
                foreign = [
                    row
                    for row in conditions
                    if str(row.get("name", "")).startswith(("ergopti_mode_", "ergopti_revoked_"))
                    and row.get("name") not in expected
                ]
                if foreign:
                    raise ValueError("Native managed conditions include a foreign generation")
                count += 1
        if modes != set(CONTRACT["mode_values"]) or count < CONTRACT["minimum_manipulators"]:
            raise ValueError("Native generated rule graph is vacuous or missing a mode")
        manipulator_count += count
    if sorted(seen) != sorted(VARIANTS):
        raise ValueError("Native preset and switch coverage is incomplete or duplicated")
    if len(virtual_forms) != 1:
        raise ValueError("Native variants disagree on the registered virtual keyboard form")
    return {
        **CONTRACT["summary_fixed"],
        "version": TIMER_CONTRACT["runtime_version"],
        "nonce": nonce,
        "pid": pid,
        "executable": str(executable),
        "variant_count": len(VARIANTS),
        "manipulator_count": manipulator_count,
        "preference_restored": False,
    }


def validate_summary(summary):
    """Require the complete native contract and its preference restoration."""
    if not isinstance(summary, dict) or set(summary) != SUMMARY_FIELDS | {"preference_restored"}:
        raise ValueError("Malformed native Karabiner summary")
    for key, expected in {
        **CONTRACT["summary_fixed"],
        "version": TIMER_CONTRACT["runtime_version"],
        "variant_count": len(VARIANTS),
        "preference_restored": True,
    }.items():
        if type(summary[key]) is not type(expected) or summary[key] != expected:
            raise ValueError(f"Incomplete native Karabiner summary: {key}")
    if (
        not isinstance(summary["nonce"], str)
        or re.fullmatch(r"[0-9a-f]{32}", summary["nonce"]) is None
    ):
        raise ValueError("Invalid native Karabiner nonce")
    if type(summary["pid"]) is not int or summary["pid"] <= 0:
        raise ValueError("Invalid native Karabiner PID")
    if (
        type(summary["manipulator_count"]) is not int
        or summary["manipulator_count"] < len(VARIANTS) * CONTRACT["minimum_manipulators"]
    ):
        raise ValueError("Missing measured native Karabiner manipulators")
    if summary["executable"] != INSTALLED_EXECUTABLE:
        raise ValueError("Foreign packaged Karabiner qualification executable")

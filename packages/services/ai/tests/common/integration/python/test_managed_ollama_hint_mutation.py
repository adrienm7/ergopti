# packages/services/ai/tests/common/integration/python/test_managed_ollama_hint_mutation.py

"""Pin retry budget parsing and the provisional installed-runtime selection."""

import hashlib
import importlib.util
import json
from pathlib import Path
import unittest

SOURCE = Path(__file__).resolve().parents[4] / "src" / "common" / "adapters" / "python"


def load(name, filename):
    specification = importlib.util.spec_from_file_location(name, SOURCE / filename)
    module = importlib.util.module_from_spec(specification)
    specification.loader.exec_module(module)
    return module


HINT = load("hint_mutation_subject", "managed_ollama_hint.py")
RUNTIME = load("hint_mutation_runtime", "managed_ollama_runtime.py")

LIMIT = 9007199254740991
NAMES = ("CURL_CONNECT_TIMEOUT_SEC", "CURL_STALL_SEC", "CURL_MAX_TIME_SEC")


def script(admission="1", idle="2", retirement="3"):
    lines = ["#!/bin/sh"]
    lines += [f"{name}={value}" for name, value in zip(NAMES, (admission, idle, retirement))]
    return "\n".join(lines + ["exit 0", ""]).encode()


class Fixture(unittest.TestCase):
    def refused(self, function, *arguments):
        with self.assertRaises(RUNTIME.RuntimeRefusal) as caught:
            function(RUNTIME, *arguments)
        self.assertEqual(str(caught.exception), "metadata")


# ==================================
# ===== 1) Shell retry budgets =====
# ==================================


class ShellBudgetTests(Fixture):
    def test_each_constant_maps_to_its_budget(self):
        self.assertEqual(
            HINT.budgets(RUNTIME, script("10", "20", str(LIMIT))),
            {"admission": 10, "idle": 20, "retirement": LIMIT},
        )

    def test_values_are_canonical_positive_and_safe(self):
        for value in ("0", "01", "-1", "", " 5", "5 ", "5\r", "1.5", str(LIMIT + 1), "1" * 17):
            for position in range(3):
                with self.subTest(value=value, position=position):
                    values = ["1", "2", "3"]
                    values[position] = value
                    self.refused(HINT.budgets, script(*values))

    def test_each_name_appears_exactly_once_at_a_line_start(self):
        self.refused(HINT.budgets, script() + b"CURL_STALL_SEC=2\n")
        for name in NAMES:
            with self.subTest(name=name):
                self.refused(HINT.budgets, script().replace(name.encode(), b"X_" + name.encode()))

    def test_input_is_bounded_decodable_bytes(self):
        size = RUNTIME.MAXIMUM_METADATA_BYTES
        padded = script() + b"#" * (size - len(script()))
        self.assertEqual(HINT.budgets(RUNTIME, padded)["idle"], 2)
        self.refused(HINT.budgets, padded + b"#")
        self.refused(HINT.budgets, bytearray(script()))
        self.refused(HINT.budgets, script().decode())
        self.refused(HINT.budgets, script() + b"\xff")


# ======================================
# ===== 2) Canonical JSON budgets ======
# ======================================


class CanonicalBudgetTests(Fixture):
    BASE = {"schema_version": 1, "admission_seconds": 4, "idle_seconds": 5, "retirement_seconds": 6}

    def raw(self, **changes):
        return json.dumps({**self.BASE, **changes}).encode()

    def test_fields_are_renamed(self):
        self.assertEqual(
            HINT.canonical_budgets(RUNTIME, self.raw()),
            {"admission": 4, "idle": 5, "retirement": 6},
        )

    def test_bounds_and_types_of_every_field(self):
        for field in ("admission_seconds", "idle_seconds", "retirement_seconds"):
            for value in (1, LIMIT):
                result = HINT.canonical_budgets(RUNTIME, self.raw(**{field: value}))
                self.assertEqual(result[field.removesuffix("_seconds")], value)
            for value in (0, -1, LIMIT + 1, True, 1.0, "1"):
                with self.subTest(field=field, value=value):
                    self.refused(HINT.canonical_budgets, self.raw(**{field: value}))

    def test_schema_is_exact(self):
        for version in (True, 1.0, 2, "1"):
            with self.subTest(version=version):
                self.refused(HINT.canonical_budgets, self.raw(schema_version=version))
        self.refused(HINT.canonical_budgets, self.raw(extra=1))
        partial = {k: v for k, v in self.BASE.items() if k != "idle_seconds"}
        self.refused(HINT.canonical_budgets, json.dumps(partial).encode())


# ===================================
# ===== 3) Installed candidate ======
# ===================================


def published(binary_path="ollama"):
    identity = {
        "version": "1.0.0",
        "source_commit": "a" * 40,
        "capability": "capability",
        "native_http_capability": "native",
    }
    contract = {
        "schema_version": 1,
        "binary_path": binary_path,
        "license_path": "LICENSE",
        "source_fingerprint_paths": [],
        "assets": {"host": {"os": "os", "architecture": "arch", "filename": "a.tgz"}},
        **identity,
    }
    contract_bytes = json.dumps(contract).encode()
    asset = {
        "os": "os",
        "architecture": "arch",
        "filename": "a.tgz",
        "url": "",
        "sha256": "1" * 64,
        "bytes": 1,
        "unpacked_bytes": 1,
        "binary_sha256": "2" * 64,
        "runtime_libraries_sha256": {"lib.so": "3" * 64},
        "provenance_sha256": "4" * 64,
        **identity,
    }
    catalogue = {
        "schema_version": 1,
        "runtime_contract_sha256": hashlib.sha256(contract_bytes).hexdigest(),
        "repository_commit": "5" * 40,
        "repository_source_sha256": {},
        "publication": {"mode": "unpublished-ci"},
        "assets": {"host": asset},
        **identity,
    }
    catalogue_bytes = json.dumps(catalogue).encode()
    installed = {
        "schema_version": 1,
        "host": "host",
        "runtime_contract_sha256": hashlib.sha256(contract_bytes).hexdigest(),
        "catalogue_sha256": hashlib.sha256(catalogue_bytes).hexdigest(),
        "asset_sha256": "1" * 64,
        "binary_sha256": "2" * 64,
        "source_commit": "a" * 40,
        "capability": "capability",
        "native_http_capability": "native",
    }
    return contract_bytes, catalogue_bytes, installed


class CandidateTests(Fixture):
    def select(self, installed=None, binary_path="ollama"):
        contract, catalogue, expected = published(binary_path)
        raw = json.dumps(expected if installed is None else installed).encode()
        return HINT.candidate(RUNTIME, contract, catalogue, raw, "host")

    def test_exact_receipt_selects_the_binary_name(self):
        self.assertEqual(self.select(), "ollama")
        self.assertEqual(self.select(binary_path="served"), "served")

    def test_any_receipt_difference_is_refused(self):
        expected = published()[2]
        variants = [{**expected, key: "0"} for key in expected]
        variants += [{**expected, "schema_version": value} for value in (True, 1.0)]
        variants.append({**expected, "extra": 1})
        for installed in variants:
            with self.subTest(installed=installed):
                with self.assertRaises(RUNTIME.RuntimeRefusal) as caught:
                    self.select(installed)
                self.assertEqual(str(caught.exception), "metadata")

    def test_binary_must_be_a_top_level_relative_name(self):
        for binary_path in ("bin/ollama", "..", "/ollama"):
            with self.subTest(binary_path=binary_path):
                with self.assertRaises(RUNTIME.RuntimeRefusal) as caught:
                    self.select(binary_path=binary_path)
                self.assertEqual(str(caught.exception), "metadata")


if __name__ == "__main__":
    unittest.main()

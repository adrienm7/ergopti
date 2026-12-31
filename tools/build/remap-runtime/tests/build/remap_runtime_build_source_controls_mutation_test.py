# tools/build/remap-runtime/tests/build/remap_runtime_build_source_controls_mutation_test.py
"""The evidence of the owned source controls is closed: one wrong value refuses.

Covers: Outputs, PolicyOutput, Record.
"""

import copy
import json
import unittest
from unittest.mock import patch
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent / "signing"))
from remap_runtime_build_signing_mutation_support import BUILD

SUMMARY = "." * 21 + "\n" + "-" * 70 + "\nRan 21 tests in %s\n\nOK\n"
PASS = "PASS owned AUTH source controls=21 policy=26 hs274=22; native authentication unqualified\n"


class Base(unittest.TestCase):
    def refused(self, operation):
        with self.assertRaises(BUILD.BASE.NativeBuildError) as caught:
            operation()
        self.assertEqual(caught.exception.code, "source_controls_refused")
        self.assertEqual(
            str(caught.exception), "Source controls did not finish with their exact closed evidence"
        )


class Outputs(Base):
    def test_the_unittest_summary_is_exact(self):
        check = BUILD.auth_source_output
        for elapsed in ("0s", "0.000s", "12.5s", "300s", "0" * 29 + "300s"):
            self.assertIsNone(check(0, "", SUMMARY % elapsed), elapsed)
        good = SUMMARY % "1.5s"
        for status, stdout, stderr in (
            (1, "", good),
            (-1, "", good),
            (False, "", good),
            (0, "x", good),
            (0, "", good.encode()),
            (0, "", ""),
            (0, "", good + "extra"),
            (0, "", good.replace("Ran 21", "Ran 20")),
            (0, "", good.replace("\n\nOK\n", "\n\nOK (skipped=1)\n")),
            (0, "", SUMMARY % "301s"),
            (0, "", SUMMARY % "300.5s"),
            (0, "", SUMMARY % ("0" * 30 + "300s")),
        ):
            with self.subTest(status=status, stderr=str(stderr)[-30:]):
                self.refused(lambda: check(status, stdout, stderr))

    def test_the_guardian_return_is_exact(self):
        check = BUILD.source_controls_output
        self.assertIsNone(check(0, PASS, ""))
        for row in ((1, PASS, ""), (False, PASS, ""), (0, PASS + " ", ""), (0, PASS, "x")):
            with self.subTest(row=row[0]):
                self.refused(lambda: check(*row))


class PolicyOutput(Base):
    def record(self, count=26):
        return {
            "qualification": "PORTABLE_LITERAL_POLICY_ONLY",
            "native_executed": 0,
            "oracle_sha256": "o",
            "policy_sha256": "p",
            "adapter": {"ordinary_supported_request": "frontmost_application_changed"},
            "receipts": [
                {
                    "mode": mode,
                    "compile_exit": 0,
                    "run_exit": 0,
                    "literal_policy_cases": count,
                    "native_executed": 0,
                }
                for mode in ("unoptimized", "optimized")
            ],
        }

    def check(self, record, count=26, status=0, stdout=None, stderr=""):
        stdout = json.dumps(record) if stdout is None else stdout
        return BUILD.policy_source_output(status, stdout, stderr, record, count, "o", "p")

    def test_both_corpora_are_admitted(self):
        for count in (26, 22):
            self.assertIsNone(self.check(self.record(count), count))

    def test_the_process_answer_is_exact(self):
        record = self.record()
        for options in (
            {"status": 1},
            {"status": -1},
            {"status": False},
            {"stderr": "x"},
            {"stderr": b""},
            {"stdout": json.dumps(record).encode()},
            {"stdout": json.dumps(self.record(22))},
        ):
            with self.subTest(options=options):
                self.refused(lambda: self.check(record, **options))

    def test_only_the_two_known_corpus_sizes_exist(self):
        for count in (21, 23, 25, 27, 26.0):
            with self.subTest(count=count):
                self.refused(lambda: self.check(self.record(int(count)), count))

    def test_every_field_of_the_record_is_checked(self):
        def top(key, value):
            return lambda record: record.__setitem__(key, value)

        def row(index, key, value):
            return lambda record: record["receipts"][index].__setitem__(key, value)

        changes = [
            top("extra", 0),
            lambda record: record.pop("adapter"),
            top("qualification", "NATIVE"),
            top("native_executed", 1),
            top("native_executed", -1),
            top("native_executed", False),
            top("oracle_sha256", "x"),
            top("policy_sha256", "x"),
            top("adapter", {}),
            top("receipts", []),
            lambda record: record["receipts"].append(dict(record["receipts"][1])),
            lambda record: record["receipts"].reverse(),
        ]
        for index in (0, 1):
            changes += [
                row(index, "extra", 0),
                row(index, "compile_exit", 1),
                row(index, "compile_exit", False),
                row(index, "run_exit", -1),
                row(index, "literal_policy_cases", 25),
                row(index, "literal_policy_cases", 27),
                row(index, "native_executed", 1),
                row(index, "mode", "other"),
            ]
        for number, change in enumerate(changes):
            record = self.record()
            change(record)
            with self.subTest(number=number):
                self.refused(lambda: self.check(record))


class Record(Base):
    def record(self):
        return {
            "schema": 1,
            "status": "passed",
            "qualification": "portable_owned_auth_source_controls_on_genuine_pristine",
            "budget_seconds": 300,
            "pins": {},
            "source_inventory_entries": 4505,
            "companions": [
                {"path": path, "sha256": digest} for path, digest in BUILD.SOURCE_CONTROL_INPUTS
            ],
            "phases": [
                {
                    "schema": 1,
                    "phase": phase,
                    "status": "passed",
                    "exit_status": 0,
                    "elapsed_seconds": 1.5,
                }
                for phase in BUILD.SOURCE_CONTROL_PHASES
            ],
            "controls": [
                {
                    "name": name,
                    "tests": count,
                    "failures": 0,
                    "errors": 0,
                    "skipped": 0,
                    "native_executed": 0,
                }
                for name, count in BUILD.SOURCE_CONTROL_GROUPS
            ],
            "native_compilation_executed": False,
            "native_capture_executed": False,
            "installation_executed": False,
            "signing_executed": False,
            "auth_executed": False,
        }

    def validate(self, record):
        with patch.object(BUILD.BASE, "verify_pins", lambda pins: None):
            BUILD.validate_source_controls_record(record)

    def test_the_passing_record_and_elapsed_bounds_are_admitted(self):
        for elapsed in (0, 300, 300.0):
            record = self.record()
            record["phases"][0]["elapsed_seconds"] = elapsed
            self.validate(record)

    def test_the_pins_must_be_the_reviewed_ones(self):
        record = self.record()
        base = BUILD.BASE
        record["pins"] = {"upstream": base.UPSTREAM, "cpm": base.CPM, "vhd": base.VIRTUAL_HID}
        BUILD.validate_source_controls_record(record)
        record["pins"]["cpm"] = "0" * 40
        with self.assertRaises(base.NativeBuildError) as caught:
            BUILD.validate_source_controls_record(record)
        self.assertEqual(caught.exception.code, "invalid_seal")

    def test_every_field_of_the_record_is_checked(self):
        def at(*path):
            def change(value):
                def apply(record):
                    node = record
                    for step in path[:-1]:
                        node = node[step]
                    node[path[-1]] = value

                return apply

            return change

        changes = [at("extra")(0), lambda record: record.pop("pins")]
        for key, values in (
            ("schema", (0, 2, True)),
            ("budget_seconds", (299, 301, 300.0)),
            ("source_inventory_entries", (4504, 4506)),
            ("status", ("failed",)),
            ("qualification", ("native",)),
            ("companions", ([],)),
            ("phases", ([], None)),
            ("controls", ([], None)),
            ("native_compilation_executed", (True, 0)),
            ("native_capture_executed", (True,)),
            ("installation_executed", (True,)),
            ("signing_executed", (True,)),
            ("auth_executed", (True,)),
        ):
            changes += [at(key)(value) for value in values]
        for key, values in (
            ("schema", (0, 2, True)),
            ("phase", ("other",)),
            ("status", ("failed",)),
            ("exit_status", (1, -1, False)),
            ("elapsed_seconds", (-0.5, 301, float("nan"), True, "1")),
            ("extra", (0,)),
        ):
            changes += [at("phases", -1, key)(value) for value in values]
        for key, values in (
            ("name", ("other",)),
            ("tests", (20, 22)),
            ("failures", (1, -1, False)),
            ("errors", (1,)),
            ("skipped", (1,)),
            ("native_executed", (1,)),
            ("extra", (0,)),
        ):
            changes += [at("controls", 0, key)(value) for value in values]
        for number, change in enumerate(changes):
            record = copy.deepcopy(self.record())
            change(record)
            with self.subTest(number=number):
                self.refused(lambda: self.validate(record))


if __name__ == "__main__":
    unittest.main()

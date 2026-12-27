# tools/diagnostics/native_hs_program_providers/provider_receipt_mutation_test.py
"""Each receipt clause of the provider probe refuses alone, with its fixed reason."""

import io
import json
import unittest
from contextlib import redirect_stdout

import run_native as subject
from test_receipt import DIAGNOSTIC_HASHES, HASHES, NONCE, SHA, facts, packet


class Text(str):
    """Text that is not the closed JSON string type."""


class Items(list):
    """A list that is not the closed JSON array type."""


class Fields(dict):
    """A mapping that is not the closed JSON object type."""


class Refusing(unittest.TestCase):
    def refuses(self, reason, function, *arguments):
        with self.assertRaises(ValueError) as caught:
            function(*arguments)
        self.assertEqual(str(caught.exception), reason)


class Primitives(Refusing):
    def test_require_admits_only_the_boolean_true(self):
        self.assertIsNone(subject.require(True, "kind"))
        for value in (False, 1, "yes", None):
            self.refuses("kind", subject.require, value, "kind")

    def test_a_repeated_key_is_refused(self):
        self.assertEqual(subject.unique_object([("a", 1), ("b", 2)]), {"a": 1, "b": 2})
        self.refuses("duplicate_json_key", subject.unique_object, [("a", 1), ("a", 1)])
        self.refuses("duplicate_json_key", subject.decode_receipt, b'{"a":1,"a":2}')

    def test_receipt_size_bounds(self):
        limit = 32768
        self.assertEqual(subject.decode_receipt(b"1"), 1)
        self.assertEqual(subject.decode_receipt(b'"' + b"x" * (limit - 2) + b'"'), "x" * 32766)
        for raw in (b"", b" " * limit + b"1", "1", bytearray(b"1")):
            self.refuses("receipt_size_refused", subject.decode_receipt, raw)

    def test_lua_string_escapes_every_utf8_byte(self):
        self.assertEqual(subject.lua_string(""), '""')
        self.assertEqual(subject.lua_string('a"é'), '"\\097\\034\\195\\169"')


class Receipt(Refusing):
    def check(self, value, scenario="full", sha=SHA, nonce=NONCE, pid=123, hashes=None):
        return subject.validate_receipt(value, scenario, sha, nonce, pid, hashes or dict(HASHES))

    def altered(self, reason, change, **arguments):
        value = packet()
        change(value)
        self.refuses(reason, lambda: self.check(value, **arguments))

    def test_admits_the_full_and_shim_censuses(self):
        self.assertEqual(self.check(packet()), 16)
        value = packet()
        value["scenario"] = "shim"
        value["cases"] = [{"id": name, "status": "passed"} for name in subject.SHIM]
        value["counts"] = {"passed": 5, "failed": 0, "skipped": 0}
        self.assertEqual(self.check(value, scenario="shim"), 5)

    def test_hash_census(self):
        reason = "source_pin_census_refused"
        for hashes in (Fields(HASHES), {**HASHES, "extra": "c" * 64}, list(HASHES)):
            self.refuses(reason, lambda hashes=hashes: self.check(packet(), hashes=hashes))

    def test_expected_identity(self):
        for name, bad in (
            ("sha", "a" * 39),
            ("sha", "a" * 41),
            ("sha", "g" * 40),
            ("nonce", "b" * 31),
            ("nonce", "b" * 33),
        ):
            value = packet()
            value["source_sha" if name == "sha" else "nonce"] = bad
            self.refuses("expected_identity_refused", lambda: self.check(value, **{name: bad}))

    def test_closed_fields_and_identity(self):
        self.refuses("receipt_fields_refused", lambda: self.check(Fields(packet())))
        self.altered("receipt_fields_refused", lambda v: v.update(extra=1))
        self.altered("receipt_fields_refused", lambda v: v.pop("counts"))
        for bad in (True, 1.0, 2, 0):
            self.altered("receipt_schema_refused", lambda v: v.update(schema=bad))
        self.altered("receipt_contract_refused", lambda v: v.update(contract="x"))
        self.altered("receipt_contract_refused", lambda v: v.update(scenario="shim"))
        self.altered("receipt_stale", lambda v: v.update(source_sha="f" * 40))
        self.altered("receipt_stale", lambda v: v.update(nonce="f" * 32))
        for bad in (124, 123.0):
            self.altered("receipt_owner_refused", lambda v: v.update(pid=bad))
        self.altered("receipt_owner_refused", lambda v: v.update(pid=0), pid=0)
        self.altered("receipt_owner_refused", lambda v: v.update(pid=-1), pid=-1)
        value = dict(packet(), pid=1)
        self.assertEqual(self.check(value, pid=1), 16)
        self.altered(
            "receipt_sources_refused", lambda v: v["source_hashes"].update({subject.PINS[0]: "e"})
        )

    def test_closed_scope(self):
        reason = "receipt_scope_refused"
        self.altered(reason, lambda v: v.update(scope=Fields(v["scope"])))
        self.altered(reason, lambda v: v["scope"].update(extra=False))
        self.altered(reason, lambda v: v["scope"].update(inventory=1))
        for name in ("inventory", "program_execution", "atomic_execution_lease"):
            self.altered(reason, lambda v: v["scope"].update({name: not v["scope"][name]}))

    def test_case_census(self):
        reason = "receipt_census_refused"
        self.altered(reason, lambda v: v.update(cases=Items(v["cases"])))
        self.altered(reason, lambda v: v["cases"].pop())
        self.altered(reason, lambda v: v["cases"].append(dict(v["cases"][-1])))
        value = packet()
        value.update(scenario="other", cases=[])
        self.refuses(reason, lambda: self.check(value, scenario="other"))

    def test_a_renamed_skipped_or_missing_case_fails(self):
        refused, failed = "receipt_case_refused", "native_case_failed"
        self.altered(refused, lambda v: v["cases"].__setitem__(0, Fields(v["cases"][0])))
        self.altered(refused, lambda v: v["cases"][0].update(extra=1))
        self.altered(failed, lambda v: v["cases"][15].update(id="renamed"))
        for status in ("failed", "skipped"):
            self.altered(failed, lambda v: v["cases"][15].update(status=status))
        self.altered(failed, lambda v: v["cases"].reverse())

    def test_counts(self):
        reason = "receipt_counts_refused"
        self.altered(reason, lambda v: v.update(counts=Fields(v["counts"])))
        self.altered(reason, lambda v: v["counts"].update(extra=0))
        self.altered(reason, lambda v: v["counts"].update(failed=False))
        self.altered(reason, lambda v: v["counts"].update(passed=16.0))
        for name, bad in (("passed", 15), ("failed", 1), ("skipped", 1)):
            self.altered(reason, lambda v: v["counts"].update({name: bad}))


class Diagnostic(Refusing):
    def check(self, value, primary=None, scenario="full", hashes=DIAGNOSTIC_HASHES, **expected):
        sha = expected.get("sha", SHA)
        nonce = expected.get("nonce", NONCE)
        pid = expected.get("pid", 123)
        primary = packet() if primary is None else primary
        subject.validate_diagnostic_facts(
            value,
            primary,
            scenario,
            sha,
            nonce,
            pid,
            dict(hashes) if type(hashes) is dict else hashes,
        )

    def altered(self, reason, change, **arguments):
        value = facts()
        change(value)
        self.refuses(reason, lambda: self.check(value, **arguments))

    def test_admits_closed_facts(self):
        self.assertIsNone(self.check(facts()))
        value = facts()
        value["pid"] = 1
        self.assertIsNone(self.check(value, pid=1))

    def test_fields_schema_and_contract(self):
        self.refuses("diagnostic_fields_refused", lambda: self.check(Fields(facts())))
        self.altered("diagnostic_fields_refused", lambda v: v.update(extra=1))
        for bad in (True, 1.0, 2):
            self.altered("diagnostic_schema_refused", lambda v: v.update(schema=bad))
        self.altered("diagnostic_contract_refused", lambda v: v.update(contract=subject.CONTRACT))

    def test_stale_identity(self):
        reason = "diagnostic_stale"
        for name, bad in (("sha", "a" * 39), ("sha", "a" * 41), ("nonce", "b" * 33)):
            key = "source_sha" if name == "sha" else "nonce"
            self.altered(reason, lambda v: v.update({key: bad}), **{name: bad})
        self.altered(reason, lambda v: v.update(source_sha="f" * 40))
        self.altered(reason, lambda v: v.update(nonce="f" * 32))
        self.altered(reason, lambda v: v.update(scenario="shim"))

    def test_owner(self):
        reason = "diagnostic_owner_refused"
        self.altered(reason, lambda v: v.update(pid=123.0))
        self.altered(reason, lambda v: v.update(pid=124))
        self.altered(reason, lambda v: v.update(pid=0), pid=0)

    def test_sources(self):
        reason = "diagnostic_sources_refused"
        first = subject.DIAGNOSTIC_PINS[0]
        for hashes in (
            Fields(DIAGNOSTIC_HASHES),
            {**DIAGNOSTIC_HASHES, "extra": "d" * 64},
            {**DIAGNOSTIC_HASHES, first: Text("d" * 64)},
            {**DIAGNOSTIC_HASHES, first: "d" * 63},
            {**DIAGNOSTIC_HASHES, first: "d" * 65},
            {**DIAGNOSTIC_HASHES, first: "g" * 64},
        ):
            value = facts()
            value["source_hashes"] = hashes
            self.refuses(reason, lambda: self.check(value, hashes=hashes))
        self.altered(reason, lambda v: v["source_hashes"].update({first: "e" * 64}))

    def test_census(self):
        reason = "diagnostic_census_refused"
        for primary in (Fields(packet()), {"cases": Items(packet()["cases"])}, {}):
            self.refuses(reason, lambda primary=primary: self.check(facts(), primary=primary))
        short = packet()
        short["cases"].pop()
        self.refuses(reason, lambda: self.check(facts(), primary=short))
        self.altered(reason, lambda v: v.update(case_facts=Items(v["case_facts"])))
        self.altered(reason, lambda v: v["case_facts"].pop())
        value = facts()
        value.update(scenario="other", case_facts=[])
        self.refuses(reason, lambda: self.check(value, primary={"cases": []}, scenario="other"))

    def test_shim_census(self):
        value = facts()
        value["scenario"] = "shim"
        value["case_facts"] = [{"case": n, "kind": "none", "ordinal": 0} for n in subject.SHIM]
        primary = {"cases": [{"id": n, "status": "passed"} for n in subject.SHIM]}
        self.assertIsNone(self.check(value, primary=primary, scenario="shim"))

    def test_primary_cases(self):
        reason = "diagnostic_census_refused"
        for change in (
            lambda c: c.__setitem__(0, Fields(c[0])),
            lambda c: c[0].update(extra=1),
            lambda c: c[0].update(id="renamed"),
            lambda c: c[0].update(status="skipped"),
        ):
            primary = packet()
            change(primary["cases"])
            self.refuses(reason, lambda primary=primary: self.check(facts(), primary=primary))

    def test_case_fact_shape(self):
        reason = "diagnostic_failure_refused"
        self.altered(reason, lambda v: v["case_facts"].__setitem__(0, Fields(v["case_facts"][0])))
        self.altered(reason, lambda v: v["case_facts"][0].update(extra=1))
        self.altered(reason, lambda v: v["case_facts"][0].update(case="renamed"))
        self.altered(reason, lambda v: v["case_facts"][0].update(ordinal=False))
        self.altered(reason, lambda v: v["case_facts"][0].update(kind="check"))
        self.altered(reason, lambda v: v["case_facts"][0].update(ordinal=1))

    def test_a_failed_case_names_its_check_or_its_raise(self):
        primary = packet()
        primary["cases"][0]["status"] = "failed"
        for kind, ordinal, admitted in (
            ("check", 1, True),
            ("check", (1 << 53) - 1, True),
            ("check", 0, False),
            ("check", 1 << 53, False),
            ("raised", 0, True),
            ("raised", 1, False),
            ("none", 0, False),
        ):
            with self.subTest(kind=kind, ordinal=ordinal):
                value = facts()
                value["case_facts"][0].update(kind=kind, ordinal=ordinal)
                if admitted:
                    self.assertIsNone(self.check(value, primary=primary))
                else:
                    self.refuses(
                        "diagnostic_failure_refused",
                        lambda: self.check(value, primary=primary),
                    )

    def test_runtime_vocabulary(self):
        reason = "diagnostic_runtime_refused"
        for version in ("Lua 5.1", "Lua 5.2", "Lua 5.3", "Lua 5.4", "Lua 5.5", "other"):
            value = facts()
            value["runtime"]["lua_version"] = version
            self.assertIsNone(self.check(value))
        for origin in ("C", "Lua", "main", "missing", "unknown"):
            value = facts()
            value["runtime"]["file_open"] = origin
            self.assertIsNone(self.check(value))
        self.altered(reason, lambda v: v.update(runtime=Fields(v["runtime"])))
        self.altered(reason, lambda v: v["runtime"].update(extra="C"))
        self.altered(reason, lambda v: v["runtime"].pop("dir"))
        self.altered(reason, lambda v: v["runtime"].update(lua_version="Lua 5.0"))
        for name in ("dir", "attributes", "symlink_attributes", "path_to_absolute", "file_open"):
            self.altered(reason, lambda v: v["runtime"].update({name: "python"}))

    def test_interpreter_facts(self):
        reason = "diagnostic_interpreter_refused"
        self.altered(reason, lambda v: v.update(interpreter=Fields(v["interpreter"])))
        self.altered(reason, lambda v: v["interpreter"].update(extra=True))
        self.altered(reason, lambda v: v["interpreter"].update(interpreter_equal=1))
        self.altered(reason, lambda v: v.update(expected_path_equal=1))

    def test_report_prints_only_closed_facts(self):
        output = io.StringIO()
        with redirect_stdout(output):
            subject.report_diagnostic_facts(
                facts(), packet(), "full", SHA, NONCE, 123, dict(DIAGNOSTIC_HASHES)
            )
        value = facts()
        self.assertEqual(
            json.loads(output.getvalue()),
            {
                "contract": "macos-native-hs-program-provider-diagnostic-facts",
                "scenario": "full",
                "case_facts": value["case_facts"],
                "runtime": value["runtime"],
                "interpreter": value["interpreter"],
                "expected_path_equal": True,
            },
        )


if __name__ == "__main__":
    unittest.main()

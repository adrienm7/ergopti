# tools/diagnostics/native_notification_constructors/receipt_mutation_test.py
"""Each receipt clause refuses on its own, under its own fixed category."""

import json
import unittest

import receipt
from test_receipt import HASHES, NONCE, PID, SHA, packet


class Lookalike(dict):
    """A mapping that is not the closed JSON object type."""


class ReceiptClauses(unittest.TestCase):
    def refuse(self, value, category, sha=SHA, nonce=NONCE, pid=PID, hashes=HASHES):
        with self.assertRaisesRegex(ValueError, "^" + category + "$"):
            receipt.validate(value, sha, nonce, pid, hashes)

    def changed(self, category, path, replacement, **expected):
        value = packet()
        target = value
        for key in path[:-1]:
            target = target[key]
        target[path[-1]] = replacement
        with self.subTest(path=path, replacement=replacement):
            self.refuse(value, category, **expected)

    def test_decode_bounds_type_and_duplicates(self):
        self.assertEqual(receipt.decode(b'{"a": [1]}'), {"a": [1]})
        exact = b"1" + b" " * 32767
        self.assertEqual(receipt.decode(exact), 1)
        self.assertEqual(receipt.decode(b"7"), 7)
        for raw in (exact + b" ", b"", bytearray(b"1"), "1", None):
            with self.subTest(raw=type(raw)):
                with self.assertRaisesRegex(ValueError, "^receipt_size_refused$"):
                    receipt.decode(raw)
        with self.assertRaisesRegex(ValueError, "^duplicate_receipt_key$"):
            receipt.decode(b'{"a":1,"a":2}')
        self.assertEqual(
            json.loads(json.dumps(packet())), receipt.decode(json.dumps(packet()).encode())
        )

    def test_envelope(self):
        self.refuse(Lookalike(packet()), "receipt_fields_refused")
        self.changed("receipt_fields_refused", ("extra",), 1)
        for schema in (2, 1.0, True):
            self.changed("receipt_schema_refused", ("schema",), schema)
        self.changed("receipt_contract_refused", ("contract",), "other")

    def test_expected_identity_must_itself_be_well_formed(self):
        for sha, nonce in (("short", NONCE), (SHA, "short")):
            value = packet()
            value.update(source_sha=sha, nonce=nonce)
            self.refuse(value, "expected_identity_refused", sha=sha, nonce=nonce)

    def test_stale_and_foreign_owner(self):
        self.changed("receipt_stale", ("source_sha",), "d" * 40)
        self.changed("receipt_stale", ("nonce",), "d" * 32)
        for pid in (PID + 1, float(PID)):
            self.changed("receipt_owner_refused", ("pid",), pid)
        for pid in (0, -1):
            value = packet()
            value["pid"] = pid
            self.refuse(value, "receipt_owner_refused", pid=pid)
        value = packet()
        value["pid"] = 1
        self.assertEqual(receipt.validate(value, SHA, NONCE, 1, HASHES), 9)

    def test_sources_must_be_a_nonempty_digest_map(self):
        digest = "c" * 64
        for hashes in (
            {},
            Lookalike({"a": digest}),
            [["a", digest]],
            {1: digest},
            {"a": 1},
            {"a": "c" * 63},
            {"a": "C" * 64},
        ):
            with self.subTest(hashes=hashes):
                value = packet()
                value["source_hashes"] = hashes
                self.refuse(value, "receipt_sources_refused", hashes=hashes)

        class Text(str):
            pass

        for hashes in ({Text("a"): digest}, {"a": Text(digest)}):
            value = packet()
            value["source_hashes"] = hashes
            self.refuse(value, "receipt_sources_refused", hashes=hashes)
        self.changed("receipt_sources_refused", ("source_hashes",), {"a": digest})

    def test_scope(self):
        self.refuse(dict(packet(), scope=Lookalike(packet()["scope"])), "receipt_scope_refused")
        self.changed("receipt_scope_refused", ("scope", "extra"), False)
        self.changed("receipt_scope_refused", ("scope", "constructor_only"), 1)
        self.changed("receipt_scope_refused", ("scope", "notification_delivery"), True)

    def test_census_and_cases(self):
        cases = packet()["cases"]
        self.changed("receipt_census_refused", ("cases",), tuple(cases))
        self.changed("receipt_census_refused", ("cases",), cases[:-1])
        self.changed("native_case_failed", ("cases", 0), Lookalike(cases[0]))
        self.changed("native_case_failed", ("cases", 0), dict(cases[0], extra=1))
        self.changed("native_case_failed", ("cases", 0), dict(cases[0], status="failed"))

    def test_counts(self):
        good = packet()["counts"]
        for counts in (
            Lookalike(good),
            {"passed": 9, "failed": 0},
            dict(good, extra=0),
            dict(good, failed=False),
            dict(good, passed=9.0),
            dict(good, passed=8),
        ):
            self.changed("receipt_counts_refused", ("counts",), counts)

    def test_side_effects(self):
        self.changed("constructor_scope_refused", ("forbidden_attempts",), 1)
        self.changed("constructor_payload_refused", ("input_properties_unchanged",), 1)


if __name__ == "__main__":
    unittest.main(verbosity=2)

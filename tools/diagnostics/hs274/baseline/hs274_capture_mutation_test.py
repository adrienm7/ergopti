"""Pin every field bound and refusal of the raw HID capture reader."""

import json
import unittest

import hs274_capture as capture


def row(sequence=1, **changes):
    value = {
        "sequence": sequence,
        "device": 9,
        "timestamp": 0,
        "value": 1,
        "page": 7,
        "usage": 41,
        "has_page": True,
        "has_usage": True,
    }
    value.update(changes)
    return value


def receipt(records=None, **changes):
    records = [row()] if records is None else records
    value = {
        "coverage": "fixture_only",
        "records": records,
        "seen": len(records) if isinstance(records, list) else 1,
        "overflow": 0,
        "contention": 0,
    }
    value.update(changes)
    return "HS274_RAW_CAPTURE " + json.dumps(value) + "\n"


class PrimitiveMutationTests(unittest.TestCase):
    def test_integer_bounds(self):
        self.assertEqual(capture.integer(0, "n"), 0)
        self.assertEqual(capture.integer((1 << 64) - 1, "n"), 18446744073709551615)
        for value in (-1, 1 << 64, True, 1.0):
            with self.subTest(value):
                with self.assertRaisesRegex(ValueError, "^Invalid capture integer: n$"):
                    capture.integer(value, "n")

    def test_decimal(self):
        self.assertEqual(capture.decimal("0"), 0)
        self.assertEqual(capture.decimal("18446744073709551615"), 18446744073709551615)
        # Length limit is the two bounds' digits together.
        self.assertEqual(capture.decimal("10", 1, 10), 10)
        for value, message in (
            (5, "Expected an ASCII decimal string"),
            ("", "Expected an ASCII decimal string"),
            ("١", "Expected an ASCII decimal string"),
            ("1234", "Stream decimal is too long"),
            ("123", "Invalid capture integer: stream decimal"),
            ("01", "Noncanonical stream decimal"),
            ("0", "Invalid capture integer: stream decimal"),
        ):
            with self.subTest(value):
                with self.assertRaisesRegex(ValueError, "^" + message + "$"):
                    capture.decimal(value, 1, 99)
        for value in ("18446744073709551616", "-1"):
            with self.assertRaisesRegex(ValueError, "Invalid capture integer"):
                capture.decimal(value)

    def test_duplicate_fields(self):
        self.assertEqual(capture.unique_object([("a", 1)]), {"a": 1})
        with self.assertRaisesRegex(ValueError, "^Duplicate native capture field: a$"):
            capture.unique_object([("a", 1), ("a", 1)])

    def test_cookie(self):
        capture.validate_cookie({"has_cookie": True, "cookie": (1 << 32) - 1})
        capture.validate_cookie({"has_cookie": False, "cookie": 0})
        for value, message in (
            ({"has_cookie": 1, "cookie": 0}, "Invalid native cookie presence flag"),
            ({"has_cookie": True, "cookie": 1 << 32}, "Invalid capture integer: cookie"),
            ({"has_cookie": False, "cookie": 1}, "Absent native cookie has a value"),
        ):
            with self.subTest(value):
                with self.assertRaisesRegex(ValueError, "^" + message + "$"):
                    capture.validate_cookie(value)


class ReadMutationTests(unittest.TestCase):
    def assert_rejected(self, output, message, device=9):
        with self.assertRaisesRegex(ValueError, "^" + message + "$"):
            capture.read_capture(output, device)

    def test_receipt_envelope(self):
        self.assertEqual(capture.MARKER, "HS274_RAW_CAPTURE ")
        found, rows = capture.read_capture("x\n" + receipt(), 9)
        self.assertEqual(found["records"], [row()])
        self.assertEqual(rows, [row()])
        one = "Expected one complete native capture receipt"
        for output in ("", receipt() * 2, receipt()[:-1]):
            self.assert_rejected(output, one)
        self.assert_rejected(capture.MARKER + "[]\n", "Unexpected physical capture coverage")
        self.assert_rejected(receipt(coverage="all"), "Unexpected physical capture coverage")
        self.assert_rejected(receipt([]), "Native physical capture is empty")
        self.assert_rejected(receipt("x"), "Native physical capture is empty")
        self.assert_rejected(receipt(seen=2), "Native physical capture lost records")
        self.assert_rejected(receipt(seen=None), "Invalid capture integer: seen")
        for field in ("overflow", "contention"):
            self.assert_rejected(receipt(**{field: 1}), "Native physical capture reported " + field)
            self.assert_rejected(receipt(**{field: False}), "Invalid capture integer: " + field)
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            capture.read_capture(capture.MARKER + '{"a":1,"a":1}\n', 9)
        with self.assertRaisesRegex(ValueError, "^Invalid capture integer: expected device$"):
            capture.read_capture(receipt([row(device=0)]), 0)

    def test_record_fields(self):
        limits = (
            ("timestamp", 0, (1 << 64) - 1),
            ("value", -(1 << 63), (1 << 63) - 1),
            ("page", -(1 << 31), (1 << 31) - 1),
            ("usage", -(1 << 31), (1 << 31) - 1),
        )
        for field, low, high in limits:
            for value in (low, high):
                with self.subTest(field=field, value=value):
                    item = row(**{"has_page": False, field: value})
                    capture.read_capture(receipt([item]), 9)
            for value in (low - 1, high + 1):
                with self.subTest(field=field, value=value):
                    self.assert_rejected(
                        receipt([row(**{field: value})]), "Invalid capture integer: " + field
                    )
        self.assert_rejected(receipt([1]), "Invalid native capture record")
        self.assert_rejected(receipt([row(sequence=0)]), "Invalid capture integer: sequence")
        self.assert_rejected(receipt([row(sequence=2)]), "Native physical capture sequence gap")
        self.assert_rejected(receipt([row(device=0)]), "Invalid capture integer: device")
        self.assert_rejected(
            receipt([row(device=8)]), "Native physical capture contains another device"
        )
        for field in ("has_page", "has_usage"):
            self.assert_rejected(receipt([row(**{field: 1})]), "Invalid native usage presence flag")
        for extra in ({"has_cookie": True}, {"cookie": 0}):
            with self.assertRaisesRegex(ValueError, "cookie"):
                capture.read_capture(receipt([row(**extra)]), 9)

    def test_keyboard_selection(self):
        records = [
            row(1, has_usage=True, usage=-1, value=5),
            row(2, usage=1, value=0),
            row(3, usage=2, value=0),
            row(4, usage=3, value=0),
            row(5, usage=4),
            row(6, has_usage=False, usage=1),
            row(7, page=8),
            row(8, has_page=False),
        ]
        found, rows = capture.read_capture(receipt(records), 9)
        self.assertEqual([item["sequence"] for item in rows], [5, 6])
        self.assertEqual(len(found["records"]), 8)
        for usage in (1, 2, 3):
            self.assert_rejected(
                receipt([row(usage=usage, value=1)]),
                "Native capture contains an active HID keyboard error",
            )

    def test_escape_space_scenario(self):
        records = [
            row(1, usage=41, value=1),
            row(2, usage=41, value=0),
            row(3, usage=44, value=1),
            row(4, usage=44, value=0),
        ]
        self.assertEqual(capture.validate_capture(receipt(records), 9)["records"], records)
        for index in range(4):
            changed = [dict(item) for item in records]
            changed[index]["usage"] = 4
            with self.subTest(index):
                with self.assertRaisesRegex(
                    ValueError, "^Unexpected physical Escape/Space transitions: "
                ):
                    capture.validate_capture(receipt(changed), 9)
        anonymous = [dict(item) for item in records]
        anonymous[0]["has_usage"] = False
        with self.assertRaisesRegex(ValueError, r"\[\(None, 1\), \(41, 0\)"):
            capture.validate_capture(receipt(anonymous), 9)


if __name__ == "__main__":
    unittest.main()

# packages/services/ai/tests/common/integration/python/test_managed_ollama_operation_authority_mutation.py

"""Pin the scalars, documents and status facts of the operation authority."""

import os
from pathlib import Path
import stat
import unittest

from operation_authority_values_support import AUTHORITY, HEX, LIMIT, Refusal, alias, status


class ScalarTests(unittest.TestCase):
    """The lexical checks accept their exact range and nothing beside it."""

    def test_decimal_accepts_canonical_unsigned_64_bit_text(self):
        for text, expected in (
            ("0", 0),
            ("1", 1),
            ("9", 9),
            ("10", 10),
            ("18446744073709551615", 2**64 - 1),
        ):
            with self.subTest(text=text):
                self.assertEqual(AUTHORITY.decimal(text), expected)

    def test_decimal_refuses_every_other_spelling(self):
        for value in (
            "18446744073709551616",
            "99999999999999999999",
            "100000000000000000000",
            "",
            "00",
            "01",
            "-1",
            "+1",
            "1 ",
            "1\n",
            "1a",
            "\u0661",
            1,
            None,
            b"1",
        ):
            with self.subTest(value=value), self.assertRaises(Refusal):
                AUTHORITY.decimal(value)

    def test_hexadecimal_pins_length_and_alphabet(self):
        self.assertEqual(AUTHORITY.hexadecimal(HEX * 4), HEX * 4)
        self.assertEqual(AUTHORITY.hexadecimal(HEX * 2, 32), HEX * 2)
        for value, length in (
            (HEX * 4 + "0", 64),
            (HEX * 4 + "\n", 64),
            (HEX * 3 + HEX[:-1], 64),
            (HEX * 4, 32),
            (HEX * 2, 64),
            (HEX.upper() * 4, 64),
            ("g" * 64, 64),
            (None, 64),
            ((HEX * 4).encode(), 64),
        ):
            with self.subTest(value=value, length=length), self.assertRaises(Refusal):
                AUTHORITY.hexadecimal(value, length)

    def test_nonce_is_thirty_six_letters_digits_or_hyphens(self):
        for value in ("azAZ09-" + "x" * 29, "-" * 36):
            self.assertEqual(AUTHORITY.nonce(value), value)
        for value in ("a" * 35, "a" * 37, "a" * 36 + "\n", "a" * 35 + "_", None, b"a" * 36):
            with self.subTest(value=value), self.assertRaises(Refusal):
                AUTHORITY.nonce(value)

    def test_exact_returns_the_same_mapping_and_refuses_other_shapes(self):
        value = {"a": 1, "b": 2}
        self.assertIs(AUTHORITY.exact(value, ("b", "a")), value)
        for candidate in ({"a": 1}, {"a": 1, "b": 2, "c": 3}, ["a", "b"], None):
            with self.subTest(candidate=candidate), self.assertRaises(Refusal):
                AUTHORITY.exact(candidate, ("a", "b"))


class DocumentTests(unittest.TestCase):
    """One bounded canonical JSON document, without duplicates or special floats."""

    def test_document_reads_nested_json_up_to_the_size_limit(self):
        self.assertEqual(AUTHORITY.document(b'{"a":[1,{"b":null}]}'), {"a": [1, {"b": None}]})
        self.assertEqual(AUTHORITY.document(b"0"), 0)
        self.assertEqual(AUTHORITY.document(b"{}" + b" " * (LIMIT - 2)), {})

    def test_document_refuses_size_type_duplicates_and_malformed_json(self):
        for data in (
            b"{}" + b" " * (LIMIT - 1),
            b"",
            "{}",
            bytearray(b"{}"),
            None,
            b'{"a":1,"a":1}',
            b'{"n":{"a":1,"a":2}}',
            b'{"a":NaN}',
            b'{"a":Infinity}',
            b'{"a":-Infinity}',
            b"{",
            b'"\xff"',
        ):
            with self.subTest(data=data and data[:20]), self.assertRaises(Refusal):
                AUTHORITY.document(data)

    def test_encoded_is_sorted_compact_ascii_with_one_final_newline(self):
        self.assertEqual(
            AUTHORITY.encoded({"b": [1, 2], "a": "\u00e9"}), b'{"a":"\\u00e9","b":[1,2]}\n'
        )

    def test_encoded_bounds_the_bytes_newline_included(self):
        self.assertEqual(len(AUTHORITY.encoded("x" * (LIMIT - 3))), LIMIT)
        with self.assertRaises(Refusal):
            AUTHORITY.encoded("x" * (LIMIT - 2))

    def test_encoded_never_writes_a_special_float(self):
        with self.assertRaises(ValueError):
            AUTHORITY.encoded({"a": float("nan")})


class StatusTests(unittest.TestCase):
    """Which part of a stat result identifies a file or a directory."""

    def test_a_directory_identity_ignores_only_its_link_count(self):
        self.assertEqual(
            AUTHORITY.directory_stable(status()), AUTHORITY.directory_stable(status(st_nlink=9))
        )
        self.assertNotEqual(AUTHORITY.stable(status()), AUTHORITY.stable(status(st_nlink=9)))
        for field in ("st_dev", "st_ino", "st_uid", "st_mode"):
            for identity in (AUTHORITY.stable, AUTHORITY.directory_stable):
                with self.subTest(field=field, identity=identity.__name__):
                    self.assertNotEqual(identity(status()), identity(status(**{field: 99})))

    def test_an_observation_sees_every_content_and_identity_change(self):
        self.assertEqual(AUTHORITY.observation(status()), AUTHORITY.observation(status()))
        for field in vars(status()):
            with self.subTest(field=field):
                self.assertNotEqual(
                    AUTHORITY.observation(status()), AUTHORITY.observation(status(**{field: 99}))
                )

    def test_a_private_file_is_regular_owned_unlinked_elsewhere_and_0600(self):
        self.assertTrue(AUTHORITY.private_file(status()))
        for changes in (
            {"st_mode": stat.S_IFIFO | 0o600},
            {"st_mode": stat.S_IFDIR | 0o600},
            {"st_mode": stat.S_IFREG | 0o640},
            {"st_mode": stat.S_IFREG | 0o400},
            {"st_mode": stat.S_IFREG | 0o4600},
            {"st_uid": os.geteuid() + 1},
            {"st_nlink": 2},
            {"st_nlink": 0},
        ):
            with self.subTest(changes=changes):
                self.assertFalse(AUTHORITY.private_file(status(**changes)))

    def test_a_private_directory_is_owned_and_0700_whatever_its_links(self):
        mode = stat.S_IFDIR | 0o700
        self.assertTrue(AUTHORITY.private_directory(status(st_mode=mode, st_nlink=7)))
        for changes in (
            {"st_mode": stat.S_IFREG | 0o700},
            {"st_mode": stat.S_IFDIR | 0o750},
            {"st_mode": stat.S_IFDIR | 0o500},
            {"st_mode": mode, "st_uid": os.geteuid() + 1},
        ):
            with self.subTest(changes=changes):
                self.assertFalse(AUTHORITY.private_directory(status(**changes)))

    def test_a_reference_names_the_inode_and_hashes_only_given_data(self):
        expected = {"path": "/x/y", "device": "11", "inode": "12"}
        self.assertEqual(AUTHORITY.reference(Path("/x/y"), status()), expected)
        self.assertEqual(
            AUTHORITY.reference("/x/y", status(), b""),
            {
                **expected,
                "sha256": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
            },
        )


class SourceAliasTests(unittest.TestCase):
    """The optional alias proof carried by the authority document."""

    def test_no_alias_stays_none_and_a_valid_one_is_copied(self):
        self.assertIsNone(AUTHORITY.source_alias(None))
        value = alias(
            directory_device="4294967295",
            ancestor_device="4294967295",
            lease_device="0",
            directory_inode="18446744073709551615",
            ancestor_inode="1",
        )
        result = AUTHORITY.source_alias(value)
        self.assertEqual(result, value)
        self.assertIsNot(result, value)

    def test_each_field_refuses_its_own_first_invalid_value(self):
        cases = [
            {"version": 2},
            {"version": 0},
            {"version": True},
            {"version": 1.0},
            {"nonce": HEX * 4},
            {"nonce": None},
            {"binary_sha256": HEX * 2},
            {"extra": "1"},
        ]
        for name in ("directory", "ancestor", "lease"):
            cases += [
                {name + "_device": "4294967296"},
                {name + "_device": "x"},
                {name + "_inode": "0"},
                {name + "_inode": "18446744073709551616"},
            ]
        for changes in cases:
            with self.subTest(changes=changes), self.assertRaises(Refusal):
                AUTHORITY.source_alias(alias(**changes))
        incomplete = alias()
        del incomplete["lease_inode"]
        for value in (incomplete, {}, [], "alias"):
            with self.subTest(value=value), self.assertRaises(Refusal):
                AUTHORITY.source_alias(value)


if __name__ == "__main__":
    unittest.main()

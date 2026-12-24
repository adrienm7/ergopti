# packages/services/ai/tests/common/unit/python/test_managed_ollama_operation_authority_mutation.py
"""Closed value checks and the pinned inode of the Ollama operation handoff.

Every boundary runs on real private files in a temporary directory. A race is
played by wrapping one OS call of the module, so the change lands exactly
between two fences and only the fence under test can refuse it.
"""

import hashlib
import importlib.util
import os
from pathlib import Path
import stat
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

SOURCE = (
    Path(__file__).resolve().parents[4]
    / "src/common/adapters/python/managed_ollama_operation_authority.py"
)
SPEC = importlib.util.spec_from_file_location("operation_authority_values_under_test", SOURCE)
AUTHORITY = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(AUTHORITY)
Refusal = AUTHORITY.AuthorityRefusal

LIMIT = 16384
HEX = "0123456789abcdef"


def after(name, action):
    """Run one real OS call of the module, then ``action`` once, after its first use."""
    real, pending = getattr(os, name), [action]

    def wrapped(*arguments, **options):
        result = real(*arguments, **options)
        if pending:
            pending.pop()()
        return result

    return patch.object(os, name, wrapped)


def open_descriptors():
    """The live descriptors; the one that lists them is closed again when checked."""
    live = set()
    for name in os.listdir("/dev/fd"):
        try:
            os.fstat(int(name))
        except OSError:
            continue
        live.add(int(name))
    return live


def status(**changes):
    value = {
        "st_dev": 11,
        "st_ino": 12,
        "st_uid": os.geteuid(),
        "st_nlink": 1,
        "st_mode": stat.S_IFREG | 0o600,
        "st_size": 13,
        "st_mtime_ns": 14,
        "st_ctime_ns": 15,
    }
    value.update(changes)
    return SimpleNamespace(**value)


def alias(**changes):
    value = {
        "version": 1,
        "nonce": HEX * 2,
        "directory_device": "1",
        "directory_inode": "2",
        "ancestor_device": "3",
        "ancestor_inode": "4",
        "lease_device": "5",
        "lease_inode": "6",
        "binary_sha256": HEX * 4,
    }
    value.update(changes)
    return value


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


class PinnedFileCase(unittest.TestCase):
    """A private directory, one 0600 file, and a leak check on every test."""

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.path = self.root / "anchor.json"
        self.before = open_descriptors()
        self.addCleanup(lambda: self.assertEqual(open_descriptors(), self.before))

    def write(self, data=b"", path=None):
        path = path or self.path
        path.write_bytes(data)
        path.chmod(0o600)
        return path

    def ref(self, data=None, **changes):
        value = self.path.stat()
        result = {
            "path": str(self.path),
            "device": str(value.st_dev),
            "inode": str(value.st_ino),
        }
        if data is not None:
            result["sha256"] = hashlib.sha256(data).hexdigest()
        result.update(changes)
        return result

    def pin(self, ref, **options):
        pinned = AUTHORITY.PinnedFile(ref, **options)
        self.addCleanup(pinned.close)
        return pinned

    def refuse(self, ref, error=Refusal, **options):
        with self.assertRaises(error):
            AUTHORITY.PinnedFile(ref, **options)
        self.assertEqual(open_descriptors(), self.before, "a refused pin keeps no descriptor")

    def replace_name(self):
        """Another private file takes the name; the pinned inode keeps its own data."""
        self.path.rename(self.root / "moved.json")
        self.write()

    def append(self):
        with self.path.open("ab") as stream:
            stream.write(b"x")


class PinnedReadTests(PinnedFileCase):
    """An exact read of one published file."""

    def test_a_read_pin_holds_the_exact_bytes_and_repeats_its_reference(self):
        self.write(b"payload")
        ref = self.ref(b"payload")
        pinned = self.pin(ref)
        self.assertEqual(pinned.data, b"payload")
        self.assertTrue(pinned.published)
        self.assertEqual(pinned.ref(), ref)
        with self.assertRaises(Refusal):
            pinned.publish({})
        self.assertEqual(self.path.read_bytes(), b"payload")

    def test_the_read_descriptor_cannot_write(self):
        self.write(b"payload")
        with self.assertRaises(OSError):
            os.write(self.pin(self.ref(b"payload")).descriptor, b"x")

    def test_the_size_limit_is_inclusive(self):
        data = b"x" * LIMIT
        self.write(data)
        self.assertEqual(self.pin(self.ref(data)).data, data)

    def test_one_byte_over_the_limit_is_refused(self):
        data = b"x" * (LIMIT + 1)
        self.write(data)
        self.refuse(self.ref(data))

    def test_a_malformed_reference_is_refused(self):
        self.write(b"payload")
        good = self.ref(b"payload")
        for changes in (
            {"sha256": hashlib.sha256(b"other").hexdigest()},
            {"sha256": good["sha256"].upper()},
            {"path": self.path},
            {"path": "anchor.json"},
            {"path": str(self.path) + "\0"},
            {"device": str(int(good["device"]) + 1)},
            {"inode": str(int(good["inode"]) + 1)},
            {"device": int(good["device"])},
            {"inode": int(good["inode"])},
            {"extra": "1"},
        ):
            with self.subTest(changes=changes):
                self.refuse({**good, **changes})
        self.refuse(self.ref())

    def test_a_file_that_is_not_private_is_refused(self):
        self.write(b"payload")
        ref = self.ref(b"payload")
        self.path.chmod(0o644)
        self.refuse(ref)
        self.path.chmod(0o600)
        os.link(self.path, self.root / "second-name")
        self.refuse(ref)

    def test_a_symbolic_link_is_never_followed(self):
        target = self.write(b"payload", self.root / "target.json")
        ref = {**self.ref_of(target, b"payload"), "path": str(self.path)}
        self.path.symlink_to(target)
        self.refuse(ref, OSError)

    def ref_of(self, path, data):
        value = path.stat()
        return {
            "path": str(path),
            "device": str(value.st_dev),
            "inode": str(value.st_ino),
            "sha256": hashlib.sha256(data).hexdigest(),
        }

    def test_a_short_read_is_refused_even_when_its_digest_matches(self):
        self.write(b"payload")
        with patch.object(os, "read", return_value=b"pay"):
            self.refuse(self.ref(b"pay"))

    def test_a_change_during_the_read_is_refused(self):
        for change in (self.append, self.replace_name):
            with self.subTest(change=change.__name__):
                self.write(b"payload")
                ref = self.ref(b"payload")
                with after("read", change):
                    self.refuse(ref)


class PinnedWriteTests(PinnedFileCase):
    """One write into the inode the caller reserved."""

    def test_a_reserved_file_is_published_once_and_durably(self):
        self.write()
        reserved = self.ref()
        pinned = self.pin(reserved, writable=True)
        self.assertEqual(pinned.ref(), reserved)
        self.assertFalse(pinned.published)
        self.assertEqual(pinned.data, b"")
        synced = []
        real = os.fsync
        with patch.object(
            os,
            "fsync",
            lambda descriptor: (synced.append(os.fstat(descriptor).st_size), real(descriptor)),
        ):
            result = pinned.publish({"b": 1, "a": 2})
        expected = b'{"a":2,"b":1}\n'
        self.assertEqual(self.path.read_bytes(), expected)
        self.assertEqual(synced, [len(expected)], "the complete file is flushed once")
        self.assertEqual(result, self.ref(expected))
        self.assertEqual(pinned.ref(), result)
        with self.assertRaises(Refusal):
            pinned.publish({"c": 3})
        self.assertEqual(self.path.read_bytes(), expected)

    def test_partial_writes_continue_where_they_stopped(self):
        self.write()
        pinned = self.pin(self.ref(), writable=True)
        real = os.write
        with patch.object(os, "write", lambda descriptor, data: real(descriptor, data[:1])):
            pinned.publish({"name": "value"})
        self.assertEqual(self.path.read_bytes(), b'{"name":"value"}\n')

    def test_a_write_that_makes_no_progress_is_refused(self):
        self.write()
        pinned = self.pin(self.ref(), writable=True)
        # The second call would end an implementation that retried forever.
        with patch.object(os, "write", side_effect=[0, OSError("retried")]):
            with self.assertRaises(Refusal):
                pinned.publish({})
        self.assertFalse(pinned.published)

    def test_a_reserved_file_must_be_empty_and_carry_no_digest(self):
        self.write(b"x")
        self.refuse(self.ref(), writable=True)
        self.write()
        self.refuse(self.ref(b""), writable=True)

    def test_a_name_replaced_just_after_the_open_is_refused(self):
        self.write()
        ref = self.ref()
        with after("open", self.replace_name):
            self.refuse(ref, writable=True)

    def test_a_change_before_the_publication_is_refused_unwritten(self):
        self.write()
        pinned = self.pin(self.ref(), writable=True)
        self.append()
        with self.assertRaises(Refusal):
            pinned.publish({})
        self.assertEqual(self.path.read_bytes(), b"x")

    def test_a_change_during_the_flush_is_refused(self):
        changes = {
            "permissions": lambda: self.path.chmod(0o644),
            "second link": lambda: os.link(self.path, self.root / "second-name"),
            "extra byte": self.append,
            "name": self.replace_name,
        }
        for name, change in changes.items():
            with self.subTest(change=name):
                (self.root / "second-name").unlink(missing_ok=True)
                self.path.unlink(missing_ok=True)
                self.write()
                pinned = self.pin(self.ref(), writable=True)
                with after("fsync", change), self.assertRaises(Refusal):
                    pinned.publish({})
                self.assertFalse(pinned.published)

    def test_a_fence_sees_the_pinned_inode_and_the_name(self):
        self.write()
        pinned = self.pin(self.ref(), writable=True)
        pinned.fence()
        self.replace_name()
        with self.assertRaises(Refusal):
            pinned.fence()
        with self.assertRaises(Refusal):
            pinned.ref()

    def test_a_closed_pin_refuses_and_closes_only_once(self):
        self.write()
        pinned = self.pin(self.ref(), writable=True)
        pinned.close()
        self.assertEqual(open_descriptors(), self.before)
        reused = os.open(self.path, os.O_RDONLY)
        try:
            pinned.close()
            os.fstat(reused)
        finally:
            os.close(reused)
        with self.assertRaises(Refusal):
            pinned.fence()


class PinnedParentTests(PinnedFileCase):
    """With a directory descriptor only the file name is resolved."""

    def setUp(self):
        super().setUp()
        self.write(b"payload")
        self.parent = os.open(self.root, os.O_RDONLY | os.O_DIRECTORY)
        self.before = open_descriptors()
        # Cleanups run last in, first out: the pin closes before its parent.
        self.addCleanup(lambda: self.before.discard(self.parent))
        self.addCleanup(os.close, self.parent)

    def test_the_name_is_resolved_in_the_open_directory(self):
        ref = self.ref(b"payload", path="/ergopti-missing-directory/anchor.json")
        pinned = self.pin(ref, parent_fd=self.parent)
        self.assertEqual(pinned.data, b"payload")
        self.assertEqual(pinned.ref(), ref)

    def test_a_replacement_in_the_open_directory_is_seen(self):
        pinned = self.pin(self.ref(b"payload"), parent_fd=self.parent)
        self.replace_name()
        with self.assertRaises(Refusal):
            pinned.fence()

    def test_the_entry_itself_is_compared_when_a_link_takes_its_name(self):
        pinned = self.pin(self.ref(b"payload"), parent_fd=self.parent)
        moved = self.root / "moved.json"
        self.path.rename(moved)
        self.path.symlink_to(moved)
        # The rename alone changes ctime: compare against the inode as it is now.
        pinned.expected = AUTHORITY.observation(moved.stat())
        with self.assertRaises(Refusal):
            pinned.fence()


if __name__ == "__main__":
    unittest.main()

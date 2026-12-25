# packages/services/ai/tests/common/integration/python/test_managed_ollama_operation_authority_files_mutation.py

"""Pin how the operation authority creates and binds its private files."""

import hashlib
import json
import os
from pathlib import Path
import stat
import unittest

from operation_authority_files_support import (
    AUTHORITY,
    BOOT,
    NAMES,
    NONCE,
    OPERATION,
    POLICY,
    SECOND,
    TOKEN,
    FilesCase,
    Refusal,
    after,
    alias,
    clock,
    open_descriptors,
    owner,
)


class CreationTests(FilesCase):
    """The private directory exists, empty of authority, before any request."""

    def test_two_empty_private_files_are_reserved_beside_the_anchor(self):
        files = self.create()
        self.assertEqual(stat.S_IMODE(self.directory.stat().st_mode), 0o700)
        self.assertEqual(sorted(os.listdir(self.directory)), NAMES)
        for name, pinned in zip(NAMES, (files.authority, files.window)):
            path = self.directory / name
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
            self.assertEqual(path.read_bytes(), b"")
            self.assertEqual(pinned.ref(), self.ref(path))
        self.assertEqual(files.anchor.ref(), self.ref(self.anchor))
        self.assertEqual((files.bound, files.sealed), (False, False))
        files.directory_fence()

    def test_closing_twice_releases_every_descriptor_once(self):
        files = self.create()
        files.close()
        self.assertEqual(open_descriptors(), self.before)
        reused = os.open(self.anchor, os.O_RDONLY)
        try:
            files.close()
            os.fstat(reused)
        finally:
            os.close(reused)
        with self.assertRaises(Refusal):
            files.directory_fence()

    def test_an_invalid_nonce_reserves_nothing(self):
        with self.assertRaises(Refusal):
            AUTHORITY.OperationFiles(self.reserve(), "short")
        self.assertFalse(self.directory.exists())

    def test_an_existing_directory_is_never_adopted(self):
        ref = self.reserve()
        self.directory.mkdir(0o700)
        with self.assertRaises(FileExistsError):
            AUTHORITY.OperationFiles(ref, NONCE)
        self.assertEqual(os.listdir(self.directory), [])
        self.assertEqual(open_descriptors(), self.before)

    def test_a_directory_changed_as_it_is_opened_gets_no_file(self):
        for change, call in ((self.intrude, "mkdir"), (self.replace_directory, "open")):
            with self.subTest(change=change.__name__):
                ref = self.reserve()
                # The anchor is the first file opened, the directory the second.
                with after(call, change, calls=2 if call == "open" else 1):
                    with self.assertRaises(Refusal):
                        AUTHORITY.OperationFiles(ref, NONCE)
                self.assertFalse((self.directory / "authority.json").exists())
                self.assertEqual(open_descriptors(), self.before)

    def test_a_directory_replaced_by_a_link_is_not_followed(self):
        ref = self.reserve()
        elsewhere = self.root / "elsewhere"

        def link():
            self.directory.rename(elsewhere)
            self.directory.symlink_to(elsewhere)

        with after("mkdir", link), self.assertRaises(OSError):
            AUTHORITY.OperationFiles(ref, NONCE)
        self.assertEqual(os.listdir(elsewhere), [])

    def test_a_directory_created_without_its_full_mode_gets_no_file(self):
        ref = self.reserve()
        previous = os.umask(0o100)
        try:
            with self.assertRaises(Refusal):
                AUTHORITY.OperationFiles(ref, NONCE)
        finally:
            os.umask(previous)
        self.directory.chmod(0o700)
        self.assertEqual(os.listdir(self.directory), [])

    def test_the_files_stay_in_the_original_directory_when_it_is_moved(self):
        ref = self.reserve()
        moved = self.root / "moved"
        # The anchor, the directory, then the first of its two files.
        with after("open", lambda: self.directory.rename(moved), calls=3):
            files = AUTHORITY.OperationFiles(ref, NONCE)
        self.addCleanup(files.close)
        self.assertEqual(sorted(os.listdir(moved)), NAMES)
        with self.assertRaises(FileNotFoundError):
            files.directory_fence()

    def test_a_planted_file_is_never_adopted(self):
        ref = self.reserve()

        def plant():
            (self.directory / "window.json").write_bytes(b"planted")

        with after("mkdir", plant), self.assertRaises(FileExistsError):
            AUTHORITY.OperationFiles(ref, NONCE)
        self.assertEqual(self.content("window.json"), b"planted")
        self.assertEqual(open_descriptors(), self.before)

    def test_the_directory_fence_sees_mode_name_and_entries(self):
        for name, change in (
            ("mode", lambda: self.directory.chmod(0o750)),
            ("entry", self.intrude),
            ("name", self.replace_directory),
        ):
            with self.subTest(change=name):
                files = self.create()
                change()
                with self.assertRaises(Refusal):
                    files.directory_fence()


class BindTests(FilesCase):
    """The authority is written once, from an admitted owner that sent nothing."""

    def test_the_authority_names_the_whole_original_operation(self):
        for source_alias in (None, alias()):
            with self.subTest(source_alias=source_alias):
                files = self.create()
                original = owner(source_alias=source_alias)
                seen = []

                def session(value):
                    seen.append(value)
                    return {**value, "checked": "session"}

                def listener(value):
                    seen.append(value)
                    return {**value, "checked": "listener"}

                files.bind(original, POLICY, session, listener)
                self.assertEqual(seen, [original.session, original.listener])
                self.assertIsNot(seen[0], original.session)
                self.assertIsNot(seen[1], original.listener)
                data = self.content("authority.json")
                self.assertEqual(
                    json.loads(data),
                    {
                        "version": 1,
                        "nonce": NONCE,
                        "operation": OPERATION,
                        "executable": "/opt/ergopti/ollama",
                        "session": {**original.session, "checked": "session"},
                        "lease_id": hashlib.sha256(TOKEN.encode()).hexdigest(),
                        "listener": {**original.listener, "checked": "listener"},
                        "source_alias": source_alias,
                        "contract_sha256": "d3" * 32,
                        "catalogue_sha256": "e4" * 32,
                        "policy": POLICY,
                    },
                )
                self.assertEqual(
                    files.authority_ref, self.ref(self.directory / "authority.json", data)
                )
                self.assertTrue(files.bound)
                self.assertEqual(self.content("window.json"), b"")

    def test_an_owner_without_an_alias_attribute_has_none(self):
        self.bound()
        self.assertIsNone(json.loads(self.content("authority.json"))["source_alias"])

    def test_an_owner_in_the_wrong_state_is_refused_before_validation(self):
        for changes in ({"admitted": False}, {"submitted": True}, {"listener": None}):
            with self.subTest(changes=changes):
                files = self.create()
                calls = []
                with self.assertRaises(Refusal):
                    files.bind(owner(**changes), POLICY, calls.append, calls.append)
                self.assertEqual(calls, [])
                self.assertEqual(self.content("authority.json"), b"")

    def test_a_second_bind_is_refused_before_validation(self):
        files = self.bound()
        calls = []
        with self.assertRaises(Refusal):
            files.bind(owner(), POLICY, calls.append, calls.append)
        self.assertEqual(calls, [])

    def test_a_changed_directory_is_refused_before_validation(self):
        files = self.create()
        self.intrude()
        calls = []
        with self.assertRaises(Refusal):
            files.bind(owner(), POLICY, calls.append, calls.append)
        self.assertEqual(calls, [])

    def test_an_inconsistent_owner_is_refused_unwritten(self):
        for changes in (
            {"listener": {"pid": 9, "device": "6", "inode": "8"}},
            {"listener": {"pid": 9, "device": "7", "inode": "9"}},
            {"executable": "ollama"},
            {"executable": "/opt/ollama\0"},
            {"executable": Path("/opt/ollama")},
            {"source_alias": alias(binary_sha256="a0" * 32)},
            {"source_alias": alias(version=2)},
            {"operation": "ab" * 32},
            {"contract_sha256": "d3" * 16},
            {"catalogue_sha256": "e4" * 16},
        ):
            with self.subTest(changes=changes):
                files = self.create()
                with self.assertRaises(Refusal):
                    files.bind(owner(**changes), POLICY, dict, dict)
                self.assertEqual(self.content("authority.json"), b"")
                self.assertFalse(files.bound)

    def test_each_policy_value_accepts_exactly_its_range(self):
        for changes in (
            {"retirement_ms": 1, "idle_ms": 1, "maximum_bytes": 1},
            {"retirement_ms": 2**31 - 1, "idle_ms": 2**31 - 1, "maximum_bytes": 65536},
        ):
            self.bound(**changes)
            self.assertEqual(json.loads(self.content("authority.json"))["policy"], changes)
        for changes in (
            {"retirement_ms": 0},
            {"retirement_ms": 2**31},
            {"retirement_ms": True},
            {"idle_ms": 0},
            {"idle_ms": 2**31},
            {"idle_ms": 1.0},
            {"maximum_bytes": 0},
            {"maximum_bytes": 65537},
            {"maximum_bytes": "1"},
            {"extra": 1},
        ):
            with self.subTest(changes=changes), self.assertRaises(Refusal):
                self.bound(**changes)

    def test_the_policy_is_copied_from_its_caller(self):
        files, policy = self.create(), dict(POLICY)
        files.bind(owner(), policy, dict, dict)
        policy["retirement_ms"] = 1
        with clock(SECOND, SECOND):
            files.seal_window(3, lambda remaining: BOOT)
        self.assertEqual(json.loads(self.content("window.json"))["retirement_ms"], 2000)


if __name__ == "__main__":
    unittest.main()

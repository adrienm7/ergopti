# packages/services/ai/tests/common/integration/python/test_managed_ollama_operation_authority_read_mutation.py

"""Reader side of the Ollama operation handoff, from one exact anchor.

Each case writes a complete handoff with every reference and digest
recomputed, then changes one field: the refusal can only come from the check
of that field, never from a stale digest beside it.
"""

import copy
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

SOURCE = (
    Path(__file__).resolve().parents[4]
    / "src"
    / "common"
    / "adapters"
    / "python"
    / "managed_ollama_operation_authority.py"
)
SPEC = importlib.util.spec_from_file_location("operation_authority_read_under_test", SOURCE)
AUTHORITY = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(AUTHORITY)
Refusal = AUTHORITY.AuthorityRefusal

NONCE = "01234567-89ab-cdef-0123-456789abcdef"
BOOT = "fedcba98-7654-3210-fedc-ba9876543210"
OPERATION = "ab" * 16
BINARY = "b1" * 32
TOKEN = "c2" * 32
STARTED = 5_000_000_000
ALIAS = {
    "version": 1,
    "nonce": "f5" * 16,
    "directory_device": "1",
    "directory_inode": "2",
    "ancestor_device": "3",
    "ancestor_inode": "4",
    "lease_device": "5",
    "lease_inode": "6",
    "binary_sha256": BINARY,
}
AUTHORITY_DOCUMENT = {
    "version": 1,
    "nonce": NONCE,
    "operation": OPERATION,
    "executable": "/opt/ergopti/ollama",
    "session": {"token": TOKEN, "binary_sha256": BINARY, "device": "7", "inode": "8"},
    "lease_id": hashlib.sha256(TOKEN.encode()).hexdigest(),
    "listener": {"pid": 9, "device": "7", "inode": "8"},
    "source_alias": None,
    "contract_sha256": "d3" * 32,
    "catalogue_sha256": "e4" * 32,
    "policy": {"retirement_ms": 2000, "idle_ms": 3000, "maximum_bytes": 4096},
}
WINDOW_DOCUMENT = {
    "version": 1,
    "nonce": NONCE,
    "operation": OPERATION,
    "boot_session": BOOT,
    "started_monotonic_ns": str(STARTED),
    "deadline_monotonic_ns": str(STARTED + 1_000_000_000),
    "retirement_ms": 2000,
}


def open_descriptors():
    live = set()
    for name in os.listdir("/dev/fd"):
        try:
            os.fstat(int(name))
        except OSError:
            continue
        live.add(int(name))
    return live


class ReadCase(unittest.TestCase):
    """One fresh handoff per call, and a descriptor leak check on every test."""

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.before = open_descriptors()
        self.addCleanup(lambda: self.assertEqual(open_descriptors(), self.before))
        self.count = 0

    def write(self, path, document):
        data = json.dumps(document).encode()
        path.write_bytes(data)
        path.chmod(0o600)
        return {**self.reference(path), "sha256": hashlib.sha256(data).hexdigest()}

    def reference(self, path):
        value = path.stat()
        return {"path": str(path), "device": str(value.st_dev), "inode": str(value.st_ino)}

    def handoff(self, authority=None, window=None, anchor=None):
        """Write the three documents, each with the given fields changed; return the anchor."""
        self.count += 1
        self.anchor = self.root / ("anchor-" + str(self.count))
        self.directory = Path(str(self.anchor) + ".operation")
        self.directory.mkdir(0o700)
        authority_ref = self.write(
            self.directory / "authority.json",
            {**copy.deepcopy(AUTHORITY_DOCUMENT), **(authority or {})},
        )
        window_ref = self.write(
            self.directory / "window.json",
            {**WINDOW_DOCUMENT, "authority_sha256": authority_ref["sha256"], **(window or {})},
        )
        self.document = {
            "version": 1,
            "nonce": NONCE,
            "operation": OPERATION,
            "directory": self.reference(self.directory),
            "authority": authority_ref,
            "window": window_ref,
        }
        if anchor is not None:
            self.document.update(anchor(self.document))
        return self.write(self.anchor, self.document)

    def read(self, ref, nonce=NONCE, operation=OPERATION, session=dict, listener=dict):
        result = AUTHORITY.ReadOperation(ref, nonce, operation, session, listener)
        self.addCleanup(result.close)
        return result

    def refuse(self, ref, **options):
        with self.assertRaises(Refusal):
            self.read(ref, **options)
        self.assertEqual(open_descriptors(), self.before, "a refused read keeps no descriptor")


class AcceptanceTests(ReadCase):
    """A valid handoff returns its three documents, validated."""

    def test_the_documents_are_returned_with_the_validated_session_and_listener(self):
        ref = self.handoff()
        seen = []

        def session(value):
            seen.append(value)
            return {**value, "checked": "session"}

        def listener(value):
            seen.append(value)
            return {**value, "checked": "listener"}

        result = self.read(ref, session=session, listener=listener)
        original = AUTHORITY_DOCUMENT
        self.assertEqual(seen, [original["session"], original["listener"]])
        self.assertEqual(
            result.value,
            {
                **original,
                "session": {**original["session"], "checked": "session"},
                "listener": {**original["listener"], "checked": "listener"},
            },
        )
        self.assertEqual(
            result.clock,
            {**WINDOW_DOCUMENT, "authority_sha256": self.document["authority"]["sha256"]},
        )
        self.assertEqual(result.handoff, self.document)
        self.assertEqual(result.directory, self.directory)
        result.fence()

    def test_the_widest_values_are_accepted(self):
        limit = 2**31 - 1
        for name, authority, window in (
            ("alias", {"source_alias": ALIAS}, {}),
            (
                "smallest policy",
                {"policy": {"retirement_ms": 1, "idle_ms": 1, "maximum_bytes": 1}},
                {"retirement_ms": 1, "deadline_monotonic_ns": str(STARTED + 1)},
            ),
            (
                "largest policy",
                {"policy": {"retirement_ms": limit, "idle_ms": limit, "maximum_bytes": 65536}},
                {
                    "retirement_ms": limit,
                    "deadline_monotonic_ns": str(STARTED + limit * 1_000_000),
                },
            ),
        ):
            with self.subTest(name=name):
                result = self.read(self.handoff(authority, window))
                self.assertEqual(result.value["source_alias"], authority.get("source_alias"))

    def test_closing_twice_releases_every_descriptor_once(self):
        result = self.read(self.handoff())
        result.close()
        self.assertEqual(open_descriptors(), self.before)
        reused = os.open(self.anchor, os.O_RDONLY)
        try:
            result.close()
            os.fstat(reused)
        finally:
            os.close(reused)
        with self.assertRaises(Refusal):
            result.fence()


class AnchorTests(ReadCase):
    """The anchor belongs to the caller's operation and to its own directory."""

    def test_each_anchor_field_is_checked(self):
        elsewhere = str(self.root / "elsewhere")
        for name, change in {
            "version 2": lambda d: {"version": 2},
            "version true": lambda d: {"version": True},
            "version float": lambda d: {"version": 1.0},
            "nonce": lambda d: {"nonce": "x" * 36},
            "operation": lambda d: {"operation": "cd" * 16},
            "extra field": lambda d: {"extra": 1},
            "directory digest": lambda d: {"directory": {**d["directory"], "sha256": "a" * 64}},
            "directory path": lambda d: {"directory": {**d["directory"], "path": elsewhere}},
            "directory device": lambda d: {"directory": {**d["directory"], "device": "999999"}},
            "directory inode": lambda d: {"directory": {**d["directory"], "inode": "1"}},
            "directory inode number": lambda d: {
                "directory": {**d["directory"], "inode": int(d["directory"]["inode"])}
            },
            "authority path": lambda d: {"authority": {**d["authority"], "path": elsewhere}},
            "window path": lambda d: {"window": {**d["window"], "path": elsewhere}},
            # Same final name, so the open itself succeeds in the pinned directory.
            "authority elsewhere": lambda d: {
                "authority": {**d["authority"], "path": elsewhere + "/authority.json"}
            },
            "window elsewhere": lambda d: {
                "window": {**d["window"], "path": elsewhere + "/window.json"}
            },
            "authority digest": lambda d: {"authority": {**d["authority"], "sha256": "a" * 64}},
            "window digest": lambda d: {"window": {**d["window"], "sha256": "a" * 64}},
        }.items():
            with self.subTest(name=name):
                self.refuse(self.handoff(anchor=change))

    def test_another_caller_operation_is_refused(self):
        self.refuse(self.handoff(), nonce="x" * 36)
        self.refuse(self.handoff(), operation="cd" * 16)

    def test_a_malformed_caller_identity_is_refused_even_when_the_files_repeat_it(self):
        for name in ("nonce", "operation"):
            with self.subTest(name=name):
                change = {name: "short"}
                ref = self.handoff(change, change, lambda d: change)
                self.refuse(ref, **change)

    def test_a_directory_that_is_not_private_is_refused(self):
        ref = self.handoff()
        self.directory.chmod(0o750)
        self.refuse(ref)

    def test_a_directory_reached_through_a_link_is_refused(self):
        ref = self.handoff()
        moved = self.root / "moved"
        self.directory.rename(moved)
        self.directory.symlink_to(moved)
        with self.assertRaises(OSError):
            self.read(ref)
        self.assertEqual(open_descriptors(), self.before)


class AuthorityTests(ReadCase):
    """Each field of the authority document."""

    def test_each_authority_field_is_checked(self):
        session, policy = AUTHORITY_DOCUMENT["session"], AUTHORITY_DOCUMENT["policy"]
        listener = AUTHORITY_DOCUMENT["listener"]
        cases = [
            {"version": 2},
            {"version": True},
            {"version": 1.0},
            {"nonce": "x" * 36},
            {"operation": "cd" * 16},
            {"extra": 1},
            {"executable": "ollama"},
            {"executable": "/opt/ollama\0"},
            {"executable": 1},
            {"lease_id": "a0" * 32},
            {"listener": {**listener, "device": "6"}},
            {"listener": {**listener, "inode": "9"}},
            {"source_alias": {**ALIAS, "version": 2}},
            {"source_alias": {**ALIAS, "binary_sha256": "a0" * 32}},
            {"source_alias": {}},
            {"contract_sha256": "d3" * 16},
            {"catalogue_sha256": "e4" * 16},
            {"session": {**session, "token": "a0" * 32}},
            {"policy": {**policy, "extra": 1}},
            {"policy": {**policy, "idle_ms": 0}},
            {"policy": {**policy, "idle_ms": 2**31}},
            {"policy": {**policy, "idle_ms": True}},
            {"policy": {**policy, "maximum_bytes": 0}},
            {"policy": {**policy, "maximum_bytes": 65537}},
            {"policy": {**policy, "maximum_bytes": 1.0}},
        ]
        for changes in cases:
            with self.subTest(changes=changes):
                self.refuse(self.handoff(changes))

    def test_the_retirement_policy_is_bounded_even_when_the_window_agrees(self):
        for value, delay in ((2**31, 1), (True, 1), (2000.0, 1)):
            with self.subTest(value=value):
                self.refuse(
                    self.handoff(
                        {"policy": {**AUTHORITY_DOCUMENT["policy"], "retirement_ms": value}},
                        {
                            "retirement_ms": int(value),
                            "deadline_monotonic_ns": str(STARTED + delay),
                        },
                    )
                )


class WindowTests(ReadCase):
    """Each field of the cleanup clock."""

    def test_each_window_field_is_checked(self):
        for changes in (
            {"version": 2},
            {"version": True},
            {"version": 1.0},
            {"nonce": "x" * 36},
            {"operation": "cd" * 16},
            {"extra": 1},
            {"authority_sha256": "a0" * 32},
            {"retirement_ms": 1999},
            {"retirement_ms": 2000.0},
            {"started_monotonic_ns": STARTED},
            {"deadline_monotonic_ns": STARTED + 1},
            {"deadline_monotonic_ns": str(STARTED)},
            {"deadline_monotonic_ns": str(STARTED - 1)},
            {"deadline_monotonic_ns": str(STARTED + 2_000_000_001)},
            {"boot_session": None},
            {"boot_session": BOOT.upper()},
            {"boot_session": BOOT + "\n"},
            {"boot_session": BOOT + "0"},
            {"boot_session": "0" + BOOT},
            {"boot_session": BOOT[1:]},
            {"boot_session": BOOT[:-1]},
            {"boot_session": BOOT.replace("-", "")},
            {"boot_session": "fedcba98-7654-3210-ba9876543210"},
            {"boot_session": "fedcba98-7654-3210-fedc-fedc-ba9876543210"},
        ):
            with self.subTest(changes=changes):
                self.refuse(self.handoff(window=changes))


class FenceTests(ReadCase):
    """A handoff that changes while or after it is read stops being trusted."""

    def changes(self):
        def append(path):
            with path.open("ab") as stream:
                stream.write(b"x")

        def replace():
            self.directory.rename(self.root / ("moved-" + str(self.count)))
            self.directory.mkdir(0o700)

        return {
            "anchor": lambda: append(self.anchor),
            "authority": lambda: append(self.directory / "authority.json"),
            "window": lambda: append(self.directory / "window.json"),
            "extra entry": lambda: (self.directory / "stranger").touch(),
            "directory mode": lambda: self.directory.chmod(0o750),
            "directory name": replace,
        }

    def test_a_change_after_the_read_is_seen(self):
        for name in self.changes():
            with self.subTest(change=name):
                result = self.read(self.handoff())
                result.fence()
                self.changes()[name]()
                with self.assertRaises(Refusal):
                    result.fence()

    def test_a_directory_moved_during_the_read_is_a_refusal(self):
        # Its files are read from the directory already open, then the name is fenced.
        for calls in (2, 3):
            with self.subTest(calls=calls):
                ref = self.handoff()
                real, opened = os.open, []

                def replace(*arguments, **options):
                    descriptor = real(*arguments, **options)
                    opened.append(descriptor)
                    if len(opened) == calls:
                        self.changes()["directory name"]()
                    return descriptor

                with patch.object(os, "open", replace):
                    self.refuse(ref)
                self.assertEqual(len(opened), 4, "anchor, directory, authority, window")

    def test_a_change_during_the_validation_is_refused(self):
        for name in self.changes():
            with self.subTest(change=name):
                ref = self.handoff()

                def session(value):
                    self.changes()[name]()
                    return value

                with self.assertRaises(Refusal):
                    self.read(ref, session=session)


if __name__ == "__main__":
    unittest.main()

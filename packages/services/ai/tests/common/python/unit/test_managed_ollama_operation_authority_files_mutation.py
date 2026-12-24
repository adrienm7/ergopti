# packages/services/ai/tests/common/unit/python/test_managed_ollama_operation_authority_files_mutation.py
"""Writer side of the Ollama operation handoff: create, bind, seal, remove.

The files are real and private in a temporary directory; only the monotonic
clock is replaced, so each deadline is exact to the nanosecond.
"""

import hashlib
import importlib.util
import json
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
SPEC = importlib.util.spec_from_file_location("operation_authority_files_under_test", SOURCE)
AUTHORITY = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(AUTHORITY)
Refusal = AUTHORITY.AuthorityRefusal

NONCE = "01234567-89ab-cdef-0123-456789abcdef"
BOOT = "01234567-89ab-cdef-0123-456789abcdef"
OPERATION = "ab" * 16
BINARY = "b1" * 32
TOKEN = "c2" * 32
SECOND = 1_000_000_000
NAMES = ["authority.json", "window.json"]
POLICY = {"retirement_ms": 2000, "idle_ms": 3000, "maximum_bytes": 4096}


def after(name, action, calls=1):
    """Run the module's real OS calls, and ``action`` once after call number ``calls``."""
    real, seen = getattr(os, name), []

    def wrapped(*arguments, **options):
        result = real(*arguments, **options)
        seen.append(name)
        if len(seen) == calls:
            action()
        return result

    return patch.object(os, name, wrapped)


def clock(*readings):
    """A monotonic clock that returns each reading once."""
    return patch.object(
        AUTHORITY, "time", SimpleNamespace(monotonic_ns=lambda values=iter(readings): next(values))
    )


def open_descriptors():
    live = set()
    for name in os.listdir("/dev/fd"):
        try:
            os.fstat(int(name))
        except OSError:
            continue
        live.add(int(name))
    return live


def owner(**changes):
    value = {
        "admitted": True,
        "submitted": False,
        "session": {"token": TOKEN, "binary_sha256": BINARY, "device": "7", "inode": "8"},
        "listener": {"pid": 9, "device": "7", "inode": "8"},
        "executable": "/opt/ergopti/ollama",
        "operation": OPERATION,
        "contract_sha256": "d3" * 32,
        "catalogue_sha256": "e4" * 32,
    }
    value.update(changes)
    return SimpleNamespace(**value)


def alias(**changes):
    value = {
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
    value.update(changes)
    return value


class FilesCase(unittest.TestCase):
    """A reserved empty anchor, and a descriptor leak check on every test."""

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.before = open_descriptors()
        self.addCleanup(lambda: self.assertEqual(open_descriptors(), self.before))
        self.count = 0

    def reserve(self):
        self.count += 1
        self.anchor = self.root / ("anchor-" + str(self.count))
        self.anchor.touch()
        self.anchor.chmod(0o600)
        self.directory = Path(str(self.anchor) + ".operation")
        return self.ref(self.anchor)

    def ref(self, path, data=None):
        value = path.stat()
        result = {"path": str(path), "device": str(value.st_dev), "inode": str(value.st_ino)}
        if data is not None:
            result["sha256"] = hashlib.sha256(data).hexdigest()
        return result

    def create(self):
        files = AUTHORITY.OperationFiles(self.reserve(), NONCE)
        self.addCleanup(files.close)
        return files

    def bound(self, **policy):
        files = self.create()
        files.bind(owner(), {**POLICY, **policy}, dict, dict)
        return files

    def intrude(self):
        (self.directory / "stranger").touch()

    def replace_directory(self):
        """An empty private directory takes the name of the original one."""
        self.directory.rename(self.root / ("moved-" + str(self.count)))
        self.directory.mkdir(0o700)

    def touch_file(self, name):
        with (self.directory / name).open("ab") as stream:
            stream.write(b"x")

    def content(self, name):
        return (self.directory / name).read_bytes()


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


class SealTests(FilesCase):
    """The window keeps the original cleanup clock; the anchor is written last."""

    def test_the_window_and_the_anchor_are_sealed_together(self):
        files = self.bound()
        remaining = []

        def boot(seconds):
            remaining.append(seconds)
            self.assertEqual(self.anchor.read_bytes(), b"")
            return BOOT

        with clock(SECOND, SECOND + SECOND // 2):
            files.seal_window(2.5, boot)
        self.assertEqual(remaining, [1.0], "the boot probe gets what is left of the deadline")
        self.assertTrue(files.sealed)
        authority, window = self.content("authority.json"), self.content("window.json")
        self.assertEqual(
            json.loads(window),
            {
                "version": 1,
                "nonce": NONCE,
                "operation": OPERATION,
                "authority_sha256": hashlib.sha256(authority).hexdigest(),
                "boot_session": BOOT,
                "started_monotonic_ns": "1000000000",
                "deadline_monotonic_ns": "2500000000",
                "retirement_ms": 2000,
            },
        )
        self.assertEqual(
            json.loads(self.anchor.read_bytes()),
            {
                "version": 1,
                "nonce": NONCE,
                "operation": OPERATION,
                "directory": self.ref(self.directory),
                "authority": self.ref(self.directory / "authority.json", authority),
                "window": self.ref(self.directory / "window.json", window),
            },
        )

    def test_the_deadline_is_after_the_start_and_within_the_retirement(self):
        for started, accepted in (
            (3 * SECOND - 1, True),
            (SECOND, True),
            (3 * SECOND, False),
            (3 * SECOND + 1, False),
            (SECOND - 1, False),
        ):
            with self.subTest(started=started):
                files = self.bound()
                calls = []

                def boot(seconds):
                    calls.append(seconds)
                    return BOOT

                with clock(started, started):
                    if accepted:
                        files.seal_window(3, boot)
                    else:
                        with self.assertRaises(Refusal):
                            files.seal_window(3, boot)
                self.assertEqual(len(calls), 1 if accepted else 0)
                self.assertEqual(files.sealed, accepted)
                self.assertEqual(self.anchor.stat().st_size > 0, accepted)

    def test_an_unbound_or_sealed_operation_never_probes_the_boot(self):
        unbound = self.create()
        sealed = self.bound()
        with clock(SECOND, SECOND):
            sealed.seal_window(3, lambda remaining: BOOT)
        for files in (unbound, sealed):
            calls = []
            with clock(SECOND, SECOND), self.assertRaises(Refusal):
                files.seal_window(3, calls.append)
            self.assertEqual(calls, [])

    def test_files_changed_after_the_bind_never_probe_the_boot(self):
        for name, change in (
            ("entry", self.intrude),
            ("authority", lambda: self.touch_file("authority.json")),
        ):
            with self.subTest(change=name):
                files = self.bound()
                change()
                calls = []
                with clock(SECOND, SECOND), self.assertRaises(Refusal):
                    files.seal_window(3, calls.append)
                self.assertEqual(calls, [])

    def test_a_directory_changed_during_the_probe_leaves_the_anchor_empty(self):
        files = self.bound()

        def boot(remaining):
            self.intrude()
            return BOOT

        with clock(SECOND, SECOND), self.assertRaises(Refusal):
            files.seal_window(3, boot)
        self.assertEqual(self.anchor.read_bytes(), b"")
        self.assertFalse(files.sealed)

    def test_a_malformed_boot_session_is_refused_unwritten(self):
        for value in (
            None,
            BOOT.encode(),
            BOOT.upper(),
            BOOT + "\n",
            BOOT + "0",
            "0" + BOOT,
            BOOT[1:],
            BOOT[:-1],
            BOOT.replace("-", ""),
            "01234567-89ab-cdef-0123456789ab",
            "01234567-89ab-cdef-0123-0123-456789abcdef",
        ):
            with self.subTest(value=value):
                files = self.bound()
                with clock(SECOND, SECOND), self.assertRaises(Refusal):
                    files.seal_window(3, lambda remaining: value)
                self.assertEqual(self.content("window.json"), b"")


class RemovalTests(FilesCase):
    """Only the untouched pre-handoff files of this operation are deleted."""

    def test_an_unsealed_operation_is_removed_and_its_anchor_kept(self):
        for files in (self.create(), self.bound()):
            files.remove()
            self.assertFalse(files.directory.exists())
        self.assertEqual(
            sorted(os.listdir(self.root)), ["anchor-1", "anchor-2"], "the anchors stay"
        )

    def test_a_sealed_operation_belongs_to_the_handoff(self):
        files = self.bound()
        with clock(SECOND, SECOND):
            files.seal_window(3, lambda remaining: BOOT)
        with self.assertRaises(Refusal):
            files.remove()
        self.assertEqual(sorted(os.listdir(self.directory)), NAMES)

    def test_a_change_before_the_removal_deletes_nothing(self):
        for name, change in (
            ("entry", self.intrude),
            ("authority", lambda: self.touch_file("authority.json")),
            ("window", lambda: self.touch_file("window.json")),
        ):
            with self.subTest(change=name):
                files = self.create()
                change()
                with self.assertRaises(Refusal):
                    files.remove()
                self.assertLessEqual(set(NAMES), set(os.listdir(self.directory)))

    def test_a_change_during_the_removal_stops_before_the_next_file(self):
        for name, change in (
            ("entry", self.intrude),
            ("window", lambda: self.touch_file("window.json")),
        ):
            with self.subTest(change=name):
                files = self.create()
                with after("unlink", change), self.assertRaises(Refusal):
                    files.remove()
                self.assertFalse((self.directory / "authority.json").exists())
                self.assertTrue((self.directory / "window.json").exists())

    def test_a_directory_that_took_the_name_is_not_deleted(self):
        files = self.create()
        with after("unlink", self.replace_directory, calls=2), self.assertRaises(Refusal):
            files.remove()
        self.assertTrue(self.directory.is_dir())


if __name__ == "__main__":
    unittest.main()

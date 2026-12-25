# packages/services/ai/tests/common/integration/python/test_managed_ollama_operation_authority_files_sealing_mutation.py

"""Pin how the operation authority seals and removes its private files."""

import hashlib
import json
import os
import unittest

from operation_authority_files_support import (
    BOOT,
    NAMES,
    NONCE,
    OPERATION,
    SECOND,
    FilesCase,
    Refusal,
    after,
    clock,
)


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

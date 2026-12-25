# tools/diagnostics/apple_shortcuts_installed_target/installed_target_reader_mutation_test.py
"""Boundary, deadline and custody controls on owned temporary bundles."""

import hashlib
import json
import os
from pathlib import Path
import plistlib
import stat
import tempfile
import time
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import installed_target_reader as subject
from test_installed_target_reader import DICTIONARY

TARGET = "com.apple.shortcuts.events"


def packet(**changes):
    value = {"version": 1, "status": "resolved", "target": TARGET, "urls": ["/Owned.app"]}
    value.update(changes)
    return json.dumps(value).encode()


class ResolutionBoundaries(unittest.TestCase):
    def refuse(self, raw, reason):
        with self.assertRaisesRegex(subject.MetadataRefused, "^" + reason + "$"):
            subject.resolution_path(raw)

    def test_raw_bounds_and_type(self):
        exact = packet() + b" " * (65536 - len(packet()))
        self.assertEqual(subject.resolution_path(exact), "/Owned.app")
        for raw in (exact + b" ", b"", bytearray(packet()), packet().decode(), None):
            self.refuse(raw, "resolution_bound")
        self.refuse(b"1", "resolution_shape")

    def test_undecodable_or_mis_shaped_packets(self):
        for raw in (b"\xff", b"{", b"[]", b'["version","status","target","urls"]'):
            self.refuse(raw, "resolution_shape")
        self.refuse(packet(extra=1), "resolution_shape")

    def test_identity_fields(self):
        for change in ({"version": 2}, {"version": 1.0}, {"status": "refused"}):
            self.refuse(packet(**change), "resolution_identity")

    def test_single_string_route_in_a_list(self):
        for urls in ({"/Owned.app": 1}, [1], [["/a"]], "/"):
            self.refuse(packet(urls=urls), "resolution_ambiguous")

    def test_route_shape(self):
        for path in (
            "Owned.app",
            "/Owned\x00.app",
            "/a//b",
            "/a/./b",
            "/../b",
            "/a/..",
            "/a/",
        ):
            with self.subTest(path=path):
                self.refuse(packet(urls=[path]), "resolution_path")

    def test_route_length_is_measured_in_bytes(self):
        exact = "/" + "é" * 2047 + "a"
        self.assertEqual(len(exact.encode()), 4096)
        self.assertEqual(subject.resolution_path(packet(urls=[exact])), exact)
        self.refuse(packet(urls=[exact + "a"]), "resolution_path")


class BundleControls(unittest.TestCase):
    """Real owned files; hooks around os calls stand in for concurrent writers."""

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.bundle = self.root / "outer" / "Owned.app"
        self.resources = self.bundle / "Contents" / "Resources"
        self.resources.mkdir(parents=True)
        self.info = self.bundle / "Contents" / "Info.plist"
        self.dictionary = self.resources / "Owned.sdef"
        self.dictionary.write_bytes(DICTIONARY)
        self.info.write_bytes(
            plistlib.dumps({"CFBundleIdentifier": TARGET, "OSAScriptingDefinition": "Owned.sdef"})
        )

    def read(self, deadline=None):
        return subject.read_bundle(
            str(self.bundle), time.monotonic() + 20.0 if deadline is None else deadline
        )

    def refuse(self, reason, deadline=None, path=None):
        with self.assertRaisesRegex(subject.MetadataRefused, "^" + reason + "$"):
            if path is None:
                self.read(deadline)
            else:
                subject.read_bundle(path, time.monotonic() + 20.0)

    def test_receipt_is_the_complete_closed_record(self):
        receipt, info_raw, _dictionary = self.read()
        self.assertEqual(info_raw, self.info.read_bytes())

        def fields(path):
            info = os.stat(path)
            return [
                info.st_dev,
                info.st_ino,
                info.st_mode,
                info.st_size,
                info.st_mtime_ns,
                info.st_ctime_ns,
            ]

        self.assertEqual(
            receipt,
            {
                "version": 1,
                "status": "metadata_observed",
                "target": TARGET,
                "bundle_identity": fields(self.bundle),
                "info_identity": fields(self.info),
                "info_sha256": hashlib.sha256(info_raw).hexdigest(),
                "info_bytes": len(info_raw),
                "dictionary_identity": fields(self.dictionary),
                "dictionary_sha256": hashlib.sha256(DICTIONARY).hexdigest(),
                "dictionary_bytes": len(DICTIONARY),
                "declaration_keys": ["OSAScriptingDefinition"],
                "running_target_observed": False,
                "catalogue_observed": False,
                "permission_observed": False,
                "invocation_qualified": False,
            },
        )

    def test_bundle_path_shape(self):
        text = str(self.bundle)
        for path in (
            os.fsencode(text),
            text[1:],
            text + "\x00",
            "/",
            text + "/",
            text + "/.",
            text + "/..",
            "//" + text,
        ):
            with self.subTest(path=path):
                self.refuse("bundle_path", path=path)

    def test_bundle_path_byte_bound(self):
        exact = "/" + "/".join(["a" * 127] * 32)
        self.assertEqual(len(exact), 4096)
        self.refuse("metadata_io", path=exact)
        self.refuse("bundle_path", path=exact + "a")

    def test_deadline_must_be_a_float_still_ahead(self):
        self.refuse("deadline", deadline=int(time.monotonic()) + 100)
        with patch.object(subject.time, "monotonic", return_value=5.0):
            self.refuse("deadline", deadline=5.0)

    def test_expired_deadline_is_judged_before_the_path(self):
        with self.assertRaisesRegex(subject.MetadataRefused, "^deadline$"):
            subject.read_bundle("relative", time.monotonic() - 1.0)

    def test_oversized_dictionary_is_refused_without_reading_it(self):
        self.dictionary.write_bytes(b"x" * 65537)
        sizes = []
        original = os.read

        def reading(fd, count):
            sizes.append(os.fstat(fd).st_size)
            return original(fd, count)

        with patch.object(subject.os, "read", reading):
            self.refuse("dictionary_bound")
        self.assertNotIn(65537, sizes)

    def test_every_later_step_stops_once_the_deadline_passes(self):
        """Expire the clock after each observed step; nothing further may be opened or read."""
        real = {name: getattr(os, name) for name in ("open", "read", "stat")}

        def run(expire_after):
            clock = [0.0]
            events = []

            def wrap(name):
                def call(*args, **kwargs):
                    value = real[name](*args, **kwargs)
                    events.append((name, clock[0]))
                    if len(events) == expire_after:
                        clock[0] = 100.0
                    return value

                return call

            with (
                patch.object(subject.time, "monotonic", lambda: clock[0]),
                patch.object(subject.os, "open", wrap("open")),
                patch.object(subject.os, "read", wrap("read")),
                patch.object(subject.os, "stat", wrap("stat")),
            ):
                try:
                    self.read(10.0)
                except subject.MetadataRefused as error:
                    return str(error), events
            return "accepted", events

        outcome, complete = run(0)
        self.assertEqual(outcome, "accepted")
        for index, (name, _clock) in enumerate(complete, 1):
            with self.subTest(step=index, operation=name):
                outcome, events = run(index)
                self.assertEqual(outcome, "deadline")
                late = [event for event, moment in events if moment == 100.0]
                # The final verification pass is bounded work already under way.
                if name != "stat":
                    self.assertEqual(late, [])

    def test_opens_never_follow_links_or_block(self):
        flags = []
        original = os.open

        def opening(name, value, *args, **kwargs):
            flags.append((name, value))
            return original(name, value, *args, **kwargs)

        with patch.object(subject.os, "open", opening):
            self.read()
        directory = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
        regular = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
        for name, value in flags:
            expected = regular if name in ("Info.plist", "Owned.sdef") else directory
            self.assertEqual(value, expected, name)
        self.assertEqual(flags[0][0], "/")

    def test_descriptor_that_is_not_a_directory_is_refused(self):
        original = os.fstat

        def lying(fd):
            info = original(fd)
            return SimpleNamespace(
                st_dev=info.st_dev,
                st_ino=info.st_ino,
                st_mode=stat.S_IFREG | 0o700,
                st_size=info.st_size,
                st_mtime_ns=info.st_mtime_ns,
                st_ctime_ns=info.st_ctime_ns,
            )

        with patch.object(subject.os, "fstat", lying):
            self.refuse("directory_type")

    def test_one_byte_and_exact_limit_dictionaries_are_read_in_bounded_pieces(self):
        self.dictionary.write_bytes(b"x")
        self.assertEqual(self.read()[2], b"x")
        self.dictionary.write_bytes(b"x" * 65536)
        requested = []
        original = os.read

        def reading(fd, count):
            requested.append(count)
            return original(fd, count)

        with patch.object(subject.os, "read", reading):
            self.assertEqual(self.read()[2], b"x" * 65536)
        # The plist takes one piece and its end; the dictionary eight and one probe byte.
        self.assertEqual(requested[2:], [8192] * 8 + [1])

    def test_empty_info_is_bounded(self):
        self.info.write_bytes(b"")
        self.refuse("info_bound")

    def during_dictionary_read(self, act):
        original = os.read
        acted = []

        def reading(fd, count):
            raw = original(fd, count)
            if raw and raw[:5] == DICTIONARY[:5] and raw[:20] == DICTIONARY[:20] and not acted:
                acted.append(True)
                act()
            return raw

        return patch.object(subject.os, "read", reading), acted

    def change(self, path, data, reason):
        def act():
            with open(path, "wb") as output:
                output.write(data)

        hook, acted = self.during_dictionary_read(act)
        with hook:
            self.refuse(reason)
        self.assertTrue(acted)

    def test_growth_past_the_limit_during_a_read_is_bounded(self):
        data = DICTIONARY + b"x" * (65536 - len(DICTIONARY))
        self.dictionary.write_bytes(data)
        self.change(self.dictionary, data + b"x", "dictionary_bound")

    def test_truncation_during_a_read_is_bounded(self):
        data = DICTIONARY + b"x" * 20000
        self.dictionary.write_bytes(data)
        self.change(self.dictionary, data[:9000], "dictionary_bound")

    def test_earlier_file_rewritten_later_is_reported_as_changed(self):
        self.change(self.info, self.info.read_bytes() + b"\n", "source_changed")

    def test_info_change_is_refused_before_anything_else_is_opened(self):
        original_read, original_open = os.read, os.open
        opened = []

        def reading(fd, count):
            raw = original_read(fd, count)
            if raw.startswith(b"<?xml") and b"CFBundleIdentifier" in raw:
                with open(self.info, "ab") as output:
                    output.write(b"\n")
                os.utime(self.info, ns=(1, 1))
            return raw

        def opening(name, *args, **kwargs):
            opened.append(name)
            return original_open(name, *args, **kwargs)

        with (
            patch.object(subject.os, "read", reading),
            patch.object(subject.os, "open", opening),
        ):
            with self.assertRaises(subject.MetadataRefused) as refusal:
                self.read()
        self.assertIn(str(refusal.exception), ("info_bound", "source_changed"))
        self.assertNotIn("Resources", opened)

    def test_same_size_info_rewrite_is_refused_immediately(self):
        original_read, original_open = os.read, os.open
        opened = []

        def reading(fd, count):
            raw = original_read(fd, count)
            if b"CFBundleIdentifier" in raw:
                os.utime(self.info, ns=(1, 1))
            return raw

        def opening(name, *args, **kwargs):
            opened.append(name)
            return original_open(name, *args, **kwargs)

        with (
            patch.object(subject.os, "read", reading),
            patch.object(subject.os, "open", opening),
        ):
            self.refuse("source_changed")
        self.assertNotIn("Resources", opened)

    def test_ancestor_turned_into_a_link_to_itself_is_replaced(self):
        outer = self.bundle.parent

        def relink():
            outer.rename(outer.with_name("moved"))
            outer.symlink_to(outer.with_name("moved"), target_is_directory=True)

        hook, acted = self.during_dictionary_read(relink)
        with hook:
            self.refuse("source_replaced")
        self.assertTrue(acted)

    def test_bundle_change_after_the_entry_checks_is_refused(self):
        original = os.stat

        def late(name, *args, **kwargs):
            value = original(name, *args, **kwargs)
            if name == "Owned.sdef":
                (self.bundle / "late").write_bytes(b"x")
            return value

        with patch.object(subject.os, "stat", late):
            self.refuse("bundle_changed")

    def test_plist_that_is_not_a_dictionary_is_refused_by_identity(self):
        self.info.write_bytes(plistlib.dumps([TARGET]))
        self.refuse("bundle_identifier")


if __name__ == "__main__":
    unittest.main(verbosity=2)

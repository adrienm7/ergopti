# tools/build/remap-runtime/tests/build/survivors/remap_runtime_build_survivors_early_mutation_test.py
"""Flushed log lines, the private journal descriptor, retained reads and deadlines.

Covers: Flushed, JournalOpening, Reads, VanishedRoots, Deadlines, Preparation.
"""

import contextlib
import io
import json
import os
import stat
import time
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from remap_runtime_build_owned_mutation_support import BUILD, OwnedCase, put, sha

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "signing"))
from remap_runtime_build_signing_mutation_support import REPOSITORY, SigningCase

JOURNAL = "owned-compilation-boundaries.jsonl"


class Recorder(io.StringIO):
    """A log stream that remembers how much text had been written at each flush."""

    def __init__(self):
        super().__init__()
        self.flushed = []

    def flush(self):
        self.flushed.append(len(self.getvalue()))
        super().flush()


class Flushed(unittest.TestCase):
    """Each diagnostic line leaves the process at once.

    The build log interleaves these lines with native tool output written to
    the same descriptor; a line left in a buffer would land after the child
    output it explains, whatever buffering the stream happens to have.
    """

    def recorded(self, operation):
        stream = Recorder()
        with contextlib.redirect_stderr(stream):
            operation()
        text = stream.getvalue()
        self.assertTrue(text.endswith("\n"), text)
        ends = [index + 1 for index, char in enumerate(text) if char == "\n"]
        self.assertEqual([end for end in ends if end in stream.flushed], ends, text)
        return text

    def refusal(self):
        try:
            raise BUILD.BASE.NativeBuildError("macho_refused", "no")
        except BUILD.BASE.NativeBuildError as error:
            return error

    def image(self, data):
        return SimpleNamespace(
            cpu=7,
            data=data,
            commands_end=1,
            commands=[0],
            signature=None,
            link_size=2,
            link_vm=3,
            payload_end=4,
        )

    def test_an_identity_change_line_is_flushed(self):
        row = ((1,) * 8, b"a")
        self.recorded(lambda: BUILD._report_identity_change("retained source", "a", row, None))

    def test_each_macho_comparison_line_is_flushed(self):
        images = {"old": [self.image(b"ab")], "new": [self.image(b"aX")]}
        macho = SimpleNamespace(_images=lambda data, deadline: images[data])
        text = self.recorded(
            lambda: BUILD._report_macho_difference(macho, "a/b", "old", "new", self.refusal(), 0)
        )
        self.assertEqual(len(text.splitlines()), 2)

    def test_a_failed_macho_report_line_is_flushed(self):
        def broken(data, deadline):
            raise KeyError(data)

        macho = SimpleNamespace(_images=broken)
        text = self.recorded(
            lambda: BUILD._report_macho_difference(macho, "a/b", "old", "new", self.refusal(), 0)
        )
        self.assertTrue(text.splitlines()[-1].endswith("report failed: KeyError"), text)

    def test_a_refusal_origin_line_is_flushed(self):
        self.recorded(lambda: BUILD._report_refusal_origin("signing", self.refusal()))


class JournalOpening(OwnedCase):
    @property
    def path(self):
        return self.owner / JOURNAL

    def journal(self):
        journal = BUILD._BoundaryJournal(self.owner)
        self.addCleanup(journal.close)
        return journal

    def test_the_journal_is_never_wider_than_private_even_before_its_chmod(self):
        # Without a umask to hide it, the creation mode itself is what the
        # file holds until the explicit chmod: it must already be 0o600.
        old = os.umask(0)
        self.addCleanup(os.umask, old)
        real, modes = BUILD.os.fchmod, []

        def fchmod(descriptor, mode):
            modes.append(stat.S_IMODE(os.fstat(descriptor).st_mode))
            real(descriptor, mode)

        with patch.object(BUILD.os, "fchmod", fchmod):
            journal = self.journal()
        self.assertEqual(modes, [0o600])
        self.assertFalse(journal.disabled)

    def test_an_inheritable_descriptor_is_made_private_to_this_process(self):
        # A child native tool must never inherit the journal, even where the
        # platform opens descriptors inheritable.
        real = BUILD.os.open

        def inheritable(*arguments):
            descriptor = real(*arguments)
            os.set_inheritable(descriptor, True)
            return descriptor

        with patch.object(BUILD.os, "open", inheritable):
            journal = self.journal()
        self.assertFalse(journal.disabled)
        self.assertFalse(os.get_inheritable(journal.descriptor))

    def test_a_mode_the_chmod_did_not_set_stops_and_closes_the_journal_at_once(self):
        real, opened = BUILD.os.fchmod, []

        def wider(descriptor, mode):
            opened.append(descriptor)
            real(descriptor, 0o640)

        with patch.object(BUILD.os, "fchmod", wider):
            journal = self.journal()
        self.assertTrue(journal.disabled)
        self.assertTrue(journal.closed)
        self.assertFalse(journal.close_debt)
        self.assertRaises(OSError, os.fstat, opened[0])
        self.assertEqual(self.path.read_bytes(), b"")


class Reads(OwnedCase):
    def setUp(self):
        super().setUp()
        self.root = self.base / "root"
        self.file = self.root / "file"
        put(self.file, b"12345", 0o644)

    def test_a_dangling_link_is_unavailable_rather_than_redirected(self):
        link = self.root / "link"
        link.symlink_to(self.root / "absent")
        self.refused(
            "unsafe_path",
            lambda: BUILD._ordinary(link, self.root, 64),
            "Input is unavailable",
        )

    def test_a_file_removed_just_after_its_read_is_refused(self):
        real, seen = Path.lstat, []

        def lstat(path):
            info = real(path)
            if path == self.file:
                seen.append(path)
                if len(seen) == 2:
                    path.unlink()
            return info

        with patch.object(Path, "lstat", lstat):
            self.refused(
                "unsafe_path",
                lambda: BUILD._ordinary(self.file, self.root, 64),
                "Retained input descriptor read refused",
            )
        self.assertEqual(len(seen), 2)


class VanishedRoots(OwnedCase):
    """A root that is gone stays an OSError: the callers name it unavailable,
    which a changed or non-canonical owner is not."""

    def setUp(self):
        super().setUp()
        self.root = self.base / "root"
        put(self.root / "a", b"alpha", 0o644)
        self.expected = {"a": sha(b"alpha")}

    def test_a_missing_source_root_is_unavailable(self):
        with self.assertRaises(FileNotFoundError):
            BUILD.snapshot_inputs(self.base / "absent", self.expected, time.monotonic() + 60)

    def test_a_source_root_left_as_a_dangling_link_is_unavailable(self):
        deadline = time.monotonic() + 60
        snapshot = BUILD.snapshot_inputs(self.root, self.expected, deadline)
        self.root.rename(self.base / "moved")
        self.root.symlink_to(self.base / "nowhere")
        with self.assertRaises(FileNotFoundError):
            BUILD.current_inputs(snapshot, deadline)


class Deadlines(OwnedCase):
    """A clock the test moves past the deadline in the middle of a step."""

    def setUp(self):
        super().setUp()
        self.root = self.base / "root"
        put(self.root / "a", b"alpha", 0o644)
        put(self.root / "b", b"beta", 0o644)
        self.expected = {"a": sha(b"alpha"), "b": sha(b"beta")}
        self.now = 0.0
        clock = patch.object(BUILD.time, "monotonic", lambda: self.now)
        clock.start()
        self.addCleanup(clock.stop)

    def expire(self):
        self.now = 100.0

    def after(self, owner, name, call=1):
        """Expire the deadline just after the `call`-th use of `owner.name`."""
        real, seen = getattr(owner, name), []

        def wrapped(*arguments, **options):
            value = real(*arguments, **options)
            seen.append(1)
            if len(seen) == call:
                self.expire()
            return value

        return patch.object(owner, name, wrapped)

    def events(self):
        text = (self.owner / JOURNAL).read_text()
        rows = [json.loads(line) for line in text.splitlines()]
        return [(row["event"], row["stage"]) for row in rows if row["event"] != "writer_start"]

    def test_time_spent_hashing_an_input_stops_before_the_next_name(self):
        # The next expected hash is malformed: only the check after the hash
        # answers the deadline before that row is even looked at.
        expected = {"a": sha(b"alpha"), "b": "not a hash"}
        with self.after(BUILD.BASE, "digest"):
            self.refused("phase_deadline", lambda: BUILD.snapshot_inputs(self.root, expected, 10))

    def test_time_spent_hashing_the_last_input_opens_no_currentness_check(self):
        with patch.object(BUILD.os, "fsync", lambda descriptor: None):
            with BUILD._observe_compilation(self.owner):
                with self.after(BUILD.BASE, "digest", 2):
                    self.refused(
                        "phase_deadline",
                        lambda: BUILD.snapshot_inputs(self.root, self.expected, 10),
                    )
        self.assertEqual(self.events(), [("writer_end", "compilation")])

    def test_time_spent_on_the_last_copy_opens_no_currentness_check(self):
        snapshot = BUILD.snapshot_inputs(self.root, self.expected, 10)
        with patch.object(BUILD.os, "fsync", lambda descriptor: None):
            with BUILD._observe_compilation(self.owner):
                with self.after(BUILD, "_WRITE_EXCLUSIVE", 2):
                    self.refused(
                        "phase_deadline", lambda: BUILD.stage_inputs(snapshot, self.owner, 10)
                    )
        # Only the check before the copy ran; the deadline stopped the one after it.
        self.assertEqual(
            self.events(),
            [("enter", "inputs"), ("complete", "inputs"), ("writer_end", "compilation")],
        )


class Preparation(SigningCase):
    def test_time_spent_on_a_held_product_stops_before_the_next_one(self):
        info = self.owner.lstat()
        stamp = (info.st_dev, info.st_ino, info.st_uid, info.st_mode)
        deadline = time.monotonic() + 120
        sink = BUILD._PreparationSink(REPOSITORY, self.owner, deadline, stamp)
        for target in ("duktape", "core", "console", "cli"):
            sink.capture(target, self.stage, deadline)
        digest = BUILD.BASE.digest(b"retained input\n")
        inputs = BUILD.snapshot_inputs(self.source_root, {"input.txt": digest}, deadline)
        root = self.base / "products"
        retained = []
        for name in ("first", "second"):
            put(root / name, b"compiled image", 0o755)
            retained.append((BUILD.product_snapshot(root / name, root), root))
        # The second product changed: only a check right after the first one
        # answers the deadline instead of reading it.
        put(root / "second", b"other image", 0o755)
        real, late = BUILD.current_product, []
        clock = BUILD.time.monotonic

        def current_product(*arguments):
            value = real(*arguments)
            late.append(1)
            return value

        with (
            patch.object(BUILD, "current_product", current_product),
            patch.object(BUILD.time, "monotonic", lambda: clock() + (1e6 if late else 0)),
            contextlib.redirect_stderr(io.StringIO()),
        ):
            result = sink.prepare({"record": 2}, inputs, None, retained, deadline)
        self.assertEqual(result.preparation, BUILD.PreparationFailure("phase_deadline"))
        self.assertEqual(late, [1])


if __name__ == "__main__":
    unittest.main()

# packages/services/ai/tests/macos/unit/python/owners/test_ollama_hint_metadata_mutation.py

"""Behavioural controls for the bounded nonblocking hint-metadata read, on POSIX."""

import importlib.util
import os
from pathlib import Path
import signal
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

SOURCE_ROOT = Path(
    os.environ.get("ERGOPTI_AI_SOURCE_ROOT") or Path(__file__).resolve().parents[5] / "src"
)


def load_subject():
    specification = importlib.util.spec_from_file_location(
        "ollama_hint_metadata_mutation_subject",
        SOURCE_ROOT / "macos/adapters/ollama_hint_metadata.py",
    )
    module = importlib.util.module_from_spec(specification)
    previous = sys.dont_write_bytecode
    sys.dont_write_bytecode = True
    try:
        specification.loader.exec_module(module)
    finally:
        sys.dont_write_bytecode = previous
    return module


METADATA = load_subject()
IDENTITY_FIELDS = ("st_dev", "st_ino", "st_size", "st_mtime_ns", "st_ctime_ns")
DEFERRED = {signal.SIGINT, signal.SIGTERM, signal.SIGHUP}


def altered(value, name):
    fields = {key: getattr(value, key) for key in IDENTITY_FIELDS + ("st_mode",)}
    fields[name] += 1
    return SimpleNamespace(**fields)


def mask():
    return signal.pthread_sigmask(signal.SIG_BLOCK, set())


class BoundedRead(unittest.TestCase):
    content = b"0123456789"

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.path = self.root / "hint.json"
        self.path.write_bytes(self.content)
        # A leaked mask from one case must not become the next case's baseline.
        previous = signal.pthread_sigmask(signal.SIG_UNBLOCK, DEFERRED)
        self.addCleanup(signal.pthread_sigmask, signal.SIG_SETMASK, previous)
        self.opened = []
        actual = os.open

        def observed(*arguments, **options):
            descriptor = actual(*arguments, **options)
            self.opened.append(descriptor)
            return descriptor

        control = patch.object(os, "open", observed)
        control.start()
        self.addCleanup(control.stop)

    def read(self, maximum=None, progress=lambda: None, path=None):
        maximum = len(self.content) if maximum is None else maximum
        return METADATA.read_regular(path or self.path, maximum, progress=progress)

    def refused(self, reason="metadata", **options):
        with self.assertRaises(METADATA.MetadataRefusal) as caught:
            self.read(**options)
        self.assertEqual(str(caught.exception), reason)
        return caught.exception

    def assert_closed(self):
        self.assertEqual(len(self.opened), 1)
        with self.assertRaises(OSError):
            os.fstat(self.opened[0])

    def test_exact_bytes_at_the_maximum_and_below_it(self):
        self.assertEqual(self.read(), self.content)
        self.assertEqual(self.read(maximum=1000), self.content)
        self.path.write_bytes(b"x")
        self.assertEqual(self.read(maximum=1), b"x")

    def test_reads_are_bounded_by_one_byte_past_the_maximum(self):
        sizes = []
        actual = os.read

        def observed(descriptor, size):
            sizes.append(size)
            return actual(descriptor, size)

        with patch.object(os, "read", observed):
            self.read()
        self.assertEqual(sizes, [11, 1])
        self.assert_closed()

    def test_large_file_is_read_in_bounded_chunks_in_order(self):
        content = b"".join(index.to_bytes(4, "big") for index in range(50000))
        self.path.write_bytes(content)
        sizes = []
        actual = os.read

        def observed(descriptor, size):
            sizes.append(size)
            return actual(descriptor, size)

        with patch.object(os, "read", observed):
            self.assertEqual(self.read(maximum=300000), content)
        self.assertEqual(sizes[0], 65536)
        self.assertEqual(max(sizes), 65536)

    def test_progress_surrounds_the_open_and_every_read(self):
        events = []
        actual = os.read

        def observed(descriptor, size):
            events.append("read")
            return actual(descriptor, size)

        with patch.object(os, "read", observed):
            self.read(progress=lambda: events.append("progress"))
        self.assertEqual(events, ["progress", "progress", "read", "progress", "read", "progress"])

    def test_empty_and_oversized_files_refuse(self):
        self.refused(maximum=len(self.content) - 1)
        self.path.write_bytes(b"")
        self.refused()

    def test_invalid_maximum_or_progress_opens_nothing(self):
        for options in (
            {"maximum": 0},
            {"maximum": -1},
            {"maximum": True},
            {"maximum": 100.0},
            {"maximum": "100"},
            {"progress": None},
        ):
            with self.subTest(options=options):
                error = self.refused(**options)
                self.assertIsNone(error.primary)
                self.assertIsNone(error.cleanup)
        self.assertEqual(self.opened, [])

    def test_directory_and_fifo_refuse_without_blocking(self):
        fifo = self.root / "fifo"
        os.mkfifo(fifo)

        def expired(number, frame):
            raise AssertionError("the read blocked on a FIFO")

        previous = signal.signal(signal.SIGALRM, expired)
        self.addCleanup(signal.signal, signal.SIGALRM, previous)
        signal.alarm(5)
        self.addCleanup(signal.alarm, 0)
        for path in (self.root, fifo):
            with self.subTest(path=path.name):
                self.refused(path=path, maximum=10**9)

    def test_symlink_is_not_followed(self):
        link = self.root / "link"
        link.symlink_to(self.path)
        with self.assertRaises(OSError):
            self.read(path=link)

    def test_early_end_of_file_refuses(self):
        with patch.object(os, "read", return_value=b""):
            self.refused()
        self.assert_closed()

    def test_growth_after_admission_refuses(self):
        calls = []

        def progress():
            calls.append(1)
            if len(calls) == 2:
                with self.path.open("ab") as stream:
                    stream.write(b"more")

        self.refused(progress=progress)
        self.assert_closed()

    def test_replacement_before_completion_refuses(self):
        calls = []

        def progress():
            calls.append(1)
            if len(calls) == 4:
                other = self.root / "other"
                other.write_bytes(self.content)
                os.replace(other, self.path)

        self.refused(progress=progress)

    def test_every_retained_identity_field_is_compared(self):
        actual = os.fstat
        for name in IDENTITY_FIELDS:
            seen = []

            def fstat(descriptor):
                value = actual(descriptor)
                seen.append(1)
                return altered(value, name) if len(seen) == 2 else value

            def stat_named(path, **options):
                return altered(os.lstat(path), name)

            with self.subTest(field=name):
                with patch.object(os, "fstat", fstat), patch.object(os, "stat", stat_named):
                    self.refused()

    def test_every_named_identity_field_is_compared(self):
        for name in IDENTITY_FIELDS:
            with self.subTest(field=name):
                with patch.object(os, "stat", lambda path, **_: altered(os.lstat(path), name)):
                    self.refused()

    def test_named_lookup_does_not_follow_a_swapped_link(self):
        calls = []

        def progress():
            calls.append(1)
            if len(calls) == 4:
                moved = self.root / "moved"
                self.path.rename(moved)
                self.path.symlink_to(moved)

        with patch.object(os, "stat", wraps=os.stat) as named:
            self.refused(progress=progress)
        self.assertEqual(named.call_args.kwargs, {"follow_symlinks": False})

    def test_termination_signals_are_deferred_across_the_open_only(self):
        before = mask()
        observed = {}
        opening = os.open

        def during(*arguments, **options):
            observed["open"] = mask()
            return opening(*arguments, **options)

        with patch.object(os, "open", during):
            self.read(progress=lambda: observed.setdefault("progress", mask()))
        self.assertTrue(DEFERRED <= observed["open"])
        self.assertEqual(observed["progress"], before)
        self.assertEqual(mask(), before)

    def test_failed_open_restores_the_signal_mask(self):
        before = mask()
        with self.assertRaises(FileNotFoundError):
            self.read(path=self.root / "absent")
        self.assertEqual(mask(), before)

    def test_cancellation_keeps_its_type_and_closes(self):
        calls = []

        def progress():
            calls.append(1)
            if len(calls) == 2:
                raise KeyboardInterrupt

        with self.assertRaises(KeyboardInterrupt):
            self.read(progress=progress)
        self.assert_closed()

    def test_uncertain_close_never_yields_bytes(self):
        actual = os.close
        failure = OSError("uncertain")

        def uncertain(descriptor):
            actual(descriptor)
            raise failure

        with patch.object(os, "close", uncertain):
            error = self.refused("cleanup")
        self.assertIsNone(error.primary)
        self.assertIsNone(error.__cause__)
        self.assertIs(error.cleanup, failure)

    def test_uncertain_close_keeps_the_primary_failure(self):
        actual = os.close

        def uncertain(descriptor):
            actual(descriptor)
            raise OSError("uncertain")

        with patch.object(os, "close", uncertain):
            error = self.refused("cleanup", maximum=1)
        self.assertEqual(str(error.primary), "metadata")
        self.assertIs(error.__cause__, error.primary)
        self.assertEqual(str(error.cleanup), "uncertain")


if __name__ == "__main__":
    unittest.main()

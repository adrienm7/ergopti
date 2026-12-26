#!/usr/bin/env python3
# tools/diagnostics/macos/update/tests/macos_qualified_outgoing_worker_mutation_test.py
"""Pin each admission, identity and retirement check of the outgoing worker owner.

Real temporary files stand for the sources and the built executable; the compile
and codesign commands are recorded by a fake executor. Where one snapshot alone
must differ (a swap between two reads), os.fstat, os.pread or Path.stat is
faked for exactly that call.
"""

import contextlib
import errno
import hashlib
import importlib.util
import os
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS

APP = PRODUCTS["app.file_stem"]

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

SOURCE = Path(__file__).resolve().parents[1] / "macos_qualified_outgoing_worker.py"
SPEC = importlib.util.spec_from_file_location("macos_qualified_outgoing_worker", SOURCE)
worker = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(worker)

Owner = worker.OwnedOutgoingWorkerQualification
Refusal = worker.QualificationRefusal
FIELDS = (
    "st_dev",
    "st_ino",
    "st_size",
    "st_mtime_ns",
    "st_ctime_ns",
    "st_mode",
    "st_uid",
    "st_nlink",
)


def altered(value, **changes):
    """A stat snapshot with some fields replaced."""
    return SimpleNamespace(**{**{name: getattr(value, name) for name in FIELDS}, **changes})


@contextlib.contextmanager
def fstat_once(descriptor, after=0, **changes):
    """Alter only one fstat of one descriptor, after `after` genuine ones."""
    real = os.fstat
    seen = []

    def fake(number):
        value = real(number)
        if number == descriptor:
            seen.append(number)
            if len(seen) == after + 1:
                return altered(value, **{k: v(value) for k, v in changes.items()})
        return value

    with mock.patch.object(worker.os, "fstat", fake):
        yield


@contextlib.contextmanager
def redirected_once(path, occurrence):
    """Make the Nth no-follow stat of one name see another inode, as a swapped link would."""
    real = Path.stat
    seen = []

    def fake(self, *, follow_symlinks=True):
        value = real(self, follow_symlinks=follow_symlinks)
        if self == path and not follow_symlinks:
            seen.append(self)
            if len(seen) == occurrence:
                return altered(value, st_ino=value.st_ino + 1)
        return value

    with mock.patch.object(Path, "stat", fake):
        yield


class Fixture(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.original = self.file("original.swift", b"let original = 1\n")
        self.copied = self.file("copied.swift", b"let original = 1\n")
        self.sha = hashlib.sha256(b"let original = 1\n").hexdigest()
        self.binary = self.root / f"A.app/Contents/MacOS/{APP}"
        self.binary.parent.mkdir(parents=True)
        self.inputs = [(str(self.original), str(self.copied), self.sha)]
        self.calls = []
        self.registered = []
        self.mode = 0o755
        self.produce = self.write_binary
        self.addCleanup(self.retire)

    def retire(self):
        for owner in self.registered:
            owner._operation = None
            with contextlib.suppress(Exception):
                owner.close()

    def file(self, name, data, mode=0o644):
        path = self.root / name
        path.write_bytes(data)
        path.chmod(mode)
        return path

    def write_binary(self):
        self.binary.write_bytes(b"compiled")
        self.binary.chmod(self.mode)

    def execute(self, arguments, **options):
        self.calls.append((list(arguments), options))
        if arguments[1] == "swiftc":
            self.produce()

    def arguments(self, binary=None):
        return [
            "/usr/bin/xcrun",
            "swiftc",
            "-parse-as-library",
            str(self.copied),
            "-o",
            str(binary or self.binary),
        ]

    def build(self, **options):
        return Owner.build(
            options.get("binary", str(self.binary)),
            options.get("inputs", self.inputs),
            options.get("arguments", self.arguments()),
            self.execute,
            register=self.registered.append,
        )

    def refused(self, reason, action):
        with self.assertRaises(Refusal) as caught:
            action()
        self.assertEqual(str(caught.exception), reason)
        return caught.exception


class Fingerprint(Fixture):
    def descriptor(self, data):
        path = self.file("payload", data)
        number = os.open(path, os.O_RDONLY)
        self.addCleanup(os.close, number)
        return number

    def test_reads_bounded_chunks_then_probes_one_byte(self):
        data = os.urandom(70000)
        number = self.descriptor(data)
        real = os.pread
        reads, progress = [], []

        def pread(descriptor, size, offset):
            reads.append((size, offset))
            return real(descriptor, size, offset)

        with mock.patch.object(worker.os, "pread", pread):
            digest = worker.fingerprint(number, lambda: progress.append(len(reads)))
        self.assertEqual(digest, hashlib.sha256(data).hexdigest())
        self.assertEqual(reads, [(65536, 0), (4464, 65536), (1, 70000)])
        self.assertEqual(progress, [0, 1, 2])

    def test_short_or_growing_content_is_refused(self):
        number = self.descriptor(b"abc")
        with mock.patch.object(worker.os, "pread", lambda *_: b""):
            self.refused("bytes", lambda: worker.fingerprint(number))
        real = os.pread

        def grew(descriptor, size, offset):
            return b"x" if offset == 3 else real(descriptor, size, offset)

        with mock.patch.object(worker.os, "pread", grew):
            self.refused("bytes", lambda: worker.fingerprint(number))

    def test_changed_identity_after_reading_is_refused(self):
        number = self.descriptor(b"abc")
        with fstat_once(number, after=1, st_ctime_ns=lambda v: v.st_ctime_ns + 1):
            self.refused("bytes", lambda: worker.fingerprint(number))

    def test_identity_is_device_inode_size_and_both_times(self):
        value = SimpleNamespace(st_dev=1, st_ino=2, st_size=3, st_mtime_ns=4, st_ctime_ns=5)
        self.assertEqual(worker.identity(value), (1, 2, 3, 4, 5))


class Build(Fixture):
    def test_build_compiles_signs_verifies_and_publishes_fields(self):
        owner = self.build()
        self.assertEqual(self.registered, [owner])
        self.assertEqual(
            self.calls,
            [
                (self.arguments(), {"timeout": 90}),
                (["/usr/bin/codesign", "--force", "--sign", "-", str(self.binary)], {}),
                (["/usr/bin/codesign", "--verify", "--strict", str(self.binary)], {}),
            ],
        )
        info = self.binary.stat()
        self.assertEqual(
            owner.fields(),
            {
                "outgoing_worker": str(self.binary),
                "outgoing_device": str(info.st_dev),
                "outgoing_inode": str(info.st_ino),
                "outgoing_sha256": hashlib.sha256(b"compiled").hexdigest(),
            },
        )
        steps = []
        owner.fields(progress=lambda: steps.append(1))
        # Each of the two inputs and the output reports one chunk and one end.
        self.assertEqual(len(steps), 6)

    def test_owner_execute_bits_alone_are_admitted(self):
        # 0o601 executes for others only, which any execute bit admits.
        for mode in (0o700, 0o601, 0o755):
            with self.subTest(mode=oct(mode)):
                self.mode = mode
                self.build()
                self.binary.unlink()

    def assert_not_admitted(self, **options):
        self.refused("source", lambda: self.build(**options))
        self.assertEqual(self.calls, [])

    def test_every_precondition_refuses_before_compiling(self):
        relative = os.path.relpath(self.binary)
        self.assert_not_admitted(binary=relative, arguments=self.arguments(relative))
        other = self.root / "A.app/Contents/MacOS/Other"
        self.assert_not_admitted(binary=str(other), arguments=self.arguments(other))
        head = self.arguments()
        head[0] = "/usr/bin/other"
        self.assert_not_admitted(arguments=head)
        tail = self.arguments()
        tail[-2] = "-emit"
        self.assert_not_admitted(arguments=tail)
        self.assert_not_admitted(inputs=[])
        self.binary.symlink_to(self.root / "nowhere")
        self.assert_not_admitted()
        self.binary.unlink()
        self.binary.write_bytes(b"present")
        self.assert_not_admitted()

    def test_wrong_source_digest_refuses_before_compiling(self):
        self.assert_not_admitted(inputs=[(str(self.original), str(self.copied), "0" * 64)])

    def test_group_or_world_writable_input_refuses_but_executable_one_passes(self):
        for mode in (0o664, 0o646):
            with self.subTest(mode=oct(mode)):
                self.copied.chmod(mode)
                self.assert_not_admitted()
        self.copied.chmod(0o755)
        self.build()

    def test_foreign_owner_and_directory_inputs_refuse(self):
        with mock.patch.object(worker.os, "geteuid", lambda: os.getuid() + 1):
            self.assert_not_admitted()
        folder = self.root / "folder"
        folder.mkdir(mode=0o755)
        self.assert_not_admitted(inputs=[(str(folder), str(self.copied), self.sha)])

    def test_symlinked_input_and_output_are_never_followed(self):
        link = self.root / "link.swift"
        link.symlink_to(self.original)
        with self.assertRaises(OSError) as caught:
            self.build(inputs=[(str(link), str(self.copied), self.sha)])
        self.assertEqual(caught.exception.errno, errno.ELOOP)
        target = self.file("target", b"compiled", 0o755)
        self.produce = lambda: self.binary.symlink_to(target)
        with self.assertRaises(OSError) as caught:
            self.build()
        self.assertEqual(caught.exception.errno, errno.ELOOP)

    def test_source_changed_during_compile_refuses_before_signing(self):
        def compile_and_edit():
            self.write_binary()
            self.copied.write_bytes(b"let original = 2\n")

        self.produce = compile_and_edit
        self.refused("source", self.build)
        self.assertEqual(len(self.calls), 1)

    def test_unfit_outputs_fail_the_build_itself(self):
        def not_executable():
            self.mode = 0o644
            self.write_binary()

        def writable():
            self.mode = 0o775
            self.write_binary()

        def linked():
            self.write_binary()
            os.link(self.binary, self.root / "second-name")

        for produce in (not_executable, writable, linked):
            with self.subTest(produce=produce.__name__):
                self.mode = 0o755
                self.produce = produce
                self.refused("worker", self.build)
                self.assertIsNone(self.registered[-1]._output)
                self.assertEqual(self.registered[-1]._inputs, [])
                self.binary.unlink()

    def test_failed_cleanup_reports_both_failures(self):
        def fail():
            raise KeyError("compile")

        self.produce = fail
        real = os.close

        def close(number):
            real(number)
            raise OSError("close")

        with mock.patch.object(worker.os, "close", close):
            error = self.refused("operation", self.build)
        self.assertIsInstance(error.primary, KeyError)
        self.assertEqual(str(error.cleanup), "cleanup")
        self.assertIs(error.__cause__, error.primary)

    def test_clean_failure_raises_the_primary(self):
        def fail():
            raise KeyError("compile")

        self.produce = fail
        with self.assertRaises(KeyError):
            self.build()


class Retained(Fixture):
    def test_unbuilt_owner_has_no_state(self):
        self.refused("state", Owner().fields)

    def test_one_altered_input_snapshot_refuses(self):
        owner = self.build()
        path, descriptor, _, _ = owner._inputs[0]
        with fstat_once(descriptor, st_ctime_ns=lambda v: v.st_ctime_ns + 1):
            self.refused("source", owner.fields)
        for occurrence in (1, 2):
            with self.subTest(occurrence=occurrence), redirected_once(path, occurrence):
                self.refused("source", owner.fields)
        owner.fields()

    def test_one_altered_output_snapshot_refuses(self):
        owner = self.build()
        changes = {
            "regular": {"st_mode": lambda v: 0o040755},
            "owner": {"st_uid": lambda v: v.st_uid + 1},
            "identity": {"st_ctime_ns": lambda v: v.st_ctime_ns + 1},
        }
        for name, change in changes.items():
            with self.subTest(name=name), fstat_once(owner._output, **change):
                self.refused("worker", owner.fields)
        for occurrence in (1, 2):
            with self.subTest(occurrence=occurrence), redirected_once(self.binary, occurrence):
                self.refused("worker", owner.fields)
        real = os.pread

        def other_bytes(descriptor, size, offset):
            data = real(descriptor, size, offset)
            return data.upper() if descriptor == owner._output else data

        with mock.patch.object(worker.os, "pread", other_bytes):
            self.refused("worker", owner.fields)
        owner.fields()

    def test_operations_are_serialised_on_physical_retirement(self):
        owner = self.build()
        first = SimpleNamespace(physically_retired=False)
        owner.bind_operation(first)
        for debt in (False, 1, None):
            first.physically_retired = debt
            self.refused("cleanup", lambda: owner.bind_operation(SimpleNamespace()))
            self.refused("cleanup", owner.close)
        first.physically_retired = True
        second = SimpleNamespace(physically_retired=True)
        owner.bind_operation(second)
        self.assertIs(owner._operation, second)
        owner.close()

    def test_binding_revalidates_the_worker(self):
        owner = self.build()
        self.binary.chmod(0o644)
        self.refused("worker", lambda: owner.bind_operation(object()))
        self.assertIsNone(owner._operation)

    def test_close_releases_every_descriptor_once(self):
        owner = self.build()
        numbers = [record[1] for record in owner._inputs] + [owner._output]
        self.assertEqual(len(numbers), 3)
        owner.close()
        for number in numbers:
            with self.assertRaises(OSError):
                os.fstat(number)
        self.refused("state", owner.fields)
        owner.close()

    def test_close_debt_is_kept_and_blocks_fields(self):
        owner = self.build()
        real = os.close
        failures = []

        def close(number):
            real(number)
            failures.append(OSError(f"close {len(failures)}"))
            raise failures[-1]

        with mock.patch.object(worker.os, "close", close):
            error = self.refused("cleanup", owner.close)
        self.assertEqual(len(failures), 3)
        self.assertIs(error.__cause__, failures[0])
        self.refused("cleanup", owner.close)
        # Even a requalified context may not emit references over a close debt.
        owner._qualified, owner._output = True, 0
        self.refused("state", owner.fields)
        owner._output = None


if __name__ == "__main__":
    unittest.main()

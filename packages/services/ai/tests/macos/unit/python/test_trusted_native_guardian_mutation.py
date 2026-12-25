# ai/tests/macos/unit/python/test_trusted_native_guardian_mutation.py
"""The held bundle helper: path admission, byte proof and descriptor lifetime."""

import hashlib
import os
import stat
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parent))
try:
    from suspended_image_host import (
        OsBoundary,
        altered,
        linked_adapter,
        load_module,
        private_root,
    )
finally:
    sys.path.pop(0)

# The admitted path is re-read on each call, as the real engine re-resolves it.
FAKE_ENGINE = """
from pathlib import Path


def _resolve_worker():
    return Path(__file__).with_name("worker").read_text()
"""
CONTENT = b"independent executable bytes"
STATUS_FIELDS = (
    "st_dev",
    "st_ino",
    "st_uid",
    "st_mode",
    "st_nlink",
    "st_size",
    "st_mtime_ns",
    "st_ctime_ns",
)


class GuardianCase(unittest.TestCase):
    def setUp(self):
        self.root = private_root(self.addCleanup)
        path = linked_adapter(self.root, "trusted_native_guardian.py")
        engine = self.root / "core/network/adapters/native_http.py"
        engine.parent.mkdir(parents=True)
        engine.write_text(FAKE_ENGINE)
        self.worker = engine.with_name("worker")
        self.module = load_module("trusted_native_guardian_under_test", path)
        self.os = self.module.os = OsBoundary()
        self.binary = self.root / "guardian"
        self.binary.write_bytes(CONTENT)
        self.binary.chmod(0o755)
        self.worker.write_text(str(self.binary))
        self.registered = []
        self.progress = []
        self.addCleanup(self.close_descriptors)

    def close_descriptors(self):
        for value in self.registered:
            if value._descriptor is not None:
                os.close(value._descriptor)

    def step(self):
        self.progress.append(len(self.progress))
        # A hash that never ends fails here instead of hanging the suite.
        self.assertLess(len(self.progress), 1000)

    def acquire(self, executable=None):
        return self.module.TrustedNativeGuardian.acquire(
            executable or self.binary, register=self.registered.append, progress=self.step
        )

    def refuses(self, reason, call, *arguments, **keywords):
        with self.assertRaises(self.module.GuardianRefusal) as caught:
            call(*arguments, **keywords)
        self.assertEqual(str(caught.exception), reason)
        return caught.exception

    def override_status(self, **changes):
        """Give the held and the named view the same altered fields."""
        self.os.fstat = lambda descriptor: altered(os.fstat(descriptor), **changes)
        self.os.stat = lambda path, **keywords: altered(os.stat(path, **keywords), **changes)

    def spy_pread(self):
        calls = []

        def pread(descriptor, size, offset):
            calls.append((size, offset))
            return os.pread(descriptor, size, offset)

        self.os.pread = pread
        return calls


# ===============================
# ===============================
# ======= 1/ Acquisition =======
# ===============================
# ===============================


class Acquire(GuardianCase):
    def test_holds_the_admitted_helper_read_only(self):
        flags = []

        def spied(path, requested):
            flags.append((path, requested))
            return os.open(path, requested)

        self.os.open = spied
        value = self.acquire(str(self.binary))
        self.assertEqual(self.registered, [value])
        self.assertEqual(value.path, self.binary)
        self.assertEqual(os.pread(value._descriptor, 100, 0), CONTENT)
        self.assertEqual(value._digest, hashlib.sha256(CONTENT).hexdigest())
        self.assertEqual(
            flags,
            [(self.binary, os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC | os.O_NONBLOCK)],
        )

    def test_registers_before_resolving_anything(self):
        self.worker.unlink()

        def register(value):
            self.assertIsNone(value._descriptor)
            raise LookupError("registration refused")

        with self.assertRaises(LookupError):
            self.module.TrustedNativeGuardian.acquire(
                self.binary, register=register, progress=self.step
            )

    def test_another_executable_is_refused_before_any_open(self):
        self.os.open = lambda *arguments: self.fail("The foreign helper was opened")
        self.refuses("helper", self.acquire, self.root / "foreign")
        self.assertEqual(self.progress, [])

    def test_symbolic_link_keeps_the_system_error(self):
        moved = self.root / "moved"
        self.binary.rename(moved)
        self.binary.symlink_to(moved)
        with self.assertRaises(OSError):
            self.acquire()

    def test_the_deadline_is_checked_before_the_open(self):
        expired = TimeoutError("deadline")

        def progress():
            raise expired

        self.os.open = lambda *arguments: self.fail("The helper was opened after the deadline")
        with self.assertRaises(TimeoutError) as caught:
            self.module.TrustedNativeGuardian.acquire(
                self.binary, register=self.registered.append, progress=progress
            )
        self.assertIs(caught.exception, expired)

    def test_refused_helper_is_closed(self):
        self.binary.chmod(0o775)
        caught = self.refuses("helper", self.acquire)
        self.assertEqual((caught.primary, caught.cleanup), (None, None))
        self.assertIsNone(self.registered[0]._descriptor)

    def test_an_interrupted_acquisition_closes_the_helper(self):
        def interrupted(descriptor, size, offset):
            raise KeyboardInterrupt

        self.os.pread = interrupted
        self.assertRaises(KeyboardInterrupt, self.acquire)
        self.assertIsNone(self.registered[0]._descriptor)

    def test_failed_cleanup_reports_both_errors(self):
        self.binary.chmod(0o775)

        def close(descriptor):
            os.close(descriptor)
            raise OSError("close")

        self.os.close = close
        caught = self.refuses("operation", self.acquire)
        self.assertEqual((str(caught.primary), str(caught.cleanup)), ("helper", "cleanup"))
        self.assertIs(caught.__cause__, caught.primary)


# ============================
# ============================
# ======= 2/ Evidence =======
# ============================
# ============================


class Evidence(GuardianCase):
    def test_identity_separates_every_retained_field(self):
        base = os.stat(self.binary)
        self.assertEqual(self.module.identity(base), self.module.identity(altered(base)))
        for name in STATUS_FIELDS:
            changed = altered(base, **{name: getattr(base, name) + 1})
            self.assertNotEqual(self.module.identity(base), self.module.identity(changed), name)
        accessed = altered(base, st_atime_ns=base.st_atime_ns + 1)
        self.assertEqual(self.module.identity(base), self.module.identity(accessed))

    def test_large_helpers_are_hashed_in_bounded_chunks(self):
        content = os.urandom(65536) + b"tail"
        self.binary.write_bytes(content)
        calls = self.spy_pread()
        value = self.acquire()
        self.assertEqual(value._digest, hashlib.sha256(content).hexdigest())
        self.assertEqual(calls, [(65536, 0), (4, 65536), (1, 65540)] * 2)
        # Open, then twice the hash's two chunks and tail, and validate's own two.
        self.assertEqual(len(self.progress), 1 + 3 * 2 + 2)

    def test_short_reads_resume_where_they_stopped(self):
        self.os.pread = lambda descriptor, size, offset: os.pread(descriptor, min(size, 5), offset)
        self.assertEqual(self.acquire()._digest, hashlib.sha256(CONTENT).hexdigest())

    def test_truncated_and_extended_helpers_are_refused(self):
        for delta in (1, -1):
            self.override_status(st_size=len(CONTENT) + delta)
            self.refuses("helper", self.acquire)

    def test_only_root_and_the_current_user_may_own_the_helper(self):
        self.os.geteuid = lambda: 1000
        for user in (0, 1000):
            self.override_status(st_uid=user)
            self.assertEqual(self.acquire()._initial.st_uid, user)
        for user in (1, 501):
            self.override_status(st_uid=user)
            self.refuses("helper", self.acquire)

    def test_mode_must_be_executable_and_writable_only_by_its_owner(self):
        for bits in (0o100, 0o010, 0o001, 0o755, 0o1755):
            self.override_status(st_mode=stat.S_IFREG | bits)
            self.assertEqual(self.acquire()._initial.st_mode, stat.S_IFREG | bits)
        for bits in (0o644, 0o4755, 0o2755, 0o775, 0o757):
            self.override_status(st_mode=stat.S_IFREG | bits)
            self.refuses("helper", self.acquire)

    def test_only_a_regular_file_with_one_name_is_accepted(self):
        for changes in ({"st_mode": stat.S_IFCHR | 0o755}, {"st_nlink": 0}, {"st_nlink": 2}):
            self.override_status(**changes)
            self.refuses("helper", self.acquire)

    def test_each_view_is_compared_before_and_after_the_hash(self):
        value = self.acquire()
        for name in ("fstat", "stat"):
            for position in (1, 2):
                calls = []

                def view(target, name=name, position=position, calls=calls, **keywords):
                    calls.append(target)
                    status = getattr(os, name)(target, **keywords)
                    changed = len(calls) == position
                    return altered(status, st_ino=1) if changed else status

                setattr(self.os, name, view)
                with self.subTest(view=name, position=position):
                    self.refuses("helper", value.validate, progress=self.step)
                    self.assertEqual(len(calls), position)
                delattr(self.os, name)
        value.validate(progress=self.step)

    def test_moving_both_views_leaves_the_initial_identity_to_object(self):
        value = self.acquire()
        self.override_status(st_ino=1)
        calls = self.spy_pread()
        self.refuses("helper", value.validate, progress=self.step)
        self.assertEqual(calls, [])

    def test_named_views_never_follow_a_link(self):
        value = self.acquire()
        follows = []

        def named(path, *, follow_symlinks=True):
            follows.append(follow_symlinks)
            return os.stat(path, follow_symlinks=follow_symlinks)

        self.os.stat = named
        value.validate(progress=self.step)
        self.assertEqual(follows, [False, False])

    def test_changed_bytes_are_refused_when_every_status_field_is_unchanged(self):
        value = self.acquire()
        frozen = os.stat(self.binary)
        self.os.fstat = lambda descriptor: frozen
        self.os.stat = lambda path, **keywords: frozen
        value.validate(progress=self.step)
        self.binary.write_bytes(CONTENT[::-1])
        self.refuses("helper", value.validate, progress=self.step)

    def test_a_different_admission_is_refused(self):
        value = self.acquire()
        self.worker.write_text("/elsewhere")
        calls = self.spy_pread()
        self.refuses("helper", value.validate, progress=self.step)
        self.assertEqual(calls, [])

    def test_validation_reports_progress_on_entry_and_exit(self):
        value = self.acquire()
        self.progress.clear()
        value.validate(progress=self.step)
        self.assertEqual(len(self.progress), 4)
        self.worker.unlink()
        self.progress.clear()
        with self.assertRaises(FileNotFoundError):
            value.validate(progress=self.step)
        self.assertEqual(len(self.progress), 1)


# ===============================
# ===============================
# ======= 3/ Retirement =======
# ===============================
# ===============================


class Retirement(GuardianCase):
    def test_binding_is_exclusive(self):
        value = self.acquire()
        value.bind_operation(SimpleNamespace(_guardian_retirement_proven=False))
        proven = SimpleNamespace(_guardian_retirement_proven=True)
        self.refuses("state", value.bind_operation, proven)
        self.refuses("cleanup", value.close)

    def test_only_a_proven_retirement_closes_a_bound_helper(self):
        value = self.acquire()
        operation = SimpleNamespace(_guardian_retirement_proven=1)
        value.bind_operation(operation)
        descriptor = value._descriptor
        self.refuses("cleanup", value.close)
        self.assertEqual(os.pread(descriptor, 100, 0), CONTENT)
        operation._guardian_retirement_proven = True
        value.close()
        self.assertRaises(OSError, os.fstat, descriptor)

    def test_a_closed_helper_closes_again_but_never_validates(self):
        value = self.acquire()
        value.close()
        value.close()
        self.progress.clear()
        self.refuses("cleanup", value.validate, progress=self.step)
        self.assertEqual(self.progress, [])

    def test_close_failure_is_a_permanent_debt_without_a_second_close(self):
        value = self.acquire()
        first = KeyboardInterrupt("close")
        closed = []

        def close(descriptor):
            os.close(descriptor)
            closed.append(descriptor)
            raise first

        self.os.close = close
        self.assertIs(self.refuses("cleanup", value.close).__cause__, first)
        self.assertIs(self.refuses("cleanup", value.close).__cause__, first)
        self.assertEqual(len(closed), 1)

    def test_debt_alone_refuses_validation(self):
        value = self.acquire()
        value._close_debt = OSError("earlier close")
        self.progress.clear()
        self.refuses("cleanup", value.validate, progress=self.step)
        self.assertEqual(self.progress, [])


if __name__ == "__main__":
    unittest.main()

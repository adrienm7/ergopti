# ai/tests/macos/unit/python/test_suspended_image_key_mutation.py
"""The held session file: namespace proof, key release and retirement."""

import json
import os
import stat
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
try:
    from suspended_image_cases import SessionCase
    from suspended_image_host import altered
finally:
    sys.path.pop(0)


# ==============================
# ======= 1/ Validation =======
# ==============================
# ==============================


class Validate(SessionCase):
    def test_each_lost_descriptor_or_debt_is_a_cleanup_refusal(self):
        session = self.acquire()
        for name, value in (
            ("_close_debt", OSError()),
            ("_file_fd", None),
            ("_directory_fd", None),
        ):
            with patch.object(session, name, value):
                self.refuses("cleanup", session.validate)
        session.validate()

    def test_every_status_field_is_proven_separately(self):
        session = self.acquire()
        user = os.geteuid()
        cases = [
            (1, {"st_mode": stat.S_IFREG | 0o700}),
            (1, {"st_mode": stat.S_IFDIR | 0o750}),
            (1, {"st_uid": user + 1}),
            (2, {"st_mode": stat.S_IFIFO | 0o600}),
            (2, {"st_mode": stat.S_IFREG | 0o640}),
            (2, {"st_uid": user + 1}),
            (2, {"st_nlink": 0}),
            (2, {"st_nlink": 2}),
        ]
        for position, changes in cases:
            with self.subTest(position=position, changes=changes):
                self.override_fstat(position, **changes)
                self.refuses("session", session.validate)
        del self.os.fstat
        session.validate()

    def test_held_and_named_vnodes_must_all_agree(self):
        session = self.acquire()
        # Moving both views together leaves only the retained identity to object.
        for target in (session._directory_fd, session._file_fd):
            for changes in ({"st_ino": 1}, {"st_dev": 1}):
                named = self.directory if target == session._directory_fd else session.name

                def fstat(descriptor, target=target, changes=changes):
                    status = os.fstat(descriptor)
                    return altered(status, **changes) if descriptor == target else status

                def both(path, named=named, changes=changes, **keywords):
                    status = os.stat(path, **keywords)
                    return altered(status, **changes) if path == named else status

                with self.subTest(target=target, changes=changes):
                    self.os.fstat = fstat
                    self.os.stat = both
                    self.refuses("session", session.validate)
                    del self.os.fstat
                    self.refuses("session", session.validate)
                    del self.os.stat
        session.validate()

    def test_symbolic_links_to_the_originals_are_refused(self):
        session = self.acquire()
        moved = self.root / "moved.json"
        session.path.rename(moved)
        session.path.symlink_to(moved)
        self.refuses("session", session.validate)
        session.path.unlink()
        moved.rename(session.path)
        session.validate()
        self.directory.rename(self.root / "moved")
        self.directory.symlink_to(self.root / "moved")
        self.refuses("session", session.validate)

    def test_any_foreign_byte_is_refused(self):
        session = self.acquire()
        session.path.write_bytes(b"x")
        self.refuses("session", session.validate)
        session._written = b"x"
        session.validate()
        session.path.write_bytes(b"xy")
        self.refuses("session", session.validate)


# ===============================================
# ===============================================
# ======= 2/ Key Release And Retirement =======
# ===============================================
# ===============================================


class Lifecycle(SessionCase):
    def operation(self, **changes):
        self.log = []
        values = {
            "image_ready": True,
            "physically_retired": False,
            "recheck_source": lambda: self.log.append("recheck"),
            "progress": lambda: self.log.append("progress"),
            **changes,
        }
        return SimpleNamespace(**values)

    def test_binding_is_exclusive(self):
        session = self.acquire()
        first = self.operation()
        session.bind_operation(first)
        self.refuses("state", session.bind_operation, self.operation())
        session.release_key(first)

    def test_release_survives_partial_writes_and_orders_its_proofs(self):
        session = self.acquire({"b": 2, "a": [1]})
        operation = self.operation()
        session.bind_operation(operation)

        def write(descriptor, data):
            self.log.append("write")
            return os.write(descriptor, data[:1])

        def fsync(descriptor):
            self.assertEqual(descriptor, session._file_fd)
            self.log.append("fsync")

        self.os.write, self.os.fsync = write, fsync
        session.release_key(operation)
        self.assertEqual(session.path.read_bytes(), b'{"a":[1],"b":2}\n')
        self.assertEqual(self.log, ["recheck"] + ["progress", "write"] * 16 + ["fsync", "recheck"])
        self.refuses("state", session.release_key, operation)

    def test_release_needs_the_bound_live_proven_operation(self):
        for changes in ({"image_ready": False}, {"image_ready": 1}, {"physically_retired": True}):
            session = self.acquire_fresh()
            operation = self.operation(**changes)
            session.bind_operation(operation)
            self.refuses("state", session.release_key, operation)
        session = self.acquire_fresh()
        session.bind_operation(self.operation())
        self.refuses("state", session.release_key, self.operation())
        self.assertEqual(session.path.read_bytes(), b"")
        self.assertEqual(self.log, [])

    def test_release_validates_before_and_after_the_write(self):
        session = self.acquire()
        operation = self.operation()
        session.bind_operation(operation)
        session.path.chmod(0o640)
        self.refuses("session", session.release_key, operation)
        self.assertEqual((self.log, session.path.read_bytes()), ([], b""))
        session.path.chmod(0o600)
        self.os.fsync = lambda descriptor: session.path.chmod(0o640)
        self.refuses("session", session.release_key, operation)
        self.assertEqual(self.log, ["recheck", "progress"])

    def test_payload_is_bounded_at_4096_bytes(self):
        overhead = len(json.dumps({"k": ""}, separators=(",", ":"))) + 1
        accepted = self.acquire_with({"k": "x" * (4096 - overhead)})
        self.assertEqual(accepted.path.stat().st_size, 4096)
        with self.assertRaises(self.refusal) as caught:
            self.acquire_with({"k": "x" * (4097 - overhead)})
        self.assertEqual(str(caught.exception), "session")
        self.assertEqual(self.registered[-1].path.read_bytes(), b"")

    def acquire_with(self, data):
        session = self.module.EmptySession.acquire(
            self.directory, data, register=self.registered.append
        )
        operation = self.operation()
        session.bind_operation(operation)
        session.release_key(operation)
        return session

    def test_a_write_without_progress_is_refused(self):
        session = self.acquire()
        operation = self.operation()
        session.bind_operation(operation)
        self.os.write = lambda descriptor, data: 0
        self.refuses("session", session.release_key, operation)

    def test_retirement_waits_for_the_operation_then_happens_once(self):
        session = self.acquire()
        operation = self.operation()
        session.bind_operation(operation)
        descriptors = [session._file_fd, session._directory_fd]
        for value in (False, 1):
            operation.physically_retired = value
            self.refuses("cleanup", session.retire)
        self.assertTrue(session.path.exists())
        operation.physically_retired = True
        session.retire()
        self.assertFalse(session.path.exists())
        for descriptor in descriptors:
            self.assertRaises(OSError, os.fstat, descriptor)
        session.path.write_bytes(b"later owner")
        session.retire()
        self.assertEqual(session.path.read_bytes(), b"later owner")

    def test_retirement_never_unlinks_a_foreign_file(self):
        session = self.acquire()
        session.path.unlink()
        session.path.write_bytes(b"foreign")
        self.refuses("session", session.retire)
        self.assertEqual(session.path.read_bytes(), b"foreign")

    def test_first_close_failure_is_kept_and_both_descriptors_go(self):
        session = self.acquire()
        descriptors = [session._file_fd, session._directory_fd]
        errors = [KeyboardInterrupt("file"), OSError("directory")]
        closed = []

        def close(descriptor):
            os.close(descriptor)
            closed.append(descriptor)
            raise errors[len(closed) - 1]

        self.os.close = close
        caught = self.refuses("cleanup", session.retire)
        self.assertIs(caught.__cause__, errors[0])
        self.assertEqual(closed, descriptors)
        self.assertIs(self.refuses("cleanup", session.retire).__cause__, errors[0])
        self.assertEqual(closed, descriptors)


if __name__ == "__main__":
    unittest.main()

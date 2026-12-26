# ai/tests/macos/unit/python/test_suspended_image_session_mutation.py
"""The empty session file and its siblings: exclusive, private acquisition."""

import os
import stat
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parent))
try:
    from suspended_image_cases import DIRECTORY_FLAGS, FILE_FLAGS, SessionCase
    from suspended_image_host import NONCE, altered
finally:
    sys.path.pop(0)


# ===============================
# ======= 1/ Acquisition =======
# ===============================
# ===============================


class Decimal(SessionCase):
    def test_accepts_canonical_numbers_up_to_the_maximum(self):
        for text, maximum in (("0", 0), ("7", 7), ("10", 99), ("9" * 20, 10**30)):
            self.assertEqual(self.module.decimal(text, maximum), int(text))
        self.assertEqual(self.module.decimal("1", 1, positive=True), 1)

    def test_refuses_every_other_spelling(self):
        for value in ("", "00", "01", "-1", "+1", "1\n", " 1", "1a", "\u0661", 5, b"5", None):
            self.refuses("protocol", self.module.decimal, value, 100)
        self.refuses("protocol", self.module.decimal, "8", 7)
        self.refuses("protocol", self.module.decimal, "1" * 21, 10**30)
        self.refuses("protocol", self.module.decimal, "0", 7, positive=True)


class Acquire(SessionCase):
    def test_creates_one_private_empty_file_under_the_held_directory(self):
        calls = self.spy_open()
        data = {"token": "secret"}
        session = self.acquire(data)
        data["token"] = "changed by the caller"
        path = self.directory / f"daemon-{NONCE}.json"
        self.assertEqual(session.path, path)
        self.assertEqual(session.data, {"token": "secret"})
        self.assertEqual(path.read_bytes(), b"")
        self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
        self.assertEqual(stat.S_IMODE(self.directory.stat().st_mode), 0o700)
        self.assertEqual(
            calls,
            [
                (self.directory, DIRECTORY_FLAGS, 0o777, None),
                (path.name, FILE_FLAGS, 0o600, session._directory_fd),
            ],
        )
        self.assertEqual(self.registered, [session])

    def test_names_come_from_sixteen_random_bytes(self):
        names = {
            self.module.EmptySession.acquire(
                self.directory, {}, register=self.registered.append
            ).name
            for _ in range(2)
        }
        self.assertEqual(len(names), 2)
        for name in names:
            self.assertRegex(name, r"\Adaemon-[0-9a-f]{32}\.json\Z")

    def test_registers_before_touching_the_file_system(self):
        def register(value):
            self.assertFalse(self.directory.exists())
            self.assertIsNone(value._directory_fd)
            self.assertIsNone(value._file_fd)
            raise LookupError("registration refused")

        with self.assertRaises(LookupError):
            self.module.EmptySession.acquire(self.directory, {}, register=register)
        self.assertFalse(self.directory.exists())

    def test_missing_parent_and_symlinked_directory_keep_their_own_error(self):
        self.directory = self.root / "missing/sessions"
        with self.assertRaises(FileNotFoundError):
            self.acquire()
        actual = self.root / "actual"
        actual.mkdir(mode=0o700)
        self.directory = self.root / "link"
        self.directory.symlink_to(actual)
        with self.assertRaises(OSError):
            self.acquire()
        self.assertEqual(list(actual.iterdir()), [])

    def test_untrusted_directory_is_refused_before_any_file_exists(self):
        # Four ways to be foreign; none may leave a session file behind.
        regular = stat.S_IFREG | 0o700
        for changes in ({"st_mode": regular}, {"st_uid": os.geteuid() + 1}, {"st_ino": 1}):
            self.override_fstat(None, **changes)
            caught = self.refuses("session", self.acquire)
            self.assertEqual((caught.primary, caught.cleanup), (None, None))
            self.assertEqual(list(self.directory.iterdir()), [])
        del self.os.fstat
        for mode in (0o755, 0o500, 0o1700):
            self.directory.chmod(mode)
            self.refuses("session", self.acquire)
            self.assertEqual(list(self.directory.iterdir()), [])
        for value in self.registered:
            self.assertIsNone(value._directory_fd)

    def test_directory_swapped_for_a_link_to_itself_is_refused(self):
        def swap(path, flags, mode=0o777, *, dir_fd=None):
            descriptor = os.open(path, flags, mode, dir_fd=dir_fd)
            self.directory.rename(self.root / "moved")
            self.directory.symlink_to(self.root / "moved")
            return descriptor

        self.os.open = swap
        self.refuses("session", self.acquire)
        self.assertEqual(list((self.root / "moved").iterdir()), [])

    def test_an_interrupted_acquisition_removes_its_own_file(self):
        session = self.acquire()
        # The new file is the first one read, or the second after its session.
        for position, acquire in ((1, self.acquire_fresh), (2, lambda: self.sibling(session))):
            names = sorted(self.directory.iterdir())
            reads = []

            def pread(descriptor, size, offset, position=position, reads=reads):
                reads.append(descriptor)
                if len(reads) == position:
                    raise KeyboardInterrupt
                return os.pread(descriptor, size, offset)

            self.os.pread = pread
            self.assertRaises(KeyboardInterrupt, acquire)
            self.assertEqual(sorted(self.directory.iterdir()), names)
            self.assertIsNone(self.registered[-1]._file_fd)

    def test_an_interrupted_cleanup_reports_both_errors(self):
        interruption = KeyboardInterrupt("unlink")

        def unlink(name, *, dir_fd):
            raise interruption

        session = self.acquire()
        self.os.unlink = unlink
        # The position is the new file's second reading, so its own validation
        # fails once and its retirement gets as far as the interrupted unlink.
        for position, acquire in ((4, self.acquire_fresh), (6, lambda: self.sibling(session))):
            self.override_fstat(position, st_nlink=2)
            caught = self.refuses("operation", acquire)
            self.assertEqual(str(caught.primary), "session")
            self.assertIs(caught.cleanup, interruption)

    def test_an_existing_name_is_never_reused(self):
        self.directory.mkdir(mode=0o700)
        path = self.directory / f"daemon-{NONCE}.json"
        path.write_bytes(b"foreign")
        with self.assertRaises(FileExistsError):
            self.acquire()
        self.assertEqual(path.read_bytes(), b"foreign")

    def test_failed_cleanup_reports_both_errors(self):
        self.os.fstat = lambda descriptor: altered(os.fstat(descriptor), st_nlink=2)
        caught = self.refuses("operation", self.acquire)
        self.assertEqual((str(caught.primary), str(caught.cleanup)), ("session", "session"))
        self.assertIs(caught.__cause__, caught.primary)
        self.assertIsNot(caught.primary, caught.cleanup)

    def test_failed_acquisition_removes_its_own_file(self):
        # Both descriptors are read once when opened, then again to validate, so
        # the fourth reading is the file's; the retirement that follows is clean.
        self.override_fstat(4, st_nlink=2)
        self.refuses("session", self.acquire)
        self.assertEqual(list(self.directory.iterdir()), [])


class Sibling(SessionCase):
    def test_shares_the_nonce_and_the_held_directory(self):
        session = self.acquire()
        for purpose in ("network", "source"):
            calls = self.spy_open()
            sibling = self.sibling(session, purpose)
            path = self.directory / f"{purpose}-{NONCE}.json"
            self.assertEqual((sibling.path, sibling.session), (path, session))
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
            self.assertEqual(path.read_bytes(), b"")
            self.assertEqual(calls, [(path.name, FILE_FLAGS, 0o600, sibling._directory_fd)])
            self.assertNotEqual(sibling._directory_fd, session._directory_fd)
            self.assertFalse(os.get_inheritable(sibling._directory_fd))
            self.assertIs(self.registered[-1], sibling)
            sibling.retire()
            self.assertFalse(path.exists())
        session.validate()

    def test_its_directory_descriptor_is_made_private_explicitly(self):
        session = self.acquire()
        calls = []
        self.os.set_inheritable = lambda *arguments: calls.append(arguments)
        sibling = self.sibling(session)
        self.assertEqual(calls, [(sibling._directory_fd, False)])

    def test_unknown_purpose_or_name_is_refused_unregistered(self):
        session = self.acquire()
        count = len(self.registered)
        self.refuses("session", self.sibling, session, "daemon")
        for name in ("daemon-" + "0" * 31 + ".json", "daemon-" + "0" * 32 + "xjson", "other"):
            self.refuses("session", self.sibling, SimpleNamespace(name=name))
        self.assertEqual(len(self.registered), count)

    def test_registers_before_validating_the_session(self):
        session = self.acquire()
        session.path.chmod(0o640)

        def register(value):
            self.assertIsNone(value._directory_fd)
            self.assertIsNone(value._file_fd)
            self.registered.append(value)

        self.refuses("session", self.sibling, session, register=register)
        self.assertIsNone(self.registered[-1]._directory_fd)
        self.assertEqual(list(self.directory.iterdir()), [session.path])

    def test_session_lost_during_acquisition_retires_the_sibling(self):
        session = self.acquire()
        validations = []

        def validate():
            validations.append(sorted(path.name for path in self.directory.iterdir()))
            if len(validations) == 2:
                raise self.refusal("session")

        session.validate = validate
        self.refuses("session", self.sibling, session)
        self.assertEqual([len(names) for names in validations], [1, 2])
        self.assertEqual(list(self.directory.iterdir()), [session.path])

    def test_untrusted_sibling_file_reports_both_errors(self):
        session = self.acquire()

        def fstat(descriptor):
            status = os.fstat(descriptor)
            foreign = descriptor not in (session._file_fd, session._directory_fd)
            return altered(status, st_nlink=2) if foreign else status

        self.os.fstat = fstat
        caught = self.refuses("operation", self.sibling, session)
        self.assertEqual((str(caught.primary), str(caught.cleanup)), ("session", "session"))
        self.assertIs(caught.__cause__, caught.primary)


# ==============================


if __name__ == "__main__":
    unittest.main()

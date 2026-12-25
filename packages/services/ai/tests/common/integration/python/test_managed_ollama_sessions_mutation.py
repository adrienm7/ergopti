# packages/services/ai/tests/common/integration/python/test_managed_ollama_sessions_mutation.py

"""Pin private lease reading and finite authenticated session selection."""

import importlib.util
import json
import os
from pathlib import Path
import signal
import stat
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

SOURCE = Path(__file__).resolve().parents[4] / "src" / "common" / "adapters" / "python"
SPEC = importlib.util.spec_from_file_location(
    "sessions_mutation_subject", SOURCE / "managed_ollama_sessions.py"
)
SESSIONS = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SESSIONS)

REFUSAL = SESSIONS.POLICY.RuntimeRefusal
FSTAT, READ, STAT = os.fstat, os.read, os.stat
NAME = "daemon-owned.json"
SESSION = {
    "version": 1,
    "token": "a" * 64,
    "source_commit": "b" * 40,
    "binary_sha256": "c" * 64,
    "asset_sha256": "d" * 64,
    "device": "1",
    "inode": "2",
    "port": "11434",
}
EXPECTED = {
    key: SESSION[key]
    for key in ("source_commit", "binary_sha256", "asset_sha256", "device", "inode")
}
STAT_FIELDS = ("st_dev", "st_ino", "st_uid", "st_mode", "st_nlink", "st_size")


def open_descriptors():
    return len(os.listdir("/proc/self/fd"))


class Fixture(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name) / "leases"
        self.root.mkdir(mode=0o700)
        before = open_descriptors()
        self.addCleanup(lambda: self.assertEqual(open_descriptors(), before, "descriptor leak"))

    def write(self, name=NAME, data=None, mode=0o600):
        path = self.root / name
        path.write_bytes(json.dumps(SESSION).encode() if data is None else data)
        path.chmod(mode)
        return path

    def refused(self, reason, function, *arguments, **keywords):
        with self.assertRaises(REFUSAL) as caught:
            function(*arguments, **keywords)
        self.assertEqual(str(caught.exception), reason)


# ===============================
# ===== 1) Lease directory ======
# ===============================


class DirectoryTests(Fixture):
    def test_identity_covers_every_fenced_field(self):
        value = SimpleNamespace(**{name: index for index, name in enumerate(STAT_FIELDS)})
        self.assertEqual(SESSIONS.identity(value), (0, 1, 2, 3, 4, 5))

    def test_owner_only_directories_are_opened(self):
        for mode in (0o700, 0o500):
            self.root.chmod(mode)
            descriptor = SESSIONS.directory_descriptor(self.root)
            self.assertEqual(FSTAT(descriptor).st_ino, self.root.stat().st_ino)
            os.close(descriptor)
        self.root.chmod(0o700)

    def test_group_or_other_access_is_refused(self):
        for mode in (0o740, 0o720, 0o710, 0o704, 0o702, 0o701):
            with self.subTest(mode=mode):
                self.root.chmod(mode)
                self.refused("session", SESSIONS.directory_descriptor, self.root)

    def test_foreign_owner_symlink_and_file_are_refused(self):
        with patch.object(SESSIONS.os, "geteuid", return_value=os.geteuid() + 1):
            self.refused("session", SESSIONS.directory_descriptor, self.root)
        link = self.root.parent / "link"
        link.symlink_to(self.root)
        for path in (link, self.write()):
            with self.subTest(path=path), self.assertRaises(OSError):
                SESSIONS.directory_descriptor(path)


# =============================
# ===== 2) Private lease ======
# =============================


class ReadTests(Fixture):
    def read(self, name=NAME):
        return SESSIONS.read_session(self.root, name)

    def test_returns_the_parsed_session(self):
        for name in (NAME, "daemon-A_b-9.json"):
            self.write(name)
            self.assertEqual(self.read(name), SESSION)

    def test_name_grammar(self):
        for name in (
            "daemon-.json",
            "xdaemon-a.json",
            "daemon-a.json.bak",
            "daemon-a.b.json",
            "daemon-aXjson",
            "owned.json",
        ):
            with self.subTest(name=name):
                self.write(name)
                self.refused("session", self.read, name)

    def test_size_bounds_are_inclusive_and_checked_before_parsing(self):
        raw = json.dumps(SESSION).encode()
        self.write(data=raw.ljust(SESSIONS.MAXIMUM_SESSION_BYTES))
        self.assertEqual(self.read(), SESSION)
        for data in (raw.ljust(4097), b""):
            with self.subTest(size=len(data)):
                self.write(data=data)
                self.refused("session", self.read)

    def test_mode_links_and_invalid_content(self):
        for mode in (0o640, 0o400, 0o700):
            with self.subTest(mode=mode):
                self.write(mode=0o600)
                self.write(mode=mode) if mode != 0o400 else (self.root / NAME).chmod(mode)
                self.refused("session", self.read)
                (self.root / NAME).chmod(0o600)
        self.write(data=b"{}")
        self.refused("session", self.read)
        self.write(data=b"nope")
        self.refused("metadata", self.read)
        os.link(self.write(), self.root / "second")
        self.refused("session", self.read)

    def test_symlinked_lease_is_not_followed(self):
        target = self.write("target")
        (self.root / NAME).symlink_to(target)
        with self.assertRaises(OSError):
            self.read()

    def test_fifo_is_refused_without_blocking(self):
        os.mkfifo(self.root / NAME, 0o600)

        def blocked(*_):
            raise AssertionError("opening the FIFO blocked")

        self.addCleanup(signal.signal, signal.SIGALRM, signal.signal(signal.SIGALRM, blocked))
        signal.alarm(10)
        self.addCleanup(signal.alarm, 0)
        self.refused("session", self.read)

    def test_file_type_and_owner_of_the_opened_descriptor(self):
        self.write()
        for change in (
            {"st_mode": stat.S_IFCHR | 0o600},
            {"st_uid": os.geteuid() + 1},
        ):
            with self.subTest(change=change):

                def fstat(descriptor, change=change):
                    value = FSTAT(descriptor)
                    if stat.S_ISDIR(value.st_mode):
                        return value
                    fields = {name: getattr(value, name) for name in STAT_FIELDS}
                    return SimpleNamespace(**{**fields, **change})

                # STAT results are altered alike so that only the admission rule can refuse.
                def current(*arguments, fstat_change=change, **keywords):
                    value = STAT(*arguments, **keywords)
                    if "dir_fd" not in keywords:
                        return value
                    fields = {name: getattr(value, name) for name in STAT_FIELDS}
                    return SimpleNamespace(**{**fields, **fstat_change})

                with (
                    patch.object(SESSIONS.os, "fstat", side_effect=fstat),
                    patch.object(SESSIONS.os, "stat", side_effect=current),
                ):
                    self.refused("session", self.read)

    def test_short_read_is_refused(self):
        self.write(data=json.dumps(SESSION).encode() + b"\n")
        with patch.object(SESSIONS.os, "read", side_effect=lambda fd, size: READ(fd, size)[:-1]):
            self.refused("session", self.read)

    def test_change_of_the_opened_file_during_the_read(self):
        path = self.write()

        def read(descriptor, size):
            data = READ(descriptor, size)
            path.chmod(0o400)
            return data

        with patch.object(SESSIONS.os, "read", side_effect=read):
            self.refused("session", self.read)

    def test_name_replaced_after_the_descriptor_checks(self):
        self.write()
        replacement = self.write("replacement")

        def current(*arguments, **keywords):
            if "dir_fd" in keywords:
                os.replace(replacement, self.root / NAME)
            return STAT(*arguments, **keywords)

        with patch.object(SESSIONS.os, "stat", side_effect=current):
            self.refused("session", self.read)

    def test_name_turned_into_a_link_to_the_same_lease(self):
        path = self.write()

        def current(*arguments, **keywords):
            if "dir_fd" in keywords:
                os.rename(path, self.root / "moved")
                path.symlink_to("moved")
            return STAT(*arguments, **keywords)

        with patch.object(SESSIONS.os, "stat", side_effect=current):
            self.refused("session", self.read)

    def test_directory_turned_into_a_link_to_itself(self):
        self.write()

        def read(descriptor, size):
            moved = self.root.parent / "moved"
            os.rename(self.root, moved)
            self.root.symlink_to(moved)
            return READ(descriptor, size)

        with patch.object(SESSIONS.os, "read", side_effect=read):
            self.refused("session", self.read)

    def test_directory_replaced_during_the_read(self):
        self.write()

        def read(descriptor, size):
            os.rename(self.root, self.root.parent / "moved")
            self.root.mkdir(mode=0o700)
            return READ(descriptor, size)

        with patch.object(SESSIONS.os, "read", side_effect=read):
            self.refused("session", self.read)


# =========================
# ===== 3) Selection ======
# =========================


class SelectTests(Fixture):
    def setUp(self):
        super().setUp()
        self.authenticated = []
        self.clock = [100.0]
        patcher = patch.object(SESSIONS.time, "monotonic", side_effect=lambda: self.clock[0])
        patcher.start()
        self.addCleanup(patcher.stop)

    def authenticate(self, session, remaining):
        self.authenticated.append((session, remaining))
        return "selected"

    def select(self, port=11434, expected=EXPECTED, authenticate=None, timeout=2, **keywords):
        return SESSIONS.select(
            self.root, port, expected, authenticate or self.authenticate, timeout, **keywords
        )

    def candidates(self, *names):
        for name in names:
            self.write(name, b"")

    def test_default_reader_reads_real_leases(self):
        self.write()
        self.assertEqual(self.select(), "selected")
        self.assertEqual(self.authenticated, [(SESSION, 2.0)])

    def test_inclusive_port_bounds_and_float_timeout(self):
        self.candidates("a")
        for port in (1024, 65535):
            reader = lambda *_, port=port: {**SESSION, "port": str(port)}  # noqa: E731
            self.assertEqual(self.select(port, timeout=0.5, read_candidate=reader), "selected")

    def test_arguments_are_validated(self):
        self.candidates("a")
        cases = [{"port": value} for value in (1023, 65536, True, "11434", 11434.0)]
        cases += [
            {"timeout": value} for value in (0, -1, True, "2", None, float("inf"), float("nan"))
        ]
        cases.append({"expected": {**EXPECTED, "port": "11434"}})
        cases.append({"expected": {k: v for k, v in EXPECTED.items() if k != "inode"}})
        for case in cases:
            with self.subTest(case=case):
                port = case.get("port", 11434)
                self.refused(
                    "session",
                    self.select,
                    read_candidate=lambda *_, port=port: {**SESSION, "port": str(port)},
                    **case,
                )
        self.refused("session", SESSIONS.select, self.root, 11434, EXPECTED, "no", 2)
        self.refused("session", self.select, read_candidate=0)
        self.assertEqual(self.authenticated, [])

    def test_session_count_is_bounded(self):
        self.candidates(*[f"entry-{index:02}" for index in range(64)])
        self.assertEqual(self.select(read_candidate=lambda *_: SESSION), "selected")
        self.candidates("entry-64")
        self.refused("session", self.select, read_candidate=lambda *_: SESSION)

    def test_candidates_are_visited_in_name_order_until_one_matches(self):
        names = ["b", "h", "a", "f", "c", "g", "e", "d"]
        self.candidates(*names)
        seen = []

        def reader(directory, name):
            self.assertEqual(directory, self.root)
            seen.append(name)
            if name == "a":
                raise OSError("gone")
            if name == "b":
                raise REFUSAL("session")
            changes = dict(zip("cdefg", EXPECTED))
            if name in changes:
                return {**SESSION, changes[name]: "other"}
            return {**SESSION, "token": name}

        self.assertEqual(self.select(read_candidate=reader), "selected")
        self.assertEqual(seen, sorted(names))
        self.assertEqual([entry[0]["token"] for entry in self.authenticated], ["h"])

    def test_other_port_is_not_authenticated(self):
        self.candidates("a")
        self.refused("session", self.select, 11435, read_candidate=lambda *_: SESSION)
        self.assertEqual(self.authenticated, [])

    def test_rejected_listeners_fall_through_to_the_next_lease(self):
        self.candidates("a", "b", "c")
        failures = [OSError("closed"), REFUSAL("session")]

        def authenticate(session, remaining):
            if failures:
                raise failures.pop(0)
            return session["token"]

        reader = lambda directory, name: {**SESSION, "token": name}  # noqa: E731
        self.assertEqual(self.select(authenticate=authenticate, read_candidate=reader), "c")

    def test_unexpected_errors_propagate(self):
        self.candidates("a")

        def broken(*_):
            raise KeyError("bug")

        with self.assertRaises(KeyError):
            self.select(read_candidate=broken)
        with self.assertRaises(KeyError):
            self.select(authenticate=broken, read_candidate=lambda *_: SESSION)

    def test_nothing_admitted_is_a_session_refusal(self):
        self.refused("session", self.select)

    def test_authentication_receives_what_is_left_of_the_budget(self):
        self.candidates("a")

        def reader(*_):
            self.clock[0] += 1.5
            return SESSION

        self.select(read_candidate=reader)
        self.assertEqual(self.authenticated, [(SESSION, 0.5)])

    def test_budget_spent_by_a_read_stops_before_authentication(self):
        self.candidates("a")

        def reader(*_):
            self.clock[0] += 2
            return SESSION

        self.refused("deadline", self.select, read_candidate=reader)
        self.assertEqual(self.authenticated, [])

    def test_budget_spent_before_a_read_stops_before_reading(self):
        self.candidates("a", "b")
        seen = []

        def reader(directory, name):
            seen.append(name)
            self.clock[0] += 2
            raise OSError("slow")

        self.refused("deadline", self.select, read_candidate=reader)
        self.assertEqual(seen, ["a"])


if __name__ == "__main__":
    unittest.main()

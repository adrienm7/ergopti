# tools/build/remap-runtime/tests/patch/remap_runtime_patch_reading_mutation_test.py
"""How one source input is read, how Git is asked, and when both give up."""

import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
from remap_runtime_patch_mutation_support import Clock, SUBJECT, soon  # noqa: E402

LARGEST = 8 * 1024 * 1024
INVALID = "The caller's finite absolute deadline expired or is invalid"
NOT_ORDINARY = "Source input is not a bounded ordinary file"
UNAVAILABLE = "Source input is unavailable or redirected"


class Case(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.base = Path(directory.name).resolve()
        self.file = self.base / "input"
        self.file.write_bytes(b"content")

    def refused(self, code, message, operation):
        with self.assertRaises(SUBJECT.PatchRefusal) as caught:
            operation()
        self.assertEqual((caught.exception.code, str(caught.exception)), (code, message))

    def read(self, path, deadline=None):
        return SUBJECT._read_original(path, deadline or soon())

    def proxy(self, **replaced):
        names = dict(vars(os))
        names.update(replaced)
        return mock.patch.object(SUBJECT, "os", SimpleNamespace(**names))


class Inputs(Case):
    def test_the_bytes_and_the_identity_of_an_ordinary_file(self):
        data, info = self.read(self.file)
        self.assertEqual((data, info.st_ino), (b"content", self.file.stat().st_ino))

    def test_the_largest_admitted_file_and_one_byte_more(self):
        with self.file.open("wb") as stream:
            stream.truncate(LARGEST)
        self.assertEqual(len(self.read(self.file)[0]), LARGEST)
        with self.file.open("ab") as stream:
            stream.write(b"x")
        self.refused("unsafe_path", NOT_ORDINARY, lambda: self.read(self.file))

    def test_a_pipe_is_not_an_input_and_is_not_waited_for(self):
        os.mkfifo(self.base / "pipe")
        self.refused("unsafe_path", NOT_ORDINARY, lambda: self.read(self.base / "pipe"))

    def test_a_link_a_directory_or_an_absent_file_is_unavailable(self):
        (self.base / "link").symlink_to(self.file)
        for name in ("link", "absent", "."):
            with self.subTest(name=name):
                self.refused("unsafe_path", UNAVAILABLE, lambda: self.read(self.base / name))

    def test_any_change_of_identity_while_reading(self):
        real = os.fstat
        fields = ("st_mode", "st_dev", "st_ino", "st_size", "st_mtime_ns", "st_ctime_ns")
        # The mode is not part of the identity; each of the other five is.
        for field in fields[1:]:
            seen = []

            def shifting(descriptor):
                info = real(descriptor)
                values = {name: getattr(info, name) for name in fields}
                if seen:
                    values[field] += 1
                seen.append(1)
                return SimpleNamespace(**values)

            with self.subTest(field=field), self.proxy(fstat=shifting):
                self.refused(
                    "source_changed", "Source changed while reading", lambda: self.read(self.file)
                )

    def test_fewer_bytes_than_the_file_claims(self):
        real = os.fstat

        def longer(descriptor):
            info = real(descriptor)
            return SimpleNamespace(
                st_mode=info.st_mode,
                st_dev=info.st_dev,
                st_ino=info.st_ino,
                st_size=info.st_size + 1,
                st_mtime_ns=info.st_mtime_ns,
                st_ctime_ns=info.st_ctime_ns,
            )

        with self.proxy(fstat=longer):
            self.refused(
                "source_changed", "Source changed while reading", lambda: self.read(self.file)
            )

    def test_the_deadline_is_checked_before_and_after_the_read(self):
        clock, opened = Clock(), []

        def opening(*args):
            opened.append(1)
            clock.expire()
            return os.open(*args)

        with clock.installed(), self.proxy(open=opening):
            self.refused("deadline", INVALID, lambda: self.read(self.file, clock.deadline))
            self.assertEqual(opened, [1])
            self.refused("deadline", INVALID, lambda: self.read(self.file, clock.deadline))
        self.assertEqual(opened, [1])


class Inspection(Case):
    def git(self, run, clock):
        with clock.installed(), mock.patch.object(SUBJECT.subprocess, "run", run):
            return SUBJECT._git(self.base, ["status"], clock.deadline)

    def answered(self, clock, asked, expire=False):
        def run(command, **options):
            asked.append(options["timeout"])
            if expire:
                clock.expire()
            return SimpleNamespace(returncode=0, stdout=b"answer")

        return run

    def test_git_is_given_only_the_time_that_remains(self):
        clock, asked = Clock(), []
        self.assertEqual(self.git(self.answered(clock, asked), clock), b"answer")
        self.assertEqual(asked, [clock.deadline - clock.now])

    def test_an_expired_caller_does_not_start_git(self):
        clock, asked = Clock(), []
        run = self.answered(clock, asked)
        clock.expire()
        self.refused("deadline", INVALID, lambda: self.git(run, clock))
        self.assertEqual(asked, [])

    def test_an_answer_that_arrives_too_late_is_refused(self):
        clock, asked = Clock(), []
        run = self.answered(clock, asked, expire=True)
        self.refused("deadline", INVALID, lambda: self.git(run, clock))

    def test_git_that_outlives_the_deadline(self):
        def hung(command, **options):
            raise subprocess.TimeoutExpired(command, options["timeout"])

        self.refused(
            "deadline",
            "A source inspection exceeded the caller's deadline",
            lambda: self.git(hung, Clock()),
        )


class Walking(Case):
    def walk(self, clock, names):
        """Walk a listing of the given links, expiring while a chosen one is sealed."""
        sealed = []
        for name in names:
            (self.base / name).symlink_to(name + "-target")
        entries = b"".join(
            b"120000 blob %s\t%s\x00"
            % (
                hashlib.sha1(b"blob %d\x00%s-target" % (len(name) + 7, name.encode()))
                .hexdigest()
                .encode(),
                name.encode(),
            )
            for name in names
        )

        def sealing(data):
            sealed.append(data)
            clock.expire()
            return hashlib.sha256(data)

        fake = SimpleNamespace(sha1=hashlib.sha1, sha256=sealing)
        with (
            clock.installed(),
            mock.patch.object(SUBJECT, "hashlib", fake),
            mock.patch.object(SUBJECT, "_git", side_effect=[b"pin", b"", entries]),
        ):
            self.refused(
                "deadline",
                INVALID,
                lambda: SUBJECT._inventory(self.base, Path(), "pin", clock.deadline),
            )
        return len(sealed)

    def test_no_further_entry_is_sealed_after_the_expiry(self):
        self.assertEqual(self.walk(Clock(), ("a", "b")), 1)

    def test_an_expiry_on_the_last_entry_returns_no_inventory(self):
        self.assertEqual(self.walk(Clock(), ("a",)), 1)

    def test_a_listed_directory_link_is_not_walked(self):
        (self.base / "alias").symlink_to(self.base)
        self.refused(
            "unsafe_path",
            "Source directory must be ordinary and canonical",
            lambda: SUBJECT._inventory(self.base / "alias", Path(), "pin", soon()),
        )


class Planning(Case):
    def test_an_expired_caller_has_no_path_looked_at(self):
        clock = Clock()
        clock.expire()
        with clock.installed():
            self.refused(
                "deadline",
                INVALID,
                lambda: SUBJECT.plan_namespace(self.base / "absent", clock.deadline),
            )

    def test_an_expiry_after_the_last_inventory_yields_no_plan(self):
        clock, walked = Clock(), []

        def inventory(*args):
            walked.append(1)
            if len(walked) == 2:
                clock.expire()
            return ()

        with (
            clock.installed(),
            mock.patch.object(SUBJECT, "_inventory", inventory),
            mock.patch.object(SUBJECT, "_read_original", return_value=(b"", None)),
            mock.patch.object(SUBJECT, "assemble_namespace", return_value=dict(SUBJECT.PREIMAGES)),
        ):
            self.refused(
                "deadline", INVALID, lambda: SUBJECT.plan_namespace(self.base, clock.deadline)
            )
        self.assertEqual(len(walked), 2)


if __name__ == "__main__":
    unittest.main()

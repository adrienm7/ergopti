# tools/ci/runner/ubuntu_apt_run_mutation_test.py

"""
==============================================================================
MODULE: Ubuntu Acquisition Run Mutation Tests
DESCRIPTION:
Archive cache, retries, private namespace, cleanup, entry point and script
exit codes of the CI acquisition. No APT runs; files live in temp folders.
==============================================================================
"""

import contextlib
import errno
import hashlib
import io
import os
import signal
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ubuntu_apt as owner  # noqa: E402
import ubuntu_apt_test as ports  # noqa: E402
import ubuntu_apt_mutation_test as base  # noqa: E402

VALID = base.VALID
CANONICAL = base.CANONICAL
MIRRORS = base.MIRRORS
MIRRORED = base.MIRRORED


class Cache(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="ubuntu-apt-mutation-")
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)

    def file(self, name, raw):
        path = self.folder / name
        path.write_bytes(raw)
        return path

    def test_only_a_regular_file_of_the_planned_size_is_read(self):
        path = self.file("a", b"abc")
        self.assertEqual(owner.read_cached_archive(path, 3), b"abc")
        self.assertIsNone(owner.read_cached_archive(path, 4))
        self.assertIsNone(owner.read_cached_archive(self.folder / "absent", 3))
        os.mkfifo(self.folder / "fifo")
        self.assertIsNone(owner.read_cached_archive(self.folder / "fifo", 0))

    def test_an_unexpected_open_error_propagates(self):
        with patch.object(owner.os, "open", side_effect=PermissionError(errno.EACCES, "no")):
            with self.assertRaises(PermissionError):
                owner.read_cached_archive(self.folder / "a", 3)

    def test_a_descriptor_size_that_disagrees_with_the_bytes_admits_nothing(self):
        def facts(size):
            return SimpleNamespace(st_mode=stat.S_IFREG, st_size=size)

        # The file changed between stat and read, in either direction.
        for raw, reported, planned in ((b"abc", 4, 3), (b"abcdef", 3, 3)):
            path = self.file("a", raw)
            with patch.object(owner.os, "fstat", return_value=facts(reported)):
                self.assertIsNone(owner.read_cached_archive(path, planned))

    def test_short_reads_are_joined_without_separator(self):
        path = self.file("a", b"abcdef")
        native = os.read
        with patch.object(owner.os, "read", lambda fd, size: native(fd, min(size, 2))):
            self.assertEqual(owner.read_cached_archive(path, 6), b"abcdef")

    def test_the_import_reports_exactly_what_it_reused(self):
        restored, archives = self.folder / "r", self.folder / "a"
        restored.mkdir()
        archives.mkdir()
        (restored / "b.deb").write_bytes(b"bb")
        (restored / "c.deb").write_bytes(b"cc")
        digest = hashlib.sha256(b"bb").hexdigest()
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            owner.import_cached_archives(
                [("a.deb", 2), ("b.deb", 2), ("c.deb", 2)],
                {"a.deb": digest, "b.deb": digest},
                restored,
                archives,
            )
        self.assertEqual(out.getvalue(), "Ubuntu archive cache: 1 of 3 planned archives reused\n")
        self.assertEqual([p.name for p in archives.iterdir()], ["b.deb"])

    def test_export_skips_missing_files_only_for_a_stopped_download(self):
        archives, used = self.folder / "a", self.folder / "u"
        archives.mkdir()
        used.mkdir()
        (archives / "b.deb").write_bytes(b"new")
        (archives / "c.deb").write_bytes(b"new")
        (used / "c.deb").write_bytes(b"old")
        plan = [("a.deb", 3), ("b.deb", 3), ("c.deb", 3)]
        owner.export_used_archives(plan, archives, used, downloaded_only=True)
        self.assertEqual((used / "b.deb").read_bytes(), b"new")
        self.assertEqual((used / "c.deb").read_bytes(), b"old")
        self.assertFalse((used / "a.deb").exists())
        with self.assertRaises(FileNotFoundError):
            owner.export_used_archives(plan, archives, used)

    def test_cache_halves_must_be_real_directories(self):
        (self.folder / "restored").mkdir()
        (self.folder / "used").symlink_to(self.folder / "restored")
        with self.assertRaisesRegex(ValueError, "^Ubuntu archive cache directory refused$"):
            owner.deb_cache_directories(self.folder)


class NetworkCall(unittest.TestCase):
    def run_call(self, outcomes, stderr=None, printer=None):
        calls, waits = [], []

        def execute(argv, **kwargs):
            calls.append(kwargs)
            outcome = outcomes[len(calls) - 1]
            if outcome is not None:
                raise outcome
            return "done"

        stream = stderr or io.StringIO()
        with patch.object(owner.sys, "stderr", stream):
            result = owner.run_network_call(execute, ["apt"], "index update", waits.append)
        return result, calls, waits, stream

    def test_the_last_attempt_is_checked_and_returns(self):
        failure = subprocess.CalledProcessError(9, ["apt"])
        result, calls, waits, stream = self.run_call([failure, failure, None])
        self.assertEqual(result, "done")
        self.assertEqual(calls, [{"check": True, "timeout": bound} for bound in (120, 240, 480)])
        self.assertEqual(waits, [15, 30])
        self.assertEqual(
            stream.getvalue().splitlines(),
            [
                "APT index update attempt 1 of 3 exited with status 9; retrying in 15 s",
                "APT index update attempt 2 of 3 exited with status 9; retrying in 30 s",
            ],
        )

    def test_the_notice_is_flushed(self):
        seen = []
        failure = subprocess.CalledProcessError(9, ["apt"])
        with patch("builtins.print", lambda *a, **k: seen.append(k)):
            self.run_call([failure, None])
        self.assertIs(seen[0]["flush"], True)

    def test_an_unavailable_notice_raises_the_apt_failure_without_waiting(self):
        failure = subprocess.CalledProcessError(9, ["apt"])
        waits = []

        def execute(argv, **kwargs):
            raise failure

        with patch("builtins.print", side_effect=ValueError("closed")):
            with self.assertRaises(subprocess.CalledProcessError) as caught:
                owner.run_network_call(execute, ["apt"], "download", waits.append)
        self.assertIs(caught.exception, failure)
        self.assertEqual(waits, [])
        self.assertEqual(failure.__notes__, ["APT retry notice unavailable"])
        self.assertTrue(failure.__suppress_context__)


class Acquisition(unittest.TestCase):
    def test_private_files_directories_modes_and_owners(self):
        roles, modes = [], {}
        require = owner.require_owned

        def recording(facts, role, directory=False):
            roles.append((role, directory))
            return require(facts, role, directory=directory)

        def execute(argv, **kwargs):
            root = Path(argv[2].split("=", 1)[1]).parent
            for name in (".", "lists", "cache", "cache/archives/partial"):
                if (root / name).exists():
                    modes[name] = stat.S_IMODE((root / name).stat().st_mode)

        with base.temporary_directory() as cache:
            (cache / "restored").mkdir()
            (cache / "used").mkdir()
            captured = []

            def capture(argv, **kwargs):
                captured.append((argv, kwargs))
                return SimpleNamespace(stdout="")

            previous = os.umask(0)
            try:
                with (
                    patch.object(owner, "require_owned", recording),
                    contextlib.redirect_stdout(io.StringIO()),
                ):
                    ports.acquire_as_root(
                        MIRRORED,
                        ["x"],
                        execute,
                        keyring=CANONICAL,
                        mirrors=MIRRORS,
                        deb_cache=cache,
                        capture=capture,
                    )
            finally:
                os.umask(previous)
        self.assertEqual(
            roles,
            [
                ("private-keyring", False),
                ("private-mirrors", False),
                ("private-source", False),
                ("private-namespace", True),
            ],
        )
        self.assertEqual(
            modes, {".": 0o555, "lists": 0o755, "cache": 0o755, "cache/archives/partial": 0o755}
        )
        # An empty plan asks apt-cache for nothing.
        self.assertEqual(len(captured), 1)
        argv, kwargs = captured[0]
        self.assertEqual(argv[-4:], ["--print-uris", "-qq", "install", "x"])
        self.assertEqual(
            kwargs, {"check": True, "capture_output": True, "text": True, "timeout": 1200}
        )

    def test_the_index_query_is_checked_captured_text_with_a_deadline(self):
        captured = []

        def capture(argv, **kwargs):
            captured.append((argv, kwargs))
            if argv[0] == "/usr/bin/apt-cache":
                return SimpleNamespace(stdout="")
            return SimpleNamespace(stdout="'u' a_1_all.deb 3 MD5Sum:0a")

        def execute(argv, **kwargs):
            archives = Path(next(v for v in argv if v.startswith("Dir::Cache=")).split("=")[1])
            if "--download-only" in argv:
                (archives / "archives" / "a_1_all.deb").write_bytes(b"abc")

        with base.temporary_directory() as cache:
            (cache / "restored").mkdir()
            (cache / "used").mkdir()
            with contextlib.redirect_stdout(io.StringIO()):
                ports.acquire_as_root(
                    VALID, ["a"], execute, keyring=CANONICAL, deb_cache=cache, capture=capture
                )
            self.assertEqual((cache / "used" / "a_1_all.deb").read_bytes(), b"abc")
        self.assertEqual(captured[1][0][-2:], ["show", "a=1"])
        self.assertEqual(
            captured[1][1], {"check": True, "capture_output": True, "text": True, "timeout": 1200}
        )

    def test_the_index_update_failure_is_labelled(self):
        def execute(argv, **kwargs):
            raise subprocess.CalledProcessError(1, argv)

        with patch.object(owner.sys, "stderr", io.StringIO()):
            with self.assertRaises(subprocess.CalledProcessError) as caught:
                ports.acquire_as_root(VALID, ["x"], execute, keyring=CANONICAL)
        self.assertEqual(
            caught.exception.__notes__, ["APT index update failed on each of its 3 attempts"]
        )

    def cleanup_refusing(self):
        native = tempfile.TemporaryDirectory

        class Refusing:
            def __init__(self, **kwargs):
                self.native = native(**kwargs)
                self.name = self.native.name

            def cleanup(self):
                Path(self.name).chmod(0o755)
                self.native.cleanup()
                raise OSError("cleanup refused")

        return patch.object(owner.tempfile, "TemporaryDirectory", Refusing)

    def test_a_cleanup_refusal_fails_an_otherwise_successful_run(self):
        # Patched outside the owner ports: the cleanup port wraps nothing else.
        with self.cleanup_refusing(), patch.object(owner, "require_owned"):
            with self.assertRaisesRegex(OSError, "^cleanup refused$"):
                owner.acquire(VALID, ["x"], lambda *a, **k: None, keyring=CANONICAL)

    def refused_after_install(self, stream):
        primary = subprocess.CalledProcessError(2, ["apt"])

        def execute(argv, **kwargs):
            if argv[-1] != "update" and "--download-only" not in argv:
                raise primary

        with (
            self.cleanup_refusing(),
            patch.object(owner, "require_owned"),
            patch.object(owner.sys, "stderr", stream),
        ):
            try:
                owner.acquire(VALID, ["x"], execute, keyring=CANONICAL)
            except BaseException as error:
                return primary, error
        self.fail("the install failure was lost")

    def test_the_cleanup_refusal_is_reported_beside_the_primary(self):
        stream = io.StringIO()
        primary, error = self.refused_after_install(stream)
        self.assertIs(error, primary)
        self.assertEqual(stream.getvalue(), "Ubuntu private authority cleanup refused\n")
        self.assertEqual(primary.__notes__, ["Ubuntu private authority cleanup refused"])

    def test_a_cancellation_while_reporting_the_cleanup_is_not_swallowed(self):
        for cancellation in (KeyboardInterrupt(), SystemExit(5)):

            def write(text, error=cancellation):
                raise error

            _primary, error = self.refused_after_install(SimpleNamespace(write=write))
            self.assertIs(error, cancellation)


class Layout(unittest.TestCase):
    def test_the_note_is_the_listing_then_the_sorted_directory(self):
        with base.temporary_directory() as folder:
            directory = folder / "d"
            directory.mkdir()
            (directory / "b").mkdir()
            (directory / "a").write_bytes(b"12")
            listing = folder / "l"
            note = owner.apt_source_layout(directory, listing)
            size = (directory / "b").stat().st_size
            self.assertEqual(
                note,
                f"APT source layout: {listing}: absent; {directory / 'a'}: regular, 2 bytes; "
                f"{directory / 'b'}: other, {size} bytes",
            )
            self.assertEqual(
                owner.apt_source_layout(folder / "none", listing),
                f"APT source layout: {listing}: absent",
            )


class Entry(unittest.TestCase):
    def test_only_a_root_linux_process_reaches_the_origins(self):
        for platform, uid in (("darwin", 0), ("linux", 1000)):
            with (
                self.subTest(platform=platform, uid=uid),
                patch.object(owner.sys, "platform", platform),
                patch.object(owner.os, "geteuid", return_value=uid),
                patch.object(owner, "read_owned_origin", side_effect=AssertionError("read")),
            ):
                with self.assertRaisesRegex(
                    RuntimeError, "^Ubuntu CI acquisition requires its privileged Linux owner$"
                ):
                    owner.main(["x"])

    def test_a_refused_source_carries_the_layout_note(self):
        refusal = ValueError("refused")
        with (
            patch.object(owner.sys, "platform", "linux"),
            patch.object(owner.os, "geteuid", return_value=0),
            patch.object(owner, "read_owned_origin", side_effect=refusal),
            patch.object(owner, "apt_source_layout", return_value="layout"),
        ):
            with self.assertRaises(ValueError) as caught:
                owner.main(["x"])
        self.assertIs(caught.exception, refusal)
        self.assertEqual(refusal.__notes__, ["layout"])

    def test_an_existing_cache_is_handed_to_the_acquisition(self):
        with (
            base.temporary_directory() as folder,
            patch.object(owner.sys, "platform", "linux"),
            patch.object(owner.os, "geteuid", return_value=0),
            patch.object(owner, "DEB_CACHE", folder),
            patch.object(owner, "read_owned_origin", return_value=VALID),
            patch.object(owner, "read_pinned_keyring", return_value=CANONICAL),
            patch.object(owner, "acquire") as acquire,
        ):
            owner.main(["x"])
        acquire.assert_called_once_with(
            VALID, ["x"], keyring=CANONICAL, mirrors=None, deb_cache=folder
        )

    def test_the_callers_shorter_try_is_for_the_archives_alone(self):
        # 2026-12-30: the first try took ten of the fifteen minutes of its job.
        with (
            base.temporary_directory() as folder,
            patch.object(owner.sys, "platform", "linux"),
            patch.object(owner.os, "geteuid", return_value=0),
            patch.object(owner, "DEB_CACHE", folder / "none"),
            patch.object(owner, "read_owned_origin", return_value=VALID),
            patch.object(owner, "read_pinned_keyring", return_value=CANONICAL),
            patch.object(owner, "acquire") as acquire,
        ):
            owner.main(["--download-attempt-seconds=150", "-y", "x"])
        acquire.assert_called_once_with(
            VALID, ["-y", "x"], keyring=CANONICAL, mirrors=None, attempt_seconds=150
        )
        tries = []

        def execute(argv, *, check, timeout):
            tries.append((argv[-1] == "update", "--download-only" in argv, timeout))
            if "--download-only" in argv and len(tries) < 4:
                raise subprocess.TimeoutExpired(argv, timeout)

        ports.acquire_as_root(
            VALID, ["x"], execute, keyring=CANONICAL, sleep=lambda _: None, attempt_seconds=150
        )
        self.assertEqual(
            tries,
            [
                (True, False, owner.APT_DOWNLOAD_ATTEMPT_TIMEOUTS_SECONDS[0]),
                (False, True, 150),
                (False, True, 150),
                (False, True, 150),
                (False, False, owner.APT_COMMAND_TIMEOUT_SECONDS),
            ],
        )

    def test_without_an_alarm_the_action_result_is_returned(self):
        self.assertEqual(owner.within_deadline([], lambda rest: ("ran", rest)), ("ran", []))
        self.assertEqual(
            owner.within_deadline(["--deadline-seconds=9", "a"], lambda rest: rest), ["a"]
        )

    def test_the_previous_alarm_handler_and_a_disarmed_alarm_are_restored(self):
        def handler(_signal, _frame):
            pass

        previous = signal.signal(signal.SIGALRM, handler)
        try:
            owner.within_deadline(["--deadline-seconds=9", "a"], lambda rest: None)
            self.assertIs(signal.getsignal(signal.SIGALRM), handler)
            self.assertEqual(signal.alarm(0), 0)
        finally:
            signal.signal(signal.SIGALRM, previous)


class Script(unittest.TestCase):
    """The __main__ handlers, with the first system call of main() as the fault."""

    def run_script(self, fault, *arguments):
        launch = (
            "import os, runpy, subprocess, sys, time\n"
            "def fault(): " + fault + "\n"
            "os.geteuid = fault\n"
            "script = sys.argv[1]\n"
            "sys.argv = sys.argv[1:]\n"
            "runpy.run_path(script, run_name='__main__')\n"
        )
        return subprocess.run(
            [sys.executable, "-c", launch, str(Path(owner.__file__)), *arguments],
            capture_output=True,
            text=True,
            check=False,
            timeout=180,
        )

    def test_main_runs_and_its_refusal_fails_the_script(self):
        result = self.run_script("return 1000")
        self.assertEqual(result.returncode, 1)
        self.assertIn("requires its privileged Linux owner", result.stderr)

    def test_an_apt_status_is_the_exit_status_and_never_zero(self):
        for status, expected in ((7, 7), (0, 1)):
            result = self.run_script(f"raise subprocess.CalledProcessError({status}, 'apt')")
            self.assertEqual((result.returncode, result.stderr), (expected, ""))

    def test_a_timeout_and_a_deadline_are_one_line_and_status_one(self):
        result = self.run_script("raise subprocess.TimeoutExpired('apt', 12)")
        self.assertEqual(
            (result.returncode, result.stderr),
            (1, "APT command exceeded 12 s and was stopped\n"),
        )
        result = self.run_script("time.sleep(20)", "--deadline-seconds=1", "x")
        self.assertEqual(
            (result.returncode, result.stderr),
            (1, "Ubuntu archives not ready in 1 s; the fetched ones are kept\n"),
        )


if __name__ == "__main__":
    unittest.main()

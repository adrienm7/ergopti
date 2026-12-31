"""Custody and output rules of the fixed CLI source generator."""

import contextlib
import hashlib
import importlib.util
import io
import os
import runpy
import shutil
import signal
import stat
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))
from mutation_support import CORE_SDK, HERE, ROOT

CORE = HERE / "core_sdk"
TOOL = CORE / "generate_installed_cli_source.py"
SPEC = importlib.util.spec_from_file_location("installed_cli_source", TOOL)
GEN = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(GEN)

INPUT = CORE / "inputs/hs274-installed-cli.source.hpp"
HEADER = f"{CORE_SDK}/source/src/share/hs274-installed-intent.hpp"
CLI = f"{CORE_SDK}/source/src/share/hs274-installed-cli.hpp"
DESCRIPTOR = f"{CORE_SDK}/installed_cli_source.json"
COMMITTED = {name: (ROOT / name).read_bytes() for name in (HEADER, CLI, DESCRIPTOR)}


class Base(unittest.TestCase):
    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.root = Path(owner.name).resolve()
        self.output = self.root / "out"
        self.output.mkdir(mode=0o700)
        self.input = self.root / "input.hpp"
        shutil.copyfile(INPUT, self.input)
        os.chmod(self.input, 0o644)
        owners = mock.patch.object(GEN, "OWNERS", [])
        owners.start()
        self.addCleanup(owners.stop)

    def refused(self, reason, call, *arguments):
        with self.assertRaises(GEN.Refused) as caught:
            call(*arguments)
        self.assertEqual(str(caught.exception), reason)


class Outputs(Base):
    def test_committed_files_are_the_exact_projection(self):
        files = GEN.outputs(INPUT.read_bytes())
        self.assertEqual(files, COMMITTED)
        self.assertEqual(GEN.HEADER_PATH, HEADER)
        self.assertEqual(GEN.CLI_PATH, CLI)
        self.assertEqual(GEN.DESCRIPTOR_PATH, DESCRIPTOR)

    def test_other_sources_are_refused(self):
        data = INPUT.read_bytes()
        for value in (data[:-1], data + b" ", b"x" + data[1:]):
            self.refused("source commitment", GEN.outputs, value)

    def test_the_actor_marker_is_unique(self):
        data = INPUT.read_bytes()
        marker = b"class intent_channel final {"
        for body in (data.replace(marker, b""), data + marker):
            with mock.patch.multiple(
                GEN, SOURCE_BYTES=len(body), SOURCE_SHA=hashlib.sha256(body).hexdigest()
            ):
                self.refused("original actor marker", GEN.outputs, body)


class Read(Base):
    def test_reads_exact_owned_bytes_and_identity(self):
        data, identity = GEN.read_source(self.input)
        fact = self.input.lstat()
        self.assertEqual(data, INPUT.read_bytes())
        self.assertEqual(identity, GEN.identity(fact))
        self.assertEqual(
            identity,
            (
                fact.st_dev,
                fact.st_ino,
                fact.st_uid,
                fact.st_gid,
                fact.st_mode,
                fact.st_nlink,
                fact.st_size,
                fact.st_mtime_ns,
                fact.st_ctime_ns,
            ),
        )
        (owner,) = GEN.OWNERS
        self.assertEqual(
            (
                owner["opened"],
                owner["closed"],
                owner["close_attempted"],
                owner["debt"],
                owner["fd"],
            ),
            (True, True, True, False, None),
        )
        self.assertEqual(owner["path"], str(self.input))

    def test_redirections(self):
        link = self.root / "link.hpp"
        link.symlink_to(self.input)
        (self.root / "d").mkdir()
        for path in (link, self.root / "d/../input.hpp"):
            self.refused("fixed source redirects", GEN.read_source, path)
        self.refused("fixed source redirects", GEN.read_source, Path("input.hpp"))

    def test_shape(self):
        os.chmod(self.input, 0o600)
        self.refused("fixed source shape", GEN.read_source, self.input)
        os.chmod(self.input, 0o644)
        os.link(self.input, self.root / "alias")
        self.refused("fixed source shape", GEN.read_source, self.input)
        (self.root / "alias").unlink()
        with mock.patch.object(GEN.os, "getuid", return_value=os.getuid() + 1):
            self.refused("fixed source shape", GEN.read_source, self.input)
        self.input.write_bytes(INPUT.read_bytes() + b"x")
        self.refused("fixed source shape", GEN.read_source, self.input)
        self.input.unlink()
        self.input.mkdir(mode=0o644)
        self.refused("fixed source shape", GEN.read_source, self.input)

    def test_bytes_and_races(self):
        self.input.write_bytes(b"x" * GEN.SOURCE_BYTES)
        self.refused("fixed source bytes", GEN.read_source, self.input)
        shutil.copyfile(INPUT, self.input)
        real = os.fstat
        for failing, reason in ((1, "opened source changed"), (2, "fixed source changed")):
            count = []

            def fstat(descriptor):
                count.append(1)
                fact = real(descriptor)
                if len(count) == failing:
                    return SimpleNamespace(**{n: getattr(fact, n) + 1 for n in FIELDS})
                return fact

            with mock.patch.object(GEN.os, "fstat", fstat):
                self.refused(reason, GEN.read_source, self.input)
        real_read = os.read

        def touch_after_read(descriptor, size):
            data = real_read(descriptor, size)
            os.utime(self.input, ns=(1, 1))
            return data

        with mock.patch.object(GEN.os, "read", touch_after_read):
            self.refused("fixed source changed", GEN.read_source, self.input)
        self.assertTrue(all(owner["closed"] for owner in GEN.OWNERS))

    def test_close_refusal_is_retained_and_reported(self):
        real = os.close

        def close(descriptor):
            real(descriptor)
            raise OSError("close")

        with mock.patch.object(GEN.os, "close", close):
            with self.assertRaisesRegex(OSError, "^close$"):
                GEN.read_source(self.input)
        owner = GEN.OWNERS[0]
        self.assertEqual((owner["debt"], owner["closed"], owner["fd"]), (True, False, None))
        self.input.write_bytes(b"x" * GEN.SOURCE_BYTES)
        with mock.patch.object(GEN.os, "close", close):
            self.refused(
                "original source error plus checked close refusal", GEN.read_source, self.input
            )
        self.refused("retained original descriptor debt", GEN.generate, self.output)


FIELDS = (
    "st_dev",
    "st_ino",
    "st_uid",
    "st_gid",
    "st_mode",
    "st_nlink",
    "st_size",
    "st_mtime_ns",
    "st_ctime_ns",
)


class Owners(Base):
    def test_close_once(self):
        with mock.patch.object(GEN.os, "close") as close:
            GEN.close_once({"opened": False, "close_attempted": False, "fd": 5})
            GEN.close_once({"opened": True, "close_attempted": True, "fd": 5})
        close.assert_not_called()

    def test_open_failures(self):
        with self.assertRaises(FileNotFoundError):
            GEN.fd_owner(self.root / "absent", os.O_RDONLY)
        self.assertFalse(GEN.OWNERS[0]["debt"])
        with mock.patch.object(GEN.os, "open", side_effect=KeyboardInterrupt):
            with self.assertRaises(KeyboardInterrupt):
                GEN.fd_owner(self.input, os.O_RDONLY)
        self.assertEqual((GEN.OWNERS[1]["debt"], GEN.OWNERS[1]["opened"]), (True, False))

    def test_signals_are_deferred_and_restored(self):
        before = signal.pthread_sigmask(signal.SIG_BLOCK, set())
        with GEN.Deferral() as deferral:
            inside = signal.pthread_sigmask(signal.SIG_BLOCK, set())
            self.assertFalse(deferral.restored)
        self.assertEqual(inside - before, {signal.SIGINT, signal.SIGTERM, signal.SIGALRM} - before)
        self.assertEqual(signal.pthread_sigmask(signal.SIG_BLOCK, set()), before)
        self.assertTrue(deferral.restored)

    def test_mask_restoration_refusal(self):
        real = signal.pthread_sigmask

        def mask(how, signals):
            if how == signal.SIG_SETMASK:
                real(how, signals)
                raise OSError("mask")
            return real(how, signals)

        with mock.patch.object(GEN.signal, "pthread_sigmask", mask):
            with self.assertRaisesRegex(OSError, "^mask$"), GEN.Deferral():
                pass
            with (
                self.assertRaisesRegex(
                    GEN.Refused, "^original error plus mask restoration refusal$"
                ),
                GEN.Deferral(),
            ):
                raise ValueError("first")


class Generate(Base):
    """generate() reads the input beside itself: point it at a private 0644 copy."""

    def setUp(self):
        super().setUp()
        inputs = self.root / "inputs"
        inputs.mkdir()
        self.source = inputs / "hs274-installed-cli.source.hpp"
        shutil.copyfile(INPUT, self.source)
        os.chmod(self.source, 0o644)
        shutil.copyfile(TOOL, self.root / TOOL.name)
        located = mock.patch.object(GEN, "__file__", str(self.root / TOOL.name))
        located.start()
        self.addCleanup(located.stop)

    def test_writes_the_three_files_with_fixed_modes(self):
        files = GEN.generate(str(self.output))
        self.assertEqual(files, COMMITTED)
        found = {
            p.relative_to(self.output).as_posix(): p for p in self.output.rglob("*") if p.is_file()
        }
        self.assertEqual(set(found), set(COMMITTED))
        for name, path in found.items():
            self.assertEqual(path.read_bytes(), COMMITTED[name])
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o644)
        self.assertEqual(stat.S_IMODE(found[HEADER].parent.stat().st_mode), 0o700)
        self.assertEqual(len(GEN.OWNERS), 5)
        self.assertTrue(all(owner["closed"] for owner in GEN.OWNERS))

    def test_output_custody(self):
        link = self.root / "link"
        link.symlink_to(self.output)
        self.refused("owned output redirects", GEN.generate, link)
        self.refused("owned output redirects", GEN.generate, "out")
        reason = "empty owned output required"
        os.chmod(self.output, 0o755)
        self.refused(reason, GEN.generate, self.output)
        os.chmod(self.output, 0o700)
        (self.output / "x").write_text("x")
        self.refused(reason, GEN.generate, self.output)
        (self.output / "x").unlink()
        with mock.patch.object(GEN, "read_source", return_value=(INPUT.read_bytes(), ())):
            with mock.patch.object(GEN.os, "getuid", return_value=os.getuid() + 1):
                self.refused(reason, GEN.generate, self.output)
        plain = self.root / "plain"
        plain.write_text("")
        os.chmod(plain, 0o700)
        self.refused(reason, GEN.generate, plain)

    def patched(self, name, replacement, reason):
        with mock.patch.object(GEN.os, name, replacement):
            self.refused(reason, GEN.generate, self.output)

    def test_short_writes_complete_and_stalled_writes_refuse(self):
        real = os.write
        with mock.patch.object(GEN.os, "write", lambda fd, data: real(fd, data[:100])):
            GEN.generate(self.output)
        self.assertEqual((self.output / CLI).read_bytes(), COMMITTED[CLI])
        shutil.rmtree(self.output)
        self.output.mkdir(mode=0o700)
        self.patched("write", lambda fd, data: 0, "incomplete output write")

    def test_leaf_shape_and_identity(self):
        real = os.fstat
        for call, field, reason in (
            (4, "st_nlink", "output descriptor shape"),
            (4, "st_uid", "output descriptor shape"),
            (5, "st_size", "exact original output leaf changed"),
            (5, "st_ino", "exact original output leaf changed"),
            (3, "st_ino", "original output directory changed"),
        ):
            count = []

            def fstat(descriptor):
                count.append(1)
                fact = real(descriptor)
                if len(count) == call:
                    values = {n: getattr(fact, n) for n in FIELDS}
                    values[field] += 1
                    return SimpleNamespace(**values)
                return fact

            with self.subTest(call=call, field=field):
                shutil.rmtree(self.output)
                self.output.mkdir(mode=0o700)
                self.patched("fstat", fstat, reason)

    def test_late_replacements(self):
        real = os.fsync
        data = INPUT.read_bytes()
        with mock.patch.object(GEN, "read_source", return_value=(data, ("stale",))):
            self.refused("fixed source replaced after generation", GEN.generate, self.output)
        self.assertEqual(self.source.read_bytes(), data)
        shutil.rmtree(self.output)
        self.output.mkdir(mode=0o700)

        def intrude(descriptor):
            real(descriptor)
            (self.output / "extra").write_text("x")

        self.patched("fsync", intrude, "output roster changed")
        shutil.rmtree(self.output)
        self.output.mkdir(mode=0o700)
        real_close = os.close
        count = []

        def replace(descriptor):
            real_close(descriptor)
            count.append(1)
            # The source, then the three leaves: swap the folder after the last.
            if len(count) == 4:
                self.output.rename(self.root / "moved")
                shutil.copytree(self.root / "moved", self.output)

        self.patched("close", replace, "output directory replaced")

    def test_close_refusals(self):
        real = os.close
        for failing, body_fails, reason in (
            (2, True, "original output error plus close refusal"),
            (5, False, None),
            (5, True, None),
        ):
            shutil.rmtree(self.output)
            self.output.mkdir(mode=0o700)
            GEN.OWNERS.clear()
            count = []

            def close(descriptor):
                real(descriptor)
                count.append(1)
                if len(count) == failing:
                    raise OSError("close")

            with mock.patch.object(GEN.os, "close", close):
                if reason:
                    with mock.patch.object(GEN.os, "write", lambda fd, data: 0):
                        self.refused(reason, GEN.generate, self.output)
                elif failing == 5 and not body_fails:
                    # The last close is the output directory's.
                    with self.assertRaisesRegex(OSError, "^close$"):
                        GEN.generate(self.output)
        for owner_close, write, expected in (
            (1, None, "close"),
            (3, 0, "original generation error plus directory close refusal"),
        ):
            shutil.rmtree(self.output)
            self.output.mkdir(mode=0o700)
            GEN.OWNERS.clear()
            count = []

            def close(descriptor):
                real(descriptor)
                count.append(1)
                # source, first leaf, then the directory
                if len(count) == (2 if owner_close == 1 else 3):
                    raise OSError("close")

            with mock.patch.object(GEN.os, "close", close):
                if write is None:
                    with self.assertRaisesRegex(OSError, "^close$"):
                        GEN.generate(self.output)
                else:
                    with mock.patch.object(GEN.os, "write", lambda fd, data: 0):
                        self.refused(expected, GEN.generate, self.output)

    def test_the_consumer_must_invert_to_the_source(self):
        include = b'#include "hs274-installed-intent.hpp"'
        body = include + INPUT.read_bytes()
        with mock.patch.multiple(
            GEN, SOURCE_BYTES=len(body), SOURCE_SHA=hashlib.sha256(body).hexdigest()
        ):
            self.refused("whole original consumer inverse", GEN.outputs, body)

    def test_descriptors_are_opened_without_following_links(self):
        real = os.open
        opened = {}

        def record(path, flags, *mode):
            opened[Path(path).name] = flags
            return real(path, flags, *mode)

        with mock.patch.object(GEN.os, "open", record):
            GEN.generate(self.output)
        read = os.O_RDONLY | os.O_NOFOLLOW
        self.assertEqual(opened[self.source.name], read | os.O_NONBLOCK)
        self.assertEqual(opened[self.output.name], read | os.O_DIRECTORY)

    def test_no_leaf_leaves_the_output(self):
        elsewhere = self.root / "elsewhere"
        elsewhere.mkdir()
        with mock.patch.object(GEN, "outputs", lambda data: {str(elsewhere / "f"): b"x"}):
            self.refused("output parent redirects", GEN.generate, self.output)
        self.assertEqual(list(elsewhere.iterdir()), [])

    def test_unclosed_owner_is_refused(self):
        GEN.OWNERS.append({"debt": False, "opened": True, "closed": False})
        self.refused("original descriptor close incomplete", GEN.generate, self.output)

    def test_command(self):
        tool = self.root / TOOL.name
        with mock.patch.object(sys, "argv", [str(tool), "--output", str(self.output)]):
            runpy.run_path(str(tool), run_name="__main__")
        self.assertEqual((self.output / HEADER).read_bytes(), COMMITTED[HEADER])
        for arguments, code, message in (
            (["--output", str(self.output)], 1, "SDK CLI source generation refused: Refused\n"),
            ([], 2, None),
        ):
            error = io.StringIO()
            with (
                mock.patch.object(sys, "argv", [str(tool), *arguments]),
                contextlib.redirect_stderr(error),
                self.assertRaises(SystemExit) as stop,
            ):
                runpy.run_path(str(tool), run_name="__main__")
            self.assertEqual(stop.exception.code, code)
            if message:
                self.assertEqual(error.getvalue(), message)


if __name__ == "__main__":
    unittest.main()

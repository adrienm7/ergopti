# tools/diagnostics/apple_shortcuts_probe/chosen_id_backend_capture_mutation_test.py
"""Ownership loading, executable identity and pipe capture controls on fake processes."""

import os
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import chosen_id_backend as subject
from chosen_id_backend_mutation_test import TOOL, Refusals
from test_chosen_id_backend import ROOT, Model


class Construction(Refusals):
    def build(self, platform, version, native=None):
        loaded = []
        owner = SimpleNamespace(NativeProcessGroups=lambda: "created")
        spec = SimpleNamespace(loader=SimpleNamespace(exec_module=loaded.append))

        def locate(name, path):
            loaded.append(path)
            return spec

        with (
            patch.object(subject.sys, "platform", platform),
            patch.object(subject.sys, "version_info", version),
            patch.object(subject.importlib.util, "spec_from_file_location", locate),
            patch.object(subject.importlib.util, "module_from_spec", return_value=owner),
        ):
            return subject.NativeShortcuts(ROOT, native=native), loaded, owner

    def test_native_owner_is_loaded_only_on_an_eligible_darwin(self):
        for platform, version in (("linux", (3, 13)), ("darwin", (3, 12))):
            with self.subTest(platform=platform, version=version):
                self.refused("native_unavailable", self.build, platform, version)
        backend, loaded, owner = self.build("darwin", (3, 13))
        owner_source = (
            Path(__file__).resolve().parents[1] / "macos/processes/macos_owned_process.py"
        )
        self.assertEqual(loaded, [owner_source, owner])
        self.assertIs(backend.ownership, owner)
        self.assertEqual(backend.native, "created")
        self.assertEqual(self.build("darwin", (3, 13), native="given")[0].native, "given")

    def test_initial_state(self):
        backend = Model()
        self.assertEqual(
            (backend.pending, backend.receipts, backend.generation, backend.nonce),
            ([], [], 0, 0),
        )
        self.assertEqual(backend.choices, {})
        self.assertEqual(subject.LIMIT, 65536)

    def test_default_refusal_reason(self):
        self.refused("native_refused", subject.require, 1)


class Identity(Refusals):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        self.tool = self.root / "tool"
        self.tool.write_bytes(b"x")
        self.tool.chmod(0o700)
        self.backend = subject.NativeShortcuts(ROOT, ownership=object(), native=object())

    def test_exact_metadata_of_a_regular_executable(self):
        info = os.lstat(self.tool)
        self.assertEqual(
            self.backend.identity(str(self.tool)),
            (
                info.st_dev,
                info.st_ino,
                info.st_uid,
                info.st_gid,
                info.st_mode,
                info.st_size,
                info.st_mtime_ns,
                info.st_ctime_ns,
            ),
        )

    def test_each_identity_clause(self):
        plain = self.root / "plain"
        plain.write_bytes(b"x")
        plain.chmod(0o600)
        directory = self.root / "directory"
        directory.mkdir(mode=0o700)
        (self.root / "alias").symlink_to(self.root)
        for path in (plain, directory, self.root / "alias" / "tool"):
            with self.subTest(path=path.name):
                self.refused("identity_refused", self.backend.identity, str(path))
        for bit in (0o100, 0o010, 0o001):
            self.tool.chmod(0o600 | bit)
            self.backend.identity(str(self.tool))

    def test_default_route_is_the_public_tool(self):
        seen = []
        info = os.lstat(self.tool)
        with (
            patch.object(subject.os, "lstat", lambda path: seen.append(path) or info),
            patch.object(subject.os.path, "realpath", lambda path: path),
        ):
            self.backend.identity()
        self.assertEqual(seen, [TOOL])


class PipeGroup:
    """Real pipes standing in for a child, with a scripted exit and settlement."""

    def __init__(self, out=b"", err=b"", exits=(0,), settles=(True,), returncode=0, hold=False):
        streams = []
        self.writers = []
        for data in (out, err):
            reader, writer = os.pipe()
            os.write(writer, data)
            if hold:
                self.writers.append(writer)
            else:
                os.close(writer)
            streams.append(os.fdopen(reader, "rb", buffering=0))
        self.process = SimpleNamespace(stdout=streams[0], stderr=streams[1], returncode=returncode)
        self.exits, self.settles = list(exits), list(settles)
        self.observed, self.blocking, self.settled = 0, [], 0

    def observe_exit(self):
        self.observed += 1
        self.blocking = [
            os.get_blocking(stream.fileno())
            for stream in (self.process.stdout, self.process.stderr)
            if not stream.closed
        ]
        return self.exits.pop(0) if len(self.exits) > 1 else self.exits[0]

    def settle(self):
        self.settled += 1
        return self.settles.pop(0) if len(self.settles) > 1 else self.settles[0]

    def receipt(self):
        return {"settlements": self.settled}

    def release(self):
        for writer in self.writers:
            os.close(writer)
        self.process.stdout.close()
        self.process.stderr.close()


class Capture(Refusals):
    def backend(self, group):
        self.addCleanup(group.release)

        def acquire(arguments, native, register, **options):
            register(group)
            return group

        owner = SimpleNamespace(acquire_owned=acquire)
        return subject.NativeShortcuts(ROOT, ownership=owner, native=object())

    def test_output_is_drained_after_exit_in_fixed_pieces(self):
        group = PipeGroup(out=b"a" * 10000)
        backend = self.backend(group)
        sizes, intervals = [], []
        real_read = os.read
        real_selector = subject.selectors.DefaultSelector
        selector = real_selector()
        select, close = selector.select, selector.close
        closed = []
        selector.select = lambda timeout: intervals.append(timeout) or select(timeout)
        selector.close = lambda: closed.append(True) or close()
        with (
            patch.object(subject.os, "read", lambda fd, n: sizes.append(n) or real_read(fd, n)),
            patch.object(subject.selectors, "DefaultSelector", lambda: selector),
        ):
            self.assertEqual(backend.capture(["x"]), b"a" * 10000)
        self.assertEqual(set(sizes), {4096})
        self.assertEqual(set(intervals), {0.02})
        self.assertEqual(closed, [True])
        self.assertEqual(backend.receipts, [{"settlements": 1}])
        self.assertTrue(group.process.stdout.closed and group.process.stderr.closed)

    def test_closed_pipes_do_not_end_the_call_before_the_exit(self):
        group = PipeGroup(exits=(None, None, None, None, 0))
        backend = self.backend(group)
        self.assertEqual(backend.capture(["x"]), b"")
        self.assertEqual(group.observed, 5)
        self.assertEqual(group.blocking, [False, False])

    def test_output_limit_is_inclusive(self):
        self.assertEqual(self.backend(PipeGroup(out=b"abcd")).capture(["x"], limit=4), b"abcd")
        backend = self.backend(PipeGroup(out=b"a" * 5000))
        self.refused("reply_limit", lambda: backend.capture(["x"], limit=4999))

    def test_default_deadline_is_twenty_seconds_and_exclusive(self):
        for moment, refused in ((19.9, False), (20.0, True)):
            with self.subTest(moment=moment):
                backend = self.backend(PipeGroup())
                clock = iter([0.0] + [moment] * 20)
                with patch.object(subject.time, "monotonic", lambda: next(clock)):
                    if refused:
                        self.refused("query_timeout", backend.capture, ["x"])
                    else:
                        self.assertEqual(backend.capture(["x"]), b"")

    def test_refused_settlement_is_retained_for_a_later_retry(self):
        group = PipeGroup(settles=(False, False, True))
        backend = self.backend(group)
        self.refused("cleanup_pending", backend.capture, ["x"])
        self.assertEqual(backend.pending, [group])
        self.assertEqual(backend.receipts, [])
        self.refused("cleanup_pending", backend.capture, ["x"])
        self.assertEqual(group.settled, 2)
        self.assertFalse(backend.cancel()["local_retired"] is False)
        self.assertEqual(backend.receipts, [{"settlements": 3}])
        self.assertEqual(backend.pending, [])

    def test_stderr_or_failure_status_refuses(self):
        for group in (PipeGroup(err=b"x"), PipeGroup(returncode=1)):
            backend = self.backend(group)
            self.refused("execution_refused", backend.capture, ["x"])


if __name__ == "__main__":
    unittest.main()

# tools/diagnostics/program_actions/signed_query_residue_mutation_test.py
"""Failures during acquisition and waiting, decoder admission and late interrupts."""

import sys
import hashlib
import json
import os
import signal
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (the generated projection)

import run_signed_query_probe as subject
import signed_query_command_mutation_test as command
import signed_query_custody_mutation_test as custody


class Protocol(unittest.TestCase):
    def test_a_new_observer_has_observed_nothing(self):
        protocol = subject.QueryProtocol()
        self.assertEqual(
            (protocol.status, protocol.payload, protocol.receipt, protocol.held),
            (None, None, False, False),
        )
        self.assertIsNone(subject.SignedQuery("h", None, None).protocol)

    def test_repeated_or_late_markers_are_protocol_refusals(self):
        for raw in (b"Q1 HELD\nQ1 HELD\n", b"Q1 HELD\nQ1 REFUSED 1\n"):
            with self.assertRaisesRegex(subject.Refused, "^invalid_protocol$"):
                subject.QueryProtocol().feed(raw)

    def test_a_repeated_key_in_an_otherwise_valid_reply_is_refused(self):
        raw = json.dumps(custody.packet()).replace('"version": 1', '"version": 1, "version": 1')
        protocol = subject.QueryProtocol()
        protocol.feed(custody.transcript(raw.encode()))
        with self.assertRaisesRegex(subject.Refused, "^invalid_reply$"):
            protocol.decode("discover", 7)

    def test_any_execute_bit_identifies_an_executable(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary).resolve() / "h"
            path.write_bytes(b"x")
            path.chmod(0o601)
            self.assertEqual(subject.identity(path)[5], 1)


class Waiting(unittest.TestCase):
    """The controlled supervisor of the custody controls, without rerunning those."""

    setUp = custody.Custody.setUp
    popen = custody.Custody.popen
    owner = custody.Custody.owner
    query = custody.Custody.query

    def test_a_launch_failure_is_reported_unchanged(self):
        backend = self.owner()
        with mock.patch.object(subject.subprocess, "Popen", side_effect=OSError("launch")):
            with self.assertRaisesRegex(OSError, "launch"):
                backend.query("discover", 7)
        self.assertIsNone(backend.group)

    def test_native_error_output_closes_control_so_the_supervisor_can_leave(self):
        self.out, self.err = b"Q1 RETIRED 15\n", b"private"
        real = self.owner

        def owner():
            backend = real()
            group = backend.ownership.OwnedProcessGroup
            observe = group.observe_exit

            def observe_after_eof(instance):
                ended = getattr(instance.process.stdin, "ended", 0)
                return observe(instance) if ended else None

            group.observe_exit = observe_after_eof
            return backend

        self.owner = owner
        clock = iter(float(n) for n in range(0, 200, 5))
        with mock.patch.object(subject.time, "monotonic", lambda: next(clock)):
            with self.assertRaisesRegex(subject.Refused, "^native_stderr$"):
                self.query("discover", 7)

    def test_the_streams_never_block_and_no_descriptor_is_left(self):
        self.out = custody.transcript()
        blocking = []
        real = self.owner

        def owner():
            backend = real()
            group = backend.ownership.OwnedProcessGroup
            observe = group.observe_exit

            def watch(instance):
                for stream in (instance.process.stdout, instance.process.stderr):
                    if not stream.closed:
                        blocking.append(os.get_blocking(stream.fileno()))
                return observe(instance)

            group.observe_exit = watch
            return backend

        self.owner = owner
        before = set(os.listdir("/proc/self/fd"))
        self.query("discover", 7)
        self.assertEqual(set(os.listdir("/proc/self/fd")), before)
        self.assertEqual(set(blocking), {False})


class Decoder(unittest.TestCase):
    RELATIVE = rel("tools", "diagnostics/program_actions/permission_observation.py")

    def load(self, source):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary).resolve()
            path = root / self.RELATIVE
            path.parent.mkdir(parents=True)
            path.write_bytes(source)
            hashes = {self.RELATIVE: hashlib.sha256(source).hexdigest()}
            with mock.patch.object(subject.subprocess, "check_output", return_value=source):
                return path, subject.load_permission_query(root, "a" * 40, hashes)

    def test_the_decoder_runs_as_its_own_file(self):
        source = (
            b"from run_signed_query_probe import SignedQuery\n"
            b"class PermissionQuery(SignedQuery):\n    origin = __file__\n"
        )
        path, loaded = self.load(source)
        self.assertEqual(loaded.origin, str(path))

    def test_a_query_outside_the_custody_owner_is_refused(self):
        with self.assertRaisesRegex(subject.Refused, "^source_refused$"):
            self.load(b"class PermissionQuery:\n    pass\n")


class Late(unittest.TestCase):
    """The command controls' controlled tree, without rerunning those."""

    setUp = command.Command.setUp
    receipt = command.Command.receipt
    hashes = command.Command.hashes
    hook = command.Command.hook
    git = command.Command.git
    codesign = command.Command.codesign
    main = command.Command.main

    def test_an_interrupt_during_verification_acquires_nothing(self):
        self.hooks["codesign"] = lambda backend: signal.getsignal(signal.SIGTERM)(15, None)
        self.assertEqual(self.main(), 1)
        self.assertEqual(self.result["reason"], "interrupted")
        self.assertEqual(self.backends, [])

    def test_a_process_exit_still_records_an_unavailable_observation(self):
        def stop(backend):
            raise KeyboardInterrupt

        self.hooks["discover"] = stop
        with self.assertRaises(KeyboardInterrupt):
            self.main()
        result = json.loads((self.output / "observation.json").read_text())
        self.assertEqual((result["result"], result["reason"]), ("REFUSED", "native_unavailable"))

    def test_a_source_that_differs_during_the_diagnostic_is_named(self):
        path = self.root / command.NATIVE
        original = path.read_bytes()
        self.hooks["observe"] = lambda backend: path.write_bytes(b"new")
        real = command.Backend.cancel

        def cancel(backend):
            path.write_bytes(original)
            real(backend)

        with mock.patch.object(command.Backend, "cancel", cancel):
            self.assertEqual(self.main(), 1)
        self.assertEqual(self.result["reason"], "source_refused")

    def test_only_the_row_of_the_chosen_fixture_is_revalidated(self):
        self.rows = [{"id": "other"}, {"id": command.ID}]
        self.assertEqual(self.main("--fixture-id", command.ID), 2)
        self.assertIs(self.result["chosen_id_revalidated"], True)


if __name__ == "__main__":
    unittest.main()

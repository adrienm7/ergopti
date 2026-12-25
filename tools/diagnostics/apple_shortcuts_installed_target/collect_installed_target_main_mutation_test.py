# tools/diagnostics/apple_shortcuts_installed_target/collect_installed_target_main_mutation_test.py
"""Drive the collector entry with fake native owners and a real temporary bundle."""

from contextlib import ExitStack, redirect_stderr
import hashlib
import io
import json
from pathlib import Path
import plistlib
import signal
import subprocess
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import collect_installed_target as subject

SCRIPT = Path(subject.__file__).resolve()
DICTIONARY = b"<dictionary/>\n"


class Interrupted(Exception):
    """Stand in for the original owner's cancellation."""


class ProbeRefused(Exception):
    """Stand in for the capture owner's observation refusal."""

    kind = "capture_kind"


class CollectorEntry(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.output = self.root / "output"
        self.binary = self.root / "resolver"
        self.binary.write_bytes(b"binary")
        self.binary.chmod(0o700)
        bundle = self.root / "Owned.app"
        (bundle / "Contents" / "Resources").mkdir(parents=True)
        self.info = plistlib.dumps(
            {
                "CFBundleIdentifier": "com.apple.shortcuts.events",
                "OSAScriptingDefinition": "Owned.sdef",
            }
        )
        (bundle / "Contents" / "Info.plist").write_bytes(self.info)
        (bundle / "Contents" / "Resources" / "Owned.sdef").write_bytes(DICTIONARY)
        self.resolution = json.dumps(
            {
                "version": 1,
                "status": "resolved",
                "target": "com.apple.shortcuts.events",
                "urls": [str(bundle)],
            }
        ).encode()
        self.owner_key, self.probe_key = subject.DEPENDENCIES
        self.pins = {}
        for key in subject.DEPENDENCIES:
            source = self.root / key
            source.parent.mkdir(parents=True, exist_ok=True)
            source.write_bytes(key.encode())
            self.pins[key] = hashlib.sha256(key.encode()).hexdigest()
        self.loads, self.captures, self.handlers = [], [], {}
        self.during_capture = None
        self.clock = [100.0]

    def load(self, root, relative, name):
        self.loads.append((root, relative, name))
        if relative == self.owner_key:
            return SimpleNamespace(
                OwnedProcessInterrupted=Interrupted, NativeProcessGroups=lambda: "native"
            )
        return SimpleNamespace(capture=self.capture, ProbeObservationRefused=ProbeRefused)

    def capture(self, arguments, native, ownership, operations, role):
        self.captures.append((arguments, native, ownership.OwnedProcessInterrupted, role))
        operations.append({"role": role})
        if self.during_capture:
            self.during_capture()
        return self.resolution

    def run_main(self, platform="darwin", version=(3, 13), digest=None, omit=None, late=None):
        read = subject.read_bundle
        self.deadlines = []

        def reading(path, deadline):
            self.deadlines.append(deadline)
            result = read(path, deadline)
            if late is not None:
                self.clock[0] = late
            return result

        arguments = {
            "--source-root": str(self.root),
            "--resolver": str(self.binary),
            "--resolver-sha256": digest or hashlib.sha256(self.binary.read_bytes()).hexdigest(),
            "--output": str(self.output),
        }
        self.digest = arguments["--resolver-sha256"]
        arguments.pop(omit, None)
        argv = ["collector", *(item for pair in arguments.items() for item in pair)]
        with ExitStack() as ports:
            for port in (
                patch.object(subject.sys, "argv", argv),
                patch.object(subject.sys, "platform", platform),
                patch.object(subject.sys, "version_info", version),
                patch.object(subject, "DEPENDENCIES", self.pins),
                patch.object(subject, "load_original", self.load),
                patch.object(subject, "read_bundle", reading),
                patch.object(subject.signal, "signal", self.handlers.__setitem__),
                patch.object(subject.time, "monotonic", lambda: self.clock[0]),
                redirect_stderr(io.StringIO()),
            ):
                ports.enter_context(port)
            return subject.main()

    def packet(self):
        return json.loads((self.output / "observation.json").read_text())

    def refused_entry(self, reason, **options):
        with self.assertRaises(subject.MetadataRefused) as raised:
            self.run_main(**options)
        self.assertEqual(str(raised.exception), reason)
        self.assertFalse(self.output.exists())
        self.assertEqual(self.loads, [])

    def failed(self, reason):
        self.assertEqual(self.run_main(), 1)
        packet = self.packet()
        self.assertEqual((packet["status"], packet["reason"]), ("refused", reason))
        self.assertNotIn("metadata", packet)
        self.assertEqual([path.name for path in self.output.iterdir()], ["observation.json"])

    def test_success_publishes_sources_and_the_full_receipt(self):
        self.assertEqual(self.run_main(), 0)
        self.assertEqual((self.output / "Info.plist.source").read_bytes(), self.info)
        self.assertEqual((self.output / "dictionary.source").read_bytes(), DICTIONARY)
        packet = self.packet()
        metadata = packet.pop("metadata")
        self.assertEqual(metadata["dictionary_sha256"], hashlib.sha256(DICTIONARY).hexdigest())
        self.assertEqual(
            packet,
            {
                "schema": 1,
                "status": "metadata_observed",
                "reason": "none",
                "catalogue_observed": False,
                "permission_observed": False,
                "invocation_qualified": False,
                "running_target_observed": False,
                "physical_operations": [{"role": "installed_target"}],
                "source_hashes": self.pins,
                "resolver_sha256": self.digest,
            },
        )
        self.assertEqual(
            self.loads,
            [
                (self.root, self.owner_key, "installed_owner"),
                (self.root, self.probe_key, "installed_capture"),
            ],
        )
        self.assertEqual(
            self.captures, [([str(self.binary)], "native", Interrupted, "installed_target")]
        )
        self.assertEqual(self.deadlines, [120.0])
        self.assertEqual(sorted(self.handlers), sorted([signal.SIGTERM, signal.SIGINT]))
        for handler in self.handlers.values():
            with self.assertRaisesRegex(Interrupted, "^collector_interrupted$"):
                handler(signal.SIGTERM, None)

    def test_every_argument_is_required(self):
        for omit in ("--source-root", "--resolver", "--resolver-sha256", "--output"):
            with self.subTest(omit=omit), self.assertRaises(SystemExit) as code:
                self.run_main(omit=omit)
            self.assertEqual(code.exception.code, 2)

    def test_native_prerequisites(self):
        self.refused_entry("native_unavailable", platform="linux")
        self.refused_entry("native_unavailable", version=(3, 12))
        self.refused_entry("resolver_source", digest="A" * 64)
        self.refused_entry("resolver_source", digest="a" * 64)

    def test_resolver_must_be_a_bounded_executable_regular_file(self):
        self.binary.chmod(0o600)
        self.refused_entry("resolver_source")
        real = self.binary.with_name("real")
        self.binary.rename(real)
        self.binary.symlink_to(real)
        self.refused_entry("resolver_source")
        self.binary.unlink()
        with self.binary.open("wb") as sparse:
            sparse.truncate(16777217)
        self.binary.chmod(0o700)
        self.refused_entry("resolver_source")

    def test_largest_resolver_and_single_execute_bit_are_admitted(self):
        with self.binary.open("wb") as sparse:
            sparse.truncate(16777216)
        self.binary.chmod(0o001 | 0o600)
        self.assertEqual(self.run_main(), 0)

    def test_metadata_and_capture_refusals_keep_their_reason(self):
        self.resolution = b"{"
        self.failed("resolution_shape")

        def refuse():
            raise ProbeRefused()

        self.output = self.root / "second"
        self.during_capture = refuse
        self.failed("capture_kind")

    def test_source_drift_during_capture_is_refused(self):
        for key in subject.DEPENDENCIES:
            with self.subTest(key=key):
                self.output = self.root / Path(key).stem
                source = self.root / key
                self.during_capture = lambda source=source: source.write_bytes(b"other")
                self.failed("source_refused")
                source.write_bytes(key.encode())

    def test_resolver_drift_during_capture_is_refused(self):
        self.during_capture = lambda: self.binary.write_bytes(b"other")
        self.failed("resolver_source")

    def test_publication_must_precede_the_deadline(self):
        self.assertEqual(self.run_main(late=119.5), 0)
        self.output, self.clock[0] = self.root / "late", 100.0
        self.assertEqual(self.run_main(late=120.0), 1)
        self.assertEqual(self.packet()["reason"], "deadline")

    def test_cancellation_is_recorded_then_propagated(self):
        error = KeyboardInterrupt()

        def cancel():
            raise error

        self.during_capture = cancel
        with self.assertRaises(KeyboardInterrupt) as raised:
            self.run_main()
        self.assertIs(raised.exception, error)
        self.assertEqual(self.packet()["reason"], "capture_refused")

    def test_initial_reason_is_published_when_nothing_refines_it(self):
        published = []
        with patch.object(
            subject, "finish_observation", lambda *arguments: published.append(arguments)
        ):

            def refuse():
                raise subject.MetadataRefused("metadata_refused")

            self.during_capture = refuse
            self.assertEqual(self.run_main(), 1)
        self.assertEqual(published[0][1]["status"], "refused")
        published[0][0].close()

    def test_script_entry_passes_the_status_through(self):
        for arguments, status in ((["--help"], 0), ([], 2)):
            result = subprocess.run(
                [sys.executable, "-B", str(SCRIPT), *arguments],
                capture_output=True,
                timeout=30,
            )
            self.assertEqual(result.returncode, status)


if __name__ == "__main__":
    unittest.main()

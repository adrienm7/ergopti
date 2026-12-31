#!/usr/bin/env python3
# tools/diagnostics/macos/update/tests/macos_brew_archive_acceptance_run_mutation_test.py
"""What the run records while it proceeds, fails or cannot clean up, and its
command line.

Native owners are the fakes of macos_brew_archive_acceptance_observe_support.py.
"""

import json
import os
import signal
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

DIAGNOSTICS = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(DIAGNOSTICS))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_brew_archive_acceptance as probe  # noqa: E402
from macos_brew_archive_acceptance_observe_support import World  # noqa: E402


class Base(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.world = World(Path(temporary.name).resolve())
        patcher = mock.patch.object(probe.time, "sleep", lambda _: None)
        patcher.start()
        self.addCleanup(patcher.stop)

    def records(self, name):
        return [facts for phase, facts in self.world.evidence.records if phase == name]


class Journal(Base):
    def test_every_step_is_announced_before_it_runs(self):
        self.world.run()
        started = [n for n, _ in self.world.evidence.records if n.endswith(".begin")]
        self.assertEqual(
            started,
            [
                "prerequisites.begin",
                "host-observation.begin",
                "sandbox.begin",
                "appleevent.begin",
                "brew-admission.begin",
                "zip-install.begin",
                "xz-upgrade.begin",
                "cleanup.begin",
            ],
        )
        self.assertEqual(self.records("cleanup.begin"), [{"groups": ["group"]}])
        closed = self.records("cleanup.closed")
        self.assertEqual((closed[0]["status"], closed[0]["closed"]), ("accepted", True))

    def test_the_receipt_names_its_kind_and_identity_boundary(self):
        receipt = self.world.run()
        self.assertEqual(receipt["kind"], "native-homebrew-archive-acceptance")
        self.assertEqual(receipt["signature_identity_boundary"], "upstream-publication")
        self.assertNotIn("cleanup_debt", receipt)

    def test_brew_installs_into_the_owned_application_folder(self):
        commands = []
        invoke = self.world.invoke

        def recording(children, command, *, check=True):
            commands.append(command)
            return invoke(children, command, check=check)

        self.world.invoke = recording
        self.world.run()
        appdir = "--appdir=" + str(self.world.fixture / "apps")
        token = "ergopti/acceptance/the-cask"
        self.assertEqual(commands[0], ["/copied/brew", "install", "--cask", appdir, token])
        self.assertEqual(commands[1], ["/copied/brew", "upgrade", "--cask", appdir, token])

    def test_the_repository_is_resolved_before_it_is_handed_on(self):
        link = self.world.root / "linked-repository"
        link.symlink_to(self.world.repository)
        real, self.world.repository = self.world.repository, link
        self.world.run()
        self.assertIn(("boundary", real), self.world.log)

    def test_a_missing_repository_stops_before_the_host_is_touched(self):
        self.world.repository = self.world.root / "absent"
        with self.assertRaises(FileNotFoundError):
            self.world.run()
        self.assertEqual(self.world.host, ["same", "same"])

    def test_the_negative_copies_keep_their_links_and_one_is_altered(self):
        seen = {}
        build = self.world.signed_bundle

        def linked(children, version):
            app = build(children, version)
            (app / "Contents/link").symlink_to("_CodeSignature")
            return app

        run = self.world.run_child

        def looking(command, **options):
            if command[0] == "/usr/bin/codesign":
                app = Path(command[-1])
                signature = app / "Contents/_CodeSignature/CodeResources"
                seen[app.name] = ((app / "Contents/link").is_symlink(), signature.read_bytes())
            return run(command, **options)

        self.world.signed_bundle, self.world.run_child = linked, looking
        self.world.run()
        self.assertEqual(
            seen[probe.BUNDLE], (True, b"Independent invalid native signature bytes\n")
        )
        self.assertEqual(seen["ForeignArtifact.app"], (True, probe.VERSIONS[3].encode()))


class Cleanup(Base):
    def test_a_failure_before_any_child_still_publishes_a_receipt(self):
        with (
            mock.patch.object(World, "children", side_effect=OSError("no children")),
            self.assertRaisesRegex(probe.AdmissionError, "no children"),
        ):
            self.world.run()
        self.assertEqual(self.records("cleanup.begin"), [{"groups": []}])
        self.assertTrue(self.world.receipt()["ownership"]["closed"])

    def test_debt_that_a_retry_cleared_leaves_the_final_receipt(self):
        self.world.retire = [False, True]
        self.world.debt.append({"kind": "process-group", "pid": 3})
        retire = self.world.retire_children

        def clearing():
            done = retire()
            if done:
                self.world.debt.clear()
            return done

        self.world.retire_children = clearing
        self.assertNotIn("cleanup_debt", self.world.run())

    def test_the_debt_receipt_is_a_terminated_document(self):
        self.world.retire = [False, True]
        texts = []
        retire = self.world.retire_children

        def reading():
            if self.world.output.exists():
                texts.append(self.world.output.read_text(encoding="utf-8"))
            return retire()

        self.world.retire_children = reading
        self.world.run()
        self.assertEqual(texts, [json.dumps(json.loads(texts[0]), indent=2) + "\n"])

    def refused_handlers(self, refuses):
        previous = {sig: signal.getsignal(sig) for sig in (signal.SIGTERM, signal.SIGINT)}
        for sig, handler in previous.items():
            self.addCleanup(signal.signal, sig, handler)
        real = signal.signal

        def install(sig, handler):
            if refuses(handler, previous[sig]):
                raise OSError("refused")
            return real(sig, handler)

        with (
            mock.patch.object(probe.signal, "signal", install),
            self.assertRaisesRegex(probe.AdmissionError, "retained cleanup debt"),
        ):
            self.world.run()
        return self.world.receipt()

    def test_a_signal_that_cannot_be_masked_keeps_the_fixture(self):
        receipt = self.refused_handlers(lambda handler, _old: handler is signal.SIG_IGN)
        self.assertEqual(receipt["cleanup_errors"], ["Owned signal masking failed"] * 2)
        self.assertTrue(receipt["fixture_retained"])
        self.assertFalse(receipt["complete"])

    def test_a_handler_that_cannot_be_restored_is_reported(self):
        receipt = self.refused_handlers(lambda handler, old: handler is old)
        self.assertEqual(receipt["cleanup_errors"], ["Owned signal handler restoration failed"] * 2)
        self.assertFalse(receipt["complete"])


class CommandLine(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)

    def command(self, *arguments):
        return subprocess.run(
            [
                sys.executable,
                str(DIAGNOSTICS / "macos/update/macos_brew_archive_acceptance.py"),
                *arguments,
            ],
            capture_output=True,
            text=True,
            cwd=self.root,
            timeout=60,
            check=False,
        )

    @unittest.skipIf(sys.platform == "darwin", "a Mac would run the real acceptance")
    def test_an_unsupported_host_fails_the_command_and_records_why(self):
        evidence = self.root / "evidence"
        evidence.mkdir(mode=0o700)
        result = self.command(
            str(self.root),
            str(self.root / "receipt.json"),
            "--fixture-parent",
            str(self.root),
            "--evidence-directory",
            str(evidence),
        )
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(
            result.stderr,
            "Native Brew acceptance failed: Real Homebrew archive acceptance requires macOS\n",
        )
        checkpoint = json.loads((evidence / "checkpoint.json").read_text())
        self.assertEqual(checkpoint["phase"], "candidate.failed")
        self.assertFalse(os.path.exists(self.root / "receipt.json"))


if __name__ == "__main__":
    unittest.main()

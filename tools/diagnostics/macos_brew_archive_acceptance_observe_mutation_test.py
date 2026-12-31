#!/usr/bin/env python3
# tools/diagnostics/macos_brew_archive_acceptance_observe_mutation_test.py
"""The whole acceptance run over fake native owners.

Brew, codesign, tar, the TLS server and the host census are fakes; the fixture,
the archives and the receipt are temporary files. These pin what the run does,
what it refuses, and what it keeps when cleanup is not proven.
"""

import json
import os
import signal
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import macos_brew_archive_acceptance as probe  # noqa: E402
from macos_brew_archive_acceptance_observe_support import (  # noqa: E402
    A,
    B,
    C,
    D,
    SOURCES,
    Evidence,
    World,
)


class Base(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.world = World(Path(temporary.name).resolve())
        self.handlers = {sig: signal.getsignal(sig) for sig in (signal.SIGTERM, signal.SIGINT)}
        self.sleeps = []
        patcher = mock.patch.object(probe.time, "sleep", self.sleeps.append)
        patcher.start()
        self.addCleanup(patcher.stop)

    def tearDown(self):
        for sig, handler in self.handlers.items():
            self.assertIs(signal.getsignal(sig), handler)

    def refused(self, message):
        with self.assertRaises(probe.AdmissionError) as caught:
            self.world.run()
        self.assertEqual(str(caught.exception), message)
        receipt = self.world.receipt()
        self.assertFalse(receipt["complete"])
        self.assertEqual(receipt["failure"], message)
        return receipt


class Success(Base):
    def test_install_upgrade_refusals_and_recoveries_run_in_order(self):
        with mock.patch.dict(os.environ, {"GITHUB_SHA": "f" * 40}):
            receipt = self.world.run()
        self.assertEqual(receipt, self.world.receipt())
        text = self.world.output.read_text(encoding="utf-8")
        self.assertEqual(text, json.dumps(receipt, indent=2) + "\n")
        self.assertTrue(receipt["complete"])
        self.assertEqual(receipt["revision"], "f" * 40)
        self.assertEqual(set(receipt["sources"]), set(SOURCES))
        for name in SOURCES:
            self.assertEqual(receipt["sources"][name], probe.digest(self.world.repository / name))
        self.assertEqual(
            receipt["cases"],
            dict.fromkeys(
                (
                    "zip_install",
                    "xz_upgrade",
                    "checksum_refusal_preserved",
                    "checksum_retry",
                    "artifact_refusal_preserved",
                    "artifact_retry",
                ),
                True,
            ),
        )
        self.assertEqual(sorted(receipt["archives"]), list(probe.VERSIONS))
        self.assertEqual(
            sorted(receipt["archives"][A]), [probe.BUNDLE + ".tar.xz", probe.BUNDLE + ".zip"]
        )
        self.assertEqual(receipt["appleevent_boundary"], {"boundary": 1})
        self.assertEqual(receipt["brew"], {"version": "Homebrew 1"})
        self.assertEqual(receipt["requests"], ["/" + v for v in probe.VERSIONS])
        self.assertEqual(
            receipt["ownership"], {"schema": 1, "helper_pid": os.getpid(), "closed": True}
        )
        self.assertEqual(
            receipt["native_python"],
            {"executable": sys.executable, "version": list(sys.version_info[:3])},
        )
        self.assertEqual(receipt["cleanup_errors"], [])
        self.assertTrue(receipt["host_unchanged"])
        self.assertFalse(receipt["fixture_retained"])
        self.assertNotIn("fixture", receipt)
        self.assertEqual(list(self.world.parent.iterdir()), [])

    def test_the_casks_archives_and_commands_of_each_step(self):
        self.world.run()
        log = self.world.log
        xz = probe.BUNDLE + ".tar.xz"
        of = "source-{}/archives/{}".format
        self.assertEqual(
            [entry for entry in log if entry[0] in ("serve", "cask")],
            [
                ("serve", A, of(A, probe.BUNDLE + ".zip")),
                ("serve", B, of(B, xz)),
                ("cask", A, of(A, probe.BUNDLE + ".zip")),
                ("cask", B, of(B, xz)),
                ("serve", C, "corrupt/" + xz),
                ("cask", C, of(C, xz)),
                ("serve", D, "wrong-artifact/" + xz),
                ("cask", D, "wrong-artifact/" + xz),
                ("cask", D, of(D, xz)),
            ],
        )
        self.assertEqual(
            [entry[1:] for entry in log if entry[0] == "brew"],
            [("install", True), ("upgrade", True), ("upgrade", False), ("upgrade", True)]
            + [("upgrade", False), ("upgrade", True)],
        )
        verified = [entry[1:] for entry in log if entry[0] == "verify"]
        self.assertEqual(
            verified,
            [(v, "source-" + v, "the-cask") for v in (A, B, B, C, C, D)],
        )
        self.assertEqual(self.world.server.paths["/" + C].parent.parent.name, "source-" + C)
        self.assertEqual(self.world.server.paths["/" + D].parent.parent.name, "source-" + D)

    def test_the_negative_fixtures_are_verified_and_packed_by_the_native_tools(self):
        self.world.run()
        runs = [entry[1:] for entry in self.world.log if entry[0] == "run"]
        root = self.world.fixture
        corrupt = root / "corrupt" / probe.BUNDLE
        wrong = root / "wrong-artifact/ForeignArtifact.app"
        verify = ["/usr/bin/codesign", "--verify", "--deep", "--strict"]
        archive = probe.BUNDLE + ".tar.xz"
        self.assertEqual(
            runs,
            [
                (verify + [str(corrupt)], {"confined": True, "check": False}),
                (
                    ["/usr/bin/tar", "-cJf", str(corrupt.parent / archive), "-C"]
                    + [str(corrupt.parent), probe.BUNDLE],
                    {"confined": True},
                ),
                (verify + [str(wrong)], {"confined": True}),
                (
                    ["/usr/bin/tar", "-cJf", str(wrong.parent / archive), "-C"]
                    + [str(wrong.parent), wrong.name],
                    {"confined": True},
                ),
            ],
        )

    def test_the_fixture_is_private_and_the_phases_are_recorded(self):
        layout = {}

        def look():
            layout["mode"] = self.world.fixture.stat().st_mode & 0o777
            layout["names"] = {p.name for p in self.world.fixture.iterdir()}
            layout["command"] = self.world.fixture

        self.world.install_hook = look
        self.world.run()
        self.assertEqual(layout["mode"], 0o700)
        self.assertLessEqual({"home", "temp", "cache", "logs", "apps"}, layout["names"])
        self.assertTrue(self.world.fixture.name.startswith("ErgoptiBrewAcceptance-"))
        self.assertEqual(self.world.fixture.parent, self.world.parent)
        accepted = [name for name, facts in self.world.evidence.records if facts.get("status")]
        self.assertEqual(
            accepted,
            [
                "host-observation.end",
                "zip-install",
                "xz-upgrade",
                "checksum-refusal-preserved",
                "checksum-retry",
                "artifact-refusal-preserved",
                "artifact-retry",
                "cleanup.closed",
            ],
        )

    def test_every_known_checksum_wording_is_a_diagnostic(self):
        for marker in ("sha-256 mismatch", "checksum mismatch", "different checksum"):
            with self.subTest(marker=marker):
                self.world.checksum = {"marker": marker}
                self.world.host = ["same", "same"]
                self.world.retire = [True]
                self.world.log.clear()
                self.world.server.requests.clear()
                self.assertTrue(self.world.run()["complete"])


class Refusals(Base):
    def checksum_refusal(self, change, missing):
        self.world.checksum = change
        self.refused(
            "Actual Brew did not report independent expected/served checksum refusal: "
            f"{missing} missing"
        )

    def test_an_upgrade_that_was_accepted_is_refused(self):
        self.checksum_refusal({"code": 0}, "refused")

    def test_a_refusal_must_name_the_checksum(self):
        self.checksum_refusal({"marker": "no network"}, "diagnostic")

    def test_a_refusal_must_show_both_digests(self):
        self.checksum_refusal({"good": "?", "bad": "?"}, "expected_digest, served_digest")

    def test_a_refused_upgrade_must_leave_the_installation(self):
        self.world.installed_after_refusal = {B: {"version": "other"}}
        self.refused("Checksum refusal changed installed state")

    def test_a_corruption_that_stays_signed_is_no_negative_case(self):
        self.world.signature_status = 0
        self.refused("Negative signature-byte corruption remained valid")

    def test_a_corrupt_archive_must_differ(self):
        self.world.tar_bytes = f"source-{C}.tar.xz".encode()
        self.refused("Negative checksum fixture did not change archive bytes")

    def test_the_missing_artifact_refusal_is_exact(self):
        for change in ({"code": 0}, {"a": "x"}, {"b": "x"}, {"c": "x"}):
            with self.subTest(change=change):
                self.setUp()
                self.world.artifact = change
                self.refused("Actual Brew did not refuse missing declared artifact")

    def test_a_refused_artifact_must_leave_the_installation(self):
        self.world.installed_after_refusal = {C: {"version": "other"}}
        self.refused("Artifact refusal changed installed state")

    def test_an_undeclared_origin_fails_the_run(self):
        self.world.server.failures.append("/elsewhere")
        self.refused("Owned TLS transport received undeclared origins")

    def test_an_origin_never_fetched_fails_the_run(self):
        self.world.fetch = lambda path: path != "/" + D
        self.refused("Actual Brew did not acquire all declared archive origins")

    def test_a_long_failure_is_bounded_in_the_receipt(self):
        self.world.boundary_error = OSError("x" * 5000)
        with self.assertRaises(probe.AdmissionError):
            self.world.run()
        self.assertEqual(len(self.world.receipt()["failure"]), 4096)

    def test_an_interrupted_run_still_retires_its_children(self):
        self.world.install_hook = lambda: signal.getsignal(signal.SIGINT)(signal.SIGINT, None)
        self.refused("Native acceptance interrupted; exact children must retire")
        self.assertEqual(len(self.world.during_retire), 1)


class Cleanup(Base):
    def test_termination_signals_are_ignored_while_cleaning(self):
        seen = []
        real = self.world.retire_children

        def retire():
            seen.extend(signal.getsignal(sig) for sig in (signal.SIGTERM, signal.SIGINT))
            return real()

        self.world.retire_children = retire
        self.world.run()
        self.assertEqual(seen, [signal.SIG_IGN, signal.SIG_IGN])

    def test_native_debt_is_published_and_retried_before_the_fixture_is_removed(self):
        self.world.retire = [False, OSError("census"), True]
        self.world.debt.append({"kind": "process-group", "pid": 3})
        receipt = self.world.run()
        self.assertEqual(self.sleeps, [0.25, 0.25])
        pending = self.world.during_retire[1]
        self.assertFalse(pending["complete"])
        self.assertTrue(pending["fixture_retained"])
        self.assertEqual(pending["fixture"], str(self.world.fixture))
        self.assertEqual(pending["cleanup_debt"], self.world.debt)
        self.assertFalse(pending["ownership"]["closed"])
        self.assertTrue(receipt["complete"])
        self.assertEqual(receipt["cleanup_debt"], self.world.debt)
        debts = [f for name, f in self.world.evidence.records if name == "cleanup.debt"]
        self.assertEqual(
            debts[0],
            {"status": "cleanup-debt", "groups": ["group"], "debt_kinds": ["process-group"]},
        )

    def test_a_receipt_that_cannot_be_written_gives_up_no_native_owner(self):
        output, asked = self.world.output, []

        def retire():
            asked.append(None)
            if len(asked) == 1:
                output.mkdir()
                return False
            output.rmdir()
            return True

        self.world.retire_children = retire
        receipt = self.world.run()
        self.assertEqual((len(asked), self.sleeps), (2, [0.25]))
        self.assertTrue(receipt["complete"])
        self.assertTrue(receipt["ownership"]["closed"])

    def retained(self, *errors):
        with self.assertRaisesRegex(probe.AdmissionError, "^Native acceptance retained cleanup"):
            self.world.run()
        receipt = self.world.receipt()
        self.assertFalse(receipt["complete"])
        self.assertEqual(receipt["cleanup_errors"], list(errors))
        self.assertTrue(receipt["fixture_retained"])
        self.assertEqual(receipt["fixture"], str(self.world.fixture))
        return receipt

    def test_a_changed_host_keeps_the_fixture(self):
        self.world.host = ["before", "after"]
        receipt = self.retained("Read-only host Brew state changed")
        self.assertFalse(receipt["host_unchanged"])
        self.assertTrue(self.world.fixture.is_dir())

    def test_a_host_that_cannot_be_observed_again_is_not_unchanged(self):
        self.world.host = ["before", OSError("gone")]
        self.retained("Host state could not be re-observed", "Read-only host Brew state changed")

    def test_a_fixture_that_cannot_be_removed_is_reported(self):
        with mock.patch.object(probe.shutil, "rmtree", side_effect=OSError("busy")):
            self.retained("Owned fixture could not retire")

    def test_a_failed_boundary_keeps_its_inputs(self):
        self.world.boundary_error = probe.AppleEventBoundaryError("boundary")
        receipt = self.refused("boundary")
        self.assertTrue(receipt["fixture_retained"])
        self.assertTrue(self.world.fixture.is_dir())

    def test_an_ordinary_failure_removes_the_fixture(self):
        self.world.boundary_error = OSError("plain")
        self.assertFalse(self.refused("plain")["fixture_retained"])
        self.assertFalse(self.world.fixture.exists())


class Candidate(unittest.TestCase):
    def observe(self, inner, evidence):
        with (
            mock.patch.object(probe, "PhaseEvidence", return_value=evidence) as made,
            mock.patch.object(probe, "_observe", inner),
        ):
            try:
                return probe.observe("repo", "out", fixture_parent="p", evidence_directory="e")
            finally:
                made.assert_called_once_with("e")

    def test_the_run_is_recorded_and_its_receipt_returned(self):
        evidence = Evidence()
        inner = mock.Mock(return_value={"complete": True})
        self.assertEqual(self.observe(inner, evidence), {"complete": True})
        inner.assert_called_once_with("repo", "out", fixture_parent="p", evidence=evidence)
        self.assertEqual(evidence.records, [("candidate.begin", {})])
        self.assertEqual(evidence.closed, 1)

    def test_unpublished_evidence_refuses_the_candidate(self):
        evidence = Evidence()
        evidence.failed, evidence.ownership_closed = True, False
        with self.assertRaisesRegex(probe.AdmissionError, "phase evidence could not be safely"):
            self.observe(mock.Mock(return_value={}), evidence)
        self.assertEqual(
            evidence.records[-1], ("candidate.failed", {"status": "refused", "closed": False})
        )
        self.assertEqual(evidence.closed, 1)


if __name__ == "__main__":
    unittest.main()

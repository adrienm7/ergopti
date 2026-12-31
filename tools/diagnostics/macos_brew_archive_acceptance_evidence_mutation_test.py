# tools/diagnostics/macos_brew_archive_acceptance_evidence_mutation_test.py
"""Pin the bounded phase evidence published by the Brew acceptance."""

import unittest
import json
import os
import shutil
from unittest import mock

import macos_brew_archive_acceptance as probe
from macos_brew_archive_acceptance_mutation_support import Temporary, terminal, group


class EvidenceTests(Temporary):
    def evidence(self):
        folder = self.root / "evidence"
        folder.mkdir(mode=0o700)
        evidence = probe.PhaseEvidence(folder)
        self.addCleanup(evidence.close)
        return evidence, folder

    def test_a_public_or_missing_directory_is_refused(self):
        folder = self.root / "open"
        folder.mkdir()
        folder.chmod(0o755)
        self.refuses("exclusively owned", probe.PhaseEvidence, folder)
        folder.chmod(0o700)
        with mock.patch.object(probe.os, "getuid", return_value=os.getuid() + 1):
            self.refuses("exclusively owned", probe.PhaseEvidence, folder)

    def test_a_failed_release_does_not_hide_why_the_directory_was_refused(self):
        folder = self.root / "open"
        folder.mkdir()
        folder.chmod(0o755)
        real, released = os.close, []

        def close(descriptor):
            released.append(descriptor)
            real(descriptor)
            raise OSError("release")

        with mock.patch.object(probe.os, "close", close):
            self.refuses("exclusively owned", probe.PhaseEvidence, folder)
        self.assertEqual(len(released), 1)

    def test_no_directory_records_nothing_successfully(self):
        evidence = probe.PhaseEvidence(None)
        self.assertTrue(evidence.record("!!"))
        self.assertFalse(evidence.failed)
        evidence.close()

    def test_exact_packet_history_and_checkpoint(self):
        evidence, folder = self.evidence()
        with mock.patch.object(probe.time, "monotonic", return_value=evidence.started + 1.5):
            self.assertTrue(
                evidence.record(
                    "a.b_c-1",
                    status="accepted",
                    closed=1,
                    groups=[group(5, True)],
                    cases={"zip_install": False},
                    command="Tool",
                    debt_kinds=["server-thread", "process-group", "server-thread"],
                )
            )
        packet = json.loads((folder / "checkpoint.json").read_text())
        self.assertEqual(
            packet,
            {
                "schema": 1,
                "owner": "brew-helper",
                "owner_pid": os.getpid(),
                "phase": "a.b_c-1",
                "status": "accepted",
                "scope": "owned-native-groups",
                "ownership_closed": True,
                "groups": [{"pid": 5, "closed": True}],
                "cases": {"zip_install": False},
                "debt_kinds": ["process-group", "server-thread"],
                "command": "Tool",
                "elapsed_seconds": 1.5,
                "history_omitted": 0,
            },
        )
        self.assertEqual(
            (folder / "phase-000.json").read_text(), (folder / "checkpoint.json").read_text()
        )
        self.assertEqual((folder / "checkpoint.json").stat().st_mode & 0o777, 0o600)
        self.assertTrue(evidence.ownership_closed)
        self.assertEqual(
            sorted(p.name for p in folder.iterdir()), ["checkpoint.json", "phase-000.json"]
        )

    def test_repeats_are_not_rewritten(self):
        evidence, folder = self.evidence()
        evidence.record("one")
        evidence.record("one")
        self.assertEqual(evidence.sequence, 1)
        evidence.record("two")
        self.assertEqual(
            sorted(p.name for p in folder.iterdir()),
            ["checkpoint.json", "phase-000.json", "phase-001.json"],
        )
        self.assertFalse(evidence.ownership_closed)

    def test_history_stops_at_256_entries(self):
        evidence, folder = self.evidence()
        evidence.sequence = 255
        evidence.record("last")
        self.assertEqual(json.loads((folder / "checkpoint.json").read_text())["history_omitted"], 0)
        evidence.record("after")
        self.assertEqual(json.loads((folder / "checkpoint.json").read_text())["history_omitted"], 1)
        self.assertEqual(sorted(p.name for p in folder.glob("phase-*")), ["phase-255.json"])

    def test_each_unadmitted_fact_fails_the_record(self):
        for arguments, options in (
            (("",), {}),
            (("A",), {}),
            (("x" * 65,), {}),
            (("x",), {"status": "done"}),
            (("x",), {"groups": [group()] * 17}),
            (("x",), {"groups": [group(0)]}),
            (("x",), {"cases": {"other": True}}),
            (("x",), {"cases": {"zip_install": 1}}),
            (("x",), {"command": ""}),
            (("x",), {"command": "a b"}),
            (("x",), {"command": "c" * 65}),
            (("x",), {"debt_kinds": ["unknown"]}),
        ):
            with self.subTest(arguments=arguments, options=options):
                evidence = probe.PhaseEvidence.__new__(probe.PhaseEvidence)
                folder = self.root / "e"
                shutil.rmtree(folder, ignore_errors=True)
                folder.mkdir(mode=0o700)
                evidence.__init__(folder)
                self.assertFalse(evidence.record(*arguments, **options))
                self.assertTrue(evidence.failed)
                self.assertEqual(list(folder.iterdir()), [])
                # A later good record is written but still reports the failure.
                self.assertFalse(evidence.record("later"))
                self.assertFalse(evidence.record("later"))
                evidence.close()

    def test_limits_are_admitted(self):
        evidence, folder = self.evidence()
        for status in ("pending", "refused", "accepted", "cleanup-debt"):
            self.assertTrue(evidence.record("x" * 64, status=status, command="c" * 64))
        self.assertTrue(evidence.record("g", groups=[group()] * 16))
        kinds = [
            "process-group",
            "process-retirement-error",
            "server-thread",
            "server-retirement-error",
            "external-canary",
        ]
        self.assertTrue(evidence.record("k", debt_kinds=kinds))

    def test_native_observations_need_their_exact_refused_group(self):
        evidence, folder = self.evidence()
        fact = terminal()
        failure = {
            "schema": 1,
            "role": "denied",
            "sender_observation": "unavailable",
            "sender": None,
            "receiver_observation": "available",
            "receiver_pid": 5,
            "receiver_state": "pending",
            "native_terminal": None,
        }
        for phase, key, value in (
            ("appleevent.receiver-exit", "native_terminal", fact),
            ("appleevent.sender-refusal", "sender_failure", failure),
        ):
            good = dict(status="refused", groups=[group()])
            for bad in (
                {"status": "accepted"},
                {"closed": True},
                {"groups": [group(), group()]},
                {"groups": [group(6)]},
                {"groups": [group(5, True)]},
            ):
                evidence.failed = False
                self.assertFalse(
                    evidence.record(phase, **{**good, **bad, key: value}), (phase, bad)
                )
            evidence.failed = False
            self.assertFalse(evidence.record("other", **good, **{key: value}))
            evidence.failed = False
            self.assertTrue(evidence.record(phase, **good, **{key: value}))
            self.assertEqual(json.loads((folder / "checkpoint.json").read_text())[key], value)

    def test_first_timeout_is_kept(self):
        evidence, folder = self.evidence()
        first = {"schema": 1, "budget_seconds": 1, "started_ns": 0, "expired_ns": 1, "spent_ns": 1}
        second = dict(first, budget_seconds=2)
        self.assertTrue(evidence.retain_timeout(first, groups=[group()]))
        self.assertTrue(evidence.retain_timeout(second))
        packet = json.loads((folder / "checkpoint.json").read_text())
        self.assertEqual(
            (packet["first_timeout"], packet["phase"], packet["status"]),
            (first, "command.timeout", "refused"),
        )
        self.assertFalse(evidence.retain_timeout({}))
        self.assertTrue(evidence.failed)

    def test_a_cancellation_is_not_a_failed_timeout_record(self):
        evidence, _ = self.evidence()
        fact = {"schema": 1, "budget_seconds": 1, "started_ns": 0, "expired_ns": 1, "spent_ns": 1}
        cancelled = probe.OwnedProcessInterrupted("cancelled")
        with (
            mock.patch.object(evidence, "record", side_effect=cancelled),
            self.assertRaises(probe.OwnedProcessInterrupted) as caught,
        ):
            evidence.retain_timeout(fact)
        self.assertIs(caught.exception, cancelled)
        self.assertFalse(evidence.failed)
        self.assertEqual(evidence.first_timeout, fact, "the timeout it saw is kept")

    def test_close_releases_once(self):
        evidence, _ = self.evidence()
        descriptor = evidence.descriptor
        evidence.close()
        self.assertIsNone(evidence.descriptor)
        with self.assertRaises(OSError):
            os.fstat(descriptor)
        evidence.close()


if __name__ == "__main__":
    unittest.main()

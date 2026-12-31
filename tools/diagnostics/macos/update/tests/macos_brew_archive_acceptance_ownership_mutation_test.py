#!/usr/bin/env python3
# tools/diagnostics/macos/update/tests/macos_brew_archive_acceptance_ownership_mutation_test.py
"""Which processes, servers and evidence the run keeps as its own.

Process groups are fakes; the evidence folder is a temporary private directory.
"""

import json
import os
import subprocess
import unittest
from types import SimpleNamespace
from unittest import mock
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_brew_archive_acceptance as probe
from macos_brew_archive_acceptance_mutation_support import Temporary, group


class Evidence(Temporary):
    def setUp(self):
        super().setUp()
        self.folder = self.root / "evidence"
        self.folder.mkdir(mode=0o700)
        self.evidence = probe.PhaseEvidence(self.folder)
        self.addCleanup(self.evidence.close)

    def checkpoint(self):
        return (self.folder / "checkpoint.json").read_text(encoding="utf-8")

    def test_every_acceptance_case_can_be_published(self):
        cases = dict.fromkeys(
            (
                "zip_install",
                "xz_upgrade",
                "checksum_refusal_preserved",
                "checksum_retry",
                "artifact_refusal_preserved",
                "artifact_retry",
            ),
            True,
        )
        self.assertTrue(self.evidence.record("p", cases=cases))
        self.assertEqual(json.loads(self.checkpoint())["cases"], cases)

    def test_the_same_facts_in_another_order_are_not_published_twice(self):
        self.evidence.record("p", cases={"zip_install": True, "xz_upgrade": True})
        self.evidence.record("p", cases={"xz_upgrade": True, "zip_install": True})
        self.assertEqual(self.evidence.sequence, 1)

    def test_the_document_is_key_sorted_terminated_and_timed_to_the_microsecond(self):
        with mock.patch.object(
            probe.time, "monotonic", return_value=self.evidence.started + 1.00000016
        ):
            self.evidence.record("p")
        text = self.checkpoint()
        packet = json.loads(text)
        self.assertEqual(text, json.dumps(packet, sort_keys=True) + "\n")
        self.assertEqual(packet["elapsed_seconds"], 1.0)

    def test_the_first_process_of_the_system_is_a_valid_group(self):
        self.assertTrue(self.evidence.record("p", groups=[group(1)]))

    def test_a_packet_is_bounded_at_4096_bytes(self):
        def publish(digits, phase):
            with mock.patch.object(probe.time, "monotonic", return_value=self.evidence.started):
                return self.evidence.record(phase, groups=[group(10 ** (digits - 1))])

        self.assertTrue(publish(1, "a"))
        exact = 1 + 4096 - len(self.checkpoint().encode())
        self.assertTrue(publish(exact, "b"))
        self.assertEqual(len(self.checkpoint().encode()), 4096)
        self.assertFalse(publish(exact + 1, "c"))
        self.assertTrue(self.evidence.failed)

    def test_the_bytes_reach_the_disk_before_the_checkpoint_is_named(self):
        sizes, names = [], []
        real_replace = os.replace

        def replace(source, *arguments, **options):
            names.append(source)
            real_replace(source, *arguments, **options)

        with (
            mock.patch.object(probe.os, "fsync", lambda fd: sizes.append(os.fstat(fd).st_size)),
            mock.patch.object(probe.os, "replace", replace),
        ):
            self.evidence.record("p")
        self.assertEqual(sizes, [len(self.checkpoint().encode())])
        self.assertTrue(names[0].startswith(".phase-"), names)


class Group:
    def __init__(self, process, settles=True, expires=False):
        self.process, self.settles, self.expires = process, settles, expires
        self.reaped = False

    def settle(self):
        if isinstance(self.settles, BaseException):
            raise self.settles
        return self.settles

    def wait_for_exit(self, timeout):
        if self.expires:
            raise subprocess.TimeoutExpired("x", timeout)
        self.process.returncode = 0


class Children(Temporary):
    def setUp(self):
        super().setUp()
        native = mock.patch.object(probe, "NativeProcessGroups")
        native.start()
        self.addCleanup(native.stop)
        self.children = probe.Children(self.root)
        self.options = {}
        self.launched = []

    def acquire(self, arguments, native, register, **options):
        self.launched.append(arguments)
        owned = Group(mock.Mock(pid=20 + len(self.launched), returncode=None), **self.options)
        register(owned)
        return owned

    def launching(self):
        return mock.patch.object(probe, "acquire_owned", self.acquire)

    def test_a_child_is_unconfined_unless_asked_and_its_captures_are_identified(self):
        with self.launching():
            process = self.children.start(["tool"])
            self.children.start(["tool"], confined=True)
        policy = str(self.root / "sandbox.sb")
        self.assertEqual(self.launched, [["tool"], ["/usr/bin/sandbox-exec", "-f", policy, "tool"]])
        paths = self.children.captures[process]
        self.assertEqual(
            self.children.capture_identities[process],
            tuple((path.stat().st_dev, path.stat().st_ino) for path in paths),
        )

    def test_a_group_that_does_not_settle_is_debt_beside_other_debts(self):
        other = {"kind": "process-group", "pid": 7}
        self.children.debt = [other]
        process = mock.Mock(pid=8)
        self.children.groups[process] = Group(process, settles=False)
        self.children.settle(process)
        self.assertEqual(self.children.debt, [other, {"kind": "process-group", "pid": 8}])

    def test_a_retirement_that_raises_is_debt_for_that_child(self):
        self.options = {"settles": OSError("census")}
        with self.launching(), self.assertRaisesRegex(probe.AdmissionError, "retirement debt"):
            self.children.run(["tool"])
        debt = [{"kind": "process-retirement-error", "pid": 21}]
        self.assertEqual(self.children.debt, debt)
        self.assertFalse(self.children.retire())
        self.assertEqual(self.children.debt, debt)
        self.assertEqual(len(self.children.active), 1)

    def test_a_command_ends_refused_only_for_its_own_debt(self):
        records = []
        self.children.evidence = SimpleNamespace(
            record=lambda phase, **facts: records.append(facts.get("status"))
        )
        self.children.debt = [{"kind": "process-group", "pid": 999}]
        with self.launching():
            self.children.run(["tool"])
        self.assertEqual(records, [None, "accepted"])

    def test_a_command_with_retirement_debt_ends_refused(self):
        records = []
        self.children.evidence = SimpleNamespace(
            record=lambda phase, **facts: records.append(facts.get("status"))
        )
        self.options = {"settles": False}
        with self.launching(), self.assertRaisesRegex(probe.AdmissionError, "retirement debt"):
            self.children.run(["tool"])
        self.assertEqual(records, [None, "refused"])

    def test_a_cleanup_retirement_that_raises_is_recorded_as_debt(self):
        process = mock.Mock(pid=31)
        self.children.active = [process]
        self.children.groups[process] = Group(process, settles=OSError("census"))
        self.children.debt = [{"kind": "server-thread", "server": 1}]
        self.assertFalse(self.children.retire())
        self.assertIn({"kind": "process-retirement-error", "pid": 31}, self.children.debt)

    def test_without_a_published_evidence_folder_a_timeout_is_not_timed(self):
        retained = []
        self.children.evidence = SimpleNamespace(
            descriptor=None,
            record=lambda *a, **k: True,
            retain_timeout=lambda *a, **k: retained.append(a),
        )
        self.options = {"expires": True}
        with self.launching(), self.assertRaisesRegex(probe.AdmissionError, "deadline"):
            self.children.run(["tool"])
        self.assertEqual(retained, [])

    def test_a_retired_server_releases_only_its_own_debt(self):
        closing = SimpleNamespace(close=lambda: True)
        kept = {"kind": "server-thread", "server": 1}
        own = [
            {"kind": kind, "server": id(closing)}
            for kind in ("server-thread", "server-retirement-error")
        ]
        unrelated = {"kind": "process-group", "pid": 3, "server": id(closing)}
        self.children.servers = [closing]
        self.children.debt = [kept, *own, unrelated]
        self.children.retire()
        self.assertEqual(self.children.debt, [kept, unrelated])
        self.assertEqual(self.children.servers, [])

    def test_a_server_that_removed_itself_is_not_an_error(self):
        server = SimpleNamespace()

        def close():
            self.children.servers.remove(server)
            return True

        server.close = close
        self.children.servers = [server]
        self.assertTrue(self.children.retire())
        self.assertEqual(self.children.debt, [])


if __name__ == "__main__":
    unittest.main()

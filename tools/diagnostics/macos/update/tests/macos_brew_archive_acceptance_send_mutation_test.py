#!/usr/bin/env python3
# tools/diagnostics/macos/update/tests/macos_brew_archive_acceptance_send_mutation_test.py
"""What one native send admits, and what a refused send reports.

The sender process and the fact readers are fakes.
"""

import contextlib
import io
import json
import os
import unittest
from types import SimpleNamespace
from unittest import mock
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_brew_archive_acceptance as probe
from macos_brew_archive_acceptance_mutation_support import Temporary, done

CONSENT = "unconfined-consent-required"
REMOVAL = "deny-removal-consent-required"
DENIED = "full-policy-denial"
CONSENT_STDOUT = "native_appleevent_status=-1744\n"


class Base(Temporary):
    def children(self, code, stdout="", stderr=""):
        self.calls = []

        def run(arguments, **options):
            self.calls.append((arguments, options))
            return done(arguments, code, stdout, stderr)

        return SimpleNamespace(run=run)


class Send(Base):
    def send(self, control, code=0, stdout=CONSENT_STDOUT, stderr="", **facts):
        frame = ("original", facts.get("identity", {}))
        with (
            mock.patch.object(probe, "appleevent_sender_identity_frame", return_value=frame),
            mock.patch.object(
                probe, "appleevent_sender_marker_fact", return_value=facts.get("marker", {})
            ),
            mock.patch.object(
                probe, "appleevent_permission_query_fact", return_value=facts.get("query", {})
            ),
        ):
            return probe.run_appleevent_sender(
                self.children(code, stdout, stderr), ["sender"], control
            )

    def message(self, *arguments, **options):
        with self.assertRaises(probe.AdmissionError) as caught:
            self.send(*arguments, **options)
        return str(caught.exception)

    def test_an_unknown_control_never_runs_the_sender(self):
        self.assertEqual(self.message("denied"), "Unadmitted AppleEvent control label")
        self.assertEqual(self.calls, [])

    def test_each_control_names_its_missing_outcome(self):
        for control, message in (
            (CONSENT, "Owned unconfined AppleEvent route did not reach its consent step"),
            (REMOVAL, "Same-policy deny-removal AppleEvent route did not reach its consent step"),
            (DENIED, "Full native policy did not report a documented AppleEvent refusal"),
        ):
            with self.subTest(control=control):
                self.assertEqual(self.message(control, stdout="other"), message)

    def test_a_refused_send_keeps_the_facts_of_its_exit_code(self):
        facts = {
            "marker": {"b": 1, "a": 2},
            "query": {"d": 3, "c": 4},
            "identity": {"f": 5, "e": 6},
        }
        head = "Owned AppleEvent sender failed: control={}, exit={}".format
        sender = ', sender_fact={"a": 2, "b": 1}'
        query = ', permission_query_fact={"c": 4, "d": 3}'
        identity = ', sender_identity_fact={"e": 6, "f": 5}'
        self.assertEqual(
            self.message(CONSENT, 66, **facts), head(CONSENT, 66) + sender + query + identity
        )
        self.assertEqual(self.message(DENIED, 66, **facts), head(DENIED, 66) + sender + identity)
        self.assertEqual(self.message(CONSENT, 65, **facts), head(CONSENT, 65) + identity)
        self.assertEqual(self.message(CONSENT, 64, **facts), head(CONSENT, 64))
        self.assertEqual(self.message(CONSENT, 66), head(CONSENT, 66))
        self.assertEqual(self.message(CONSENT, 65), head(CONSENT, 65))


class Observed(Base):
    def setUp(self):
        super().setUp()
        self.receiver = mock.Mock(returncode=None)
        self.group = SimpleNamespace(process=self.receiver, reaped=False)
        self.group.observe_exit = lambda: None

    def failed(self, control=CONSENT, confined=None):
        children = self.children(1)
        children.groups = {self.receiver: self.group}
        options = {} if confined is None else {"confined": confined}
        err = io.StringIO()
        with (
            contextlib.redirect_stderr(err),
            mock.patch.object(probe, "run_appleevent_sender", self.refuse),
        ):
            with self.assertRaisesRegex(probe.AdmissionError, "^primary$"):
                probe.run_appleevent_sender_observed(
                    children, ["s"], control, receiver=self.receiver, group=self.group, **options
                )
        prefix = "Owned AppleEvent receiver after failed sender: "
        line = err.getvalue()
        self.assertTrue(line.startswith(prefix), line)
        return line[len(prefix) :]

    def refuse(self, children, arguments, control, *, confined):
        self.confined = confined
        raise probe.AdmissionError("primary")

    def line(self, control, state, **facts):
        fact = {"schema": 1, "control": control, "state": state, **facts}
        return json.dumps(fact, sort_keys=True) + "\n"

    def test_the_send_is_unconfined_unless_asked(self):
        self.failed()
        self.assertFalse(self.confined)
        self.failed(confined=True)
        self.assertTrue(self.confined)

    def test_a_live_receiver_is_reported_without_a_terminal(self):
        for control in (CONSENT, REMOVAL, DENIED):
            self.assertEqual(self.failed(control), self.line(control, "no-terminal-observation"))

    def test_an_unknown_control_is_not_published(self):
        self.assertEqual(self.failed("secret"), self.line("unadmitted", "unavailable"))
        self.assertEqual(self.failed(None), self.line("unadmitted", "unavailable"))

    def test_a_lost_reservation_reports_nothing_about_the_receiver(self):
        for name in ("reaped", "returncode", "process"):
            with self.subTest(name=name):
                self.setUp()
                if name == "reaped":
                    self.group.reaped = True
                elif name == "returncode":
                    self.receiver.returncode = 0
                else:
                    self.group.process = mock.Mock()
                self.assertEqual(self.failed(), self.line(CONSENT, "unavailable"))

    def test_a_terminal_receiver_is_reported_with_its_native_facts(self):
        self.group.observe_exit = lambda: object()
        terminal = {
            "si_code": os.CLD_EXITED,
            "si_status": 65,
            "stderr_phase": "none",
            "stderr_osstatus": None,
            "si_pid": 1,
        }
        with mock.patch.object(probe, "_appleevent_terminal_packet", return_value=terminal):
            line = self.failed()
        del terminal["si_pid"]
        self.assertEqual(line, self.line(CONSENT, "terminal", **terminal))


if __name__ == "__main__":
    unittest.main()

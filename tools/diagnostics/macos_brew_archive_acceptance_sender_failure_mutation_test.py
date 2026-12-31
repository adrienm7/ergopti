#!/usr/bin/env python3
# tools/diagnostics/macos_brew_archive_acceptance_sender_failure_mutation_test.py
"""What is admitted, published and reported when a native sender fails.

The receiver, its group and the evidence owner are fakes; no process starts.
"""

import contextlib
import io
import json
import os
import unittest
from types import SimpleNamespace
from unittest import mock

import macos_brew_archive_acceptance as probe
from macos_brew_archive_acceptance_mutation_support import (
    Temporary,
    done,
    sender,
    terminal,
    unread_error,
)

ROLES = ("unconfined-consent-required", "deny-removal-consent-required", "denied")
CONSENT = ROLES[0]


def failure(**changes):
    packet = {
        "schema": 1,
        "role": CONSENT,
        "sender_observation": "unavailable",
        "sender": None,
        "receiver_observation": "available",
        "receiver_pid": 5,
        "receiver_state": "pending",
        "native_terminal": None,
    }
    packet.update(changes)
    return packet


def denied_sender():
    return unread_error(
        mode=2,
        nonce_read_available=False,
        nonce_read_status=None,
        nonce_size=None,
        nonce_match=None,
    )


def diagnostic(packet):
    return (
        f"Owned AppleEvent outcome admission failed: {packet['send_status']}\n"
        f"Owned AppleEvent sender diagnostic: {json.dumps(packet)}\n"
    )


class Schema(Temporary):
    def admit(self, **changes):
        packet = failure(**changes)
        result = probe._validate_sender_failure(packet)
        self.assertEqual(result, packet)
        self.assertIsNot(result, packet)

    def reject(self, reason, packet=None, **changes):
        self.refuses(reason, probe._validate_sender_failure, packet or failure(**changes))

    def test_every_role_and_receiver_state_that_is_consistent_is_admitted(self):
        for role in ROLES:
            self.admit(role=role)
        self.admit(receiver_pid=1)
        self.admit(receiver_state="terminal", native_terminal=terminal())
        self.admit(receiver_observation="unavailable", receiver_state="unavailable")
        self.admit(sender_observation="unclassified")
        self.admit(sender_observation="available", sender=sender())
        self.admit(role="denied", sender_observation="available", sender=denied_sender())

    def test_the_shape_is_closed(self):
        self.reject("Unadmitted sender failure observation", packet=list(failure()))
        self.reject("Unadmitted sender failure observation", path="/private")

    def test_schema_role_identity_and_availability(self):
        for changes in ({"schema": True}, {"schema": 2}, {"role": "other"}):
            self.reject("Invalid sender failure role", **changes)
        for pid in (0, -1, True, "5"):
            self.reject("Invalid sender receiver identity", receiver_pid=pid)
        for changes in ({"sender_observation": "?"}, {"receiver_observation": "unclassified"}):
            self.reject("Invalid sender failure availability", **changes)

    def test_sender_facts_match_their_role_and_are_never_invented(self):
        available = {"sender_observation": "available"}
        self.reject("Sender mode and role differ", sender=denied_sender(), **available)
        self.reject("Sender mode and role differ", role="denied", sender=sender(), **available)
        self.reject("Unavailable sender facts were invented", sender=sender())

    def test_the_receiver_state_agrees_with_what_was_observed(self):
        self.reject("Invalid pre-retirement receiver state", receiver_state="reaped")
        self.reject("state differ", receiver_state="unavailable")
        self.reject("state differ", receiver_observation="unavailable")
        self.reject("was invented", native_terminal=terminal())
        self.reject(
            "Terminal receiver identity differs",
            receiver_state="terminal",
            native_terminal=terminal(si_pid=6),
        )


class Primary(Exception):
    pass


class Observation(Temporary):
    def setUp(self):
        super().setUp()
        self.receiver = mock.Mock(pid=5, returncode=None)
        self.group = SimpleNamespace(process=self.receiver, reaped=False, observe_exit=lambda: None)
        self.records = []
        self.accepted = True
        self.children = SimpleNamespace(
            groups={self.receiver: self.group}, evidence=SimpleNamespace(record=self.record)
        )
        self.primary = Primary("primary")

    def record(self, phase, **facts):
        self.records.append((phase, facts))
        return self.accepted

    def observe(self, errors=None, role=CONSENT):
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            packet = probe._observe_sender_failure(
                self.children, self.receiver, self.group, role, errors, self.primary
            )
        self.printed = err.getvalue()
        return packet

    def notes(self):
        return getattr(self.primary, "__notes__", [])

    def test_a_pending_receiver_is_recorded_as_refused(self):
        packet = self.observe()
        self.assertEqual(packet, failure())
        self.assertEqual(
            self.records,
            [
                (
                    "appleevent.sender-refusal",
                    {"status": "refused", "groups": [self.group], "sender_failure": packet},
                )
            ],
        )
        self.assertEqual(self.notes(), [])

    def test_the_sender_diagnostic_is_kept_only_for_its_own_mode(self):
        packet = self.observe(diagnostic(sender()))
        self.assertEqual((packet["sender_observation"], packet["sender"]), ("available", sender()))
        packet = self.observe(diagnostic(denied_sender()), role="denied")
        self.assertEqual(packet["sender_observation"], "available")
        for errors, role in (
            (diagnostic(sender()), "denied"),
            (diagnostic(denied_sender()), CONSENT),
        ):
            packet = self.observe(errors, role=role)
            self.assertEqual(
                (packet["sender_observation"], packet["sender"]), ("unclassified", None)
            )

    def test_a_receiver_that_is_no_longer_the_acquired_one_is_unavailable(self):
        unavailable = ("unavailable", "unavailable", None)
        for name in ("groups", "process", "reaped", "returncode"):
            with self.subTest(name=name):
                self.setUp()
                if name == "groups":
                    self.children.groups = {}
                elif name == "process":
                    self.group.process = SimpleNamespace()
                elif name == "reaped":
                    self.group.reaped = True
                else:
                    self.receiver.returncode = 0
                packet = self.observe()
                self.assertEqual(
                    (
                        packet["receiver_observation"],
                        packet["receiver_state"],
                        packet["native_terminal"],
                    ),
                    unavailable,
                )

    def test_a_terminal_capture_that_is_refused_leaves_no_partial_observation(self):
        self.group.observe_exit = lambda: object()
        with mock.patch.object(probe, "_appleevent_terminal_packet", side_effect=OSError):
            packet = self.observe()
        self.assertEqual(
            packet, failure(receiver_observation="unavailable", receiver_state="unavailable")
        )

    def test_without_an_evidence_owner_nothing_is_added_to_the_failure(self):
        self.children = SimpleNamespace(groups={self.receiver: self.group})
        self.observe()
        self.assertEqual(self.notes(), [])

    def test_a_refused_publication_is_noted_on_the_original_failure(self):
        self.accepted = False
        self.observe()
        self.assertEqual(
            self.notes(), ["Owned AppleEvent optional sender observation publication was refused."]
        )

    def test_a_cancellation_is_never_an_optional_refusal(self):
        cancelled = probe.OwnedProcessInterrupted("cancelled")
        with (
            mock.patch.object(probe, "appleevent_sender_identity_frame", side_effect=cancelled),
            self.assertRaises(probe.OwnedProcessInterrupted) as caught,
        ):
            self.observe(diagnostic(sender()))
        self.assertIs(caught.exception, cancelled)
        self.assertEqual(self.records, [], "nothing is published after it")
        self.children.evidence.record = mock.Mock(side_effect=cancelled)
        with self.assertRaises(probe.OwnedProcessInterrupted) as caught:
            self.observe()
        self.assertIs(caught.exception, cancelled)
        self.assertEqual(self.notes(), [])

    def test_an_impossible_receiver_identity_is_refused_even_without_evidence(self):
        self.receiver.pid = 0
        self.children = SimpleNamespace(groups={self.receiver: self.group})
        self.refuses("Invalid sender receiver identity", self.observe)


class Published(Temporary):
    def line(self, **changes):
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            probe._publish_sender_receiver_fact(failure(**changes), Primary())
        return err.getvalue()

    def expect(self, **fact):
        text = json.dumps(fact, sort_keys=True)
        return f"Owned AppleEvent receiver after failed sender: {text}\n"

    def test_each_receiver_state_is_published_under_its_control_name(self):
        base = {"schema": 1, "control": CONSENT}
        self.assertEqual(self.line(), self.expect(**base, state="no-terminal-observation"))
        self.assertEqual(
            self.line(role="denied", receiver_state="unavailable"),
            self.expect(schema=1, control="full-policy-denial", state="unavailable"),
        )
        observed = terminal(si_code=os.CLD_KILLED, si_status=9)
        line = self.line(receiver_state="terminal", native_terminal=observed)
        self.assertEqual(
            line,
            self.expect(
                **base,
                state="terminal",
                si_code=os.CLD_KILLED,
                si_status=9,
                stderr_phase="none",
                stderr_osstatus=None,
            ),
        )
        self.assertTrue(line.index('"control"') < line.index('"schema"') < line.index('"si_code"'))

    def test_a_publication_that_cannot_be_written_is_noted(self):
        primary = Primary()
        with mock.patch("builtins.print", side_effect=OSError):
            probe._publish_sender_receiver_fact(failure(), primary)
        self.assertEqual(
            primary.__notes__,
            ["Owned AppleEvent optional receiver observation publication was refused."],
        )


class Detail(Temporary):
    def detail(self, code, role=CONSENT, facts=None, permission=None, identity=None):
        frame = mock.Mock(return_value=("original", identity or {}))
        with (
            mock.patch.object(probe, "appleevent_sender_identity_frame", frame),
            mock.patch.object(probe, "appleevent_sender_marker_fact", return_value=facts or {}),
            mock.patch.object(
                probe, "appleevent_permission_query_fact", return_value=permission or {}
            ),
        ):
            return probe._sender_refusal_detail(done([], code, "out", "err"), role)

    def test_each_exit_code_keeps_only_its_own_facts(self):
        facts, permission, identity = {"b": 1, "a": 2}, {"d": 3, "c": 4}, {"f": 5, "e": 6}
        given = {"facts": facts, "permission": permission, "identity": identity}
        sender_fact = ', sender_fact={"a": 2, "b": 1}'
        queried = ', permission_query_fact={"c": 4, "d": 3}'
        identified = ', sender_identity_fact={"e": 6, "f": 5}'
        self.assertEqual(self.detail(66, **given), sender_fact + queried + identified)
        self.assertEqual(self.detail(66, role="denied", **given), sender_fact + identified)
        self.assertEqual(self.detail(65, **given), identified)
        for code in (64, 67, 0):
            self.assertEqual(self.detail(code, **given), "")

    def test_absent_facts_add_nothing(self):
        self.assertEqual(self.detail(66), "")
        self.assertEqual(self.detail(65, identity=None), "")


class Run(Temporary):
    def refuse(self, role):
        children = SimpleNamespace(run=lambda *a, **k: done([], 3, "", ""))
        with (
            mock.patch.object(probe, "_sender_refusal_detail", return_value=""),
            mock.patch.object(probe, "_observe_sender_failure"),
        ):
            probe._run_appleevent_sender(children, None, None, role, ["sender"])

    def test_the_refusal_names_the_control(self):
        for role, name in (("denied", "full-policy-denial"), (CONSENT, CONSENT)):
            with self.assertRaisesRegex(probe.AdmissionError, f"exit 3: control={name}$"):
                self.refuse(role)


if __name__ == "__main__":
    unittest.main()

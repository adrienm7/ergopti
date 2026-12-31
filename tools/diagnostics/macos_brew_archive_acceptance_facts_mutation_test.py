#!/usr/bin/env python3
# tools/diagnostics/macos_brew_archive_acceptance_facts_mutation_test.py
"""Which native failure facts may leave the fixture, and which never do.

The captures are temporary private files; no receiver or sender runs.
"""

import json
import os
import unittest
from types import SimpleNamespace
from unittest import mock

import macos_brew_archive_acceptance as probe
from macos_brew_archive_acceptance_mutation_support import Temporary, sender, unread_error

HEAD = "Owned AppleEvent recipient AppKit admission refused "
LABELS = ("regular", "accessory", "prohibited", "unrecognized")
FAILURE = "Owned AppleEvent outcome admission failed: "
RECEIVER = "receiver"


def joint(reason, initial, after, labels=True):
    """The scalar producer's line for two observed policies, 3 meaning unobserved."""
    text = (
        f"{HEAD}(reason {reason}; before {int(initial != 3)}/{initial}; "
        f"after {int(after != 3)}/{after}).\n"
    )
    if labels:
        text += f"APPKIT_POLICY/1 initial={LABELS[initial]} after={LABELS[after]}\n"
    return text.encode("ascii")


class JointPolicy(Temporary):
    def test_each_reason_and_each_policy_label_is_named(self):
        for reason, name in (
            (1, "application-missing"),
            (2, "policy-refused"),
            (3, "policy-unconfirmed"),
        ):
            self.assertEqual(
                probe._appkit_joint_registration_fact(joint(reason, 0, 1, labels=False)),
                {"phase": "appkit-admission", "appkit_reason": name},
            )
        for initial, after in ((0, 1), (1, 2), (2, 3), (3, 0)):
            with self.subTest(initial=initial, after=after):
                self.assertEqual(
                    probe._appkit_joint_registration_fact(joint(2, initial, after)),
                    {
                        "phase": "appkit-admission",
                        "appkit_reason": "policy-refused",
                        "appkit_initial_policy": LABELS[initial],
                        "appkit_after_no_policy": LABELS[after],
                    },
                )

    def test_labels_that_contradict_the_scalars_are_refused(self):
        line = joint(2, 0, 1)
        for value in (
            line.replace(b"initial=regular", b"initial=accessory"),
            line.replace(b"after=accessory", b"after=regular"),
            joint(1, 0, 1),
            line.replace(b"before 1/0", b"before 0/0"),
            line.replace(b"after 1/1", b"after 1/3"),
            b"noise",
        ):
            with self.subTest(value=value):
                self.assertEqual(probe._appkit_joint_registration_fact(value), {})

    def test_only_immutable_capture_bytes_are_read(self):
        line = joint(2, 0, 1)
        self.assertEqual(probe._appkit_joint_registration_fact(bytearray(line)), {})
        self.assertEqual(probe._appkit_joint_registration_fact(line.decode()), {})


class Registration(Temporary):
    def capture(self, content, name="child-1.stderr", folder=None):
        self.root.chmod(0o700)
        path = (folder or self.root) / name
        path.write_bytes(content)
        children = SimpleNamespace(root=self.root, captures={RECEIVER: (None, path)})
        return children, path

    def fact(self, content, **options):
        return probe.appleevent_registration_fact(self.capture(content, **options)[0], RECEIVER)

    LINE = (HEAD + "(reason 2).\n").encode()
    KNOWN = {"phase": "appkit-admission", "appkit_reason": "policy-refused"}

    def test_the_acquired_capture_is_the_only_file_read(self):
        self.assertEqual(self.fact(self.LINE), self.KNOWN)
        (self.root / "elsewhere").mkdir()
        children, _ = self.capture(self.LINE, folder=self.root / "elsewhere")
        self.assertEqual(probe.appleevent_registration_fact(children, RECEIVER), {})

    def test_only_a_numbered_stderr_capture_is_admitted(self):
        for name in ("child-x.stderr", "child-.stderr", "other-1.stderr", "1"):
            with self.subTest(name=name):
                self.assertEqual(self.fact(self.LINE, name=name), {})

    def test_a_capture_reachable_by_a_second_name_is_refused(self):
        children, path = self.capture(self.LINE)
        os.link(path, self.root / "second")
        self.assertEqual(probe.appleevent_registration_fact(children, RECEIVER), {})

    def test_a_capture_owned_by_another_account_is_refused(self):
        children, _ = self.capture(self.LINE)
        real, calls = os.fstat, []

        def foreign_file(descriptor):
            info = real(descriptor)
            calls.append(info)
            if len(calls) == 1:
                return info
            return SimpleNamespace(
                st_mode=info.st_mode,
                st_uid=info.st_uid + 1,
                st_nlink=info.st_nlink,
                st_size=info.st_size,
            )

        with mock.patch.object(probe.os, "fstat", foreign_file):
            self.assertEqual(probe.appleevent_registration_fact(children, RECEIVER), {})

    def test_a_capture_that_changes_size_while_read_is_refused(self):
        children, _ = self.capture(self.LINE + b"x")
        with mock.patch.object(probe.os, "read", return_value=self.LINE):
            self.assertEqual(probe.appleevent_registration_fact(children, RECEIVER), {})

    def test_an_unsupported_host_reports_nothing(self):
        with mock.patch.object(probe, "os", SimpleNamespace()):
            self.assertEqual(probe.appleevent_registration_fact(None, RECEIVER), {})

    def test_a_long_plain_refusal_is_not_a_reason(self):
        line = (
            HEAD + "(reason 2).\nAPPKIT_POLICY/1 initial=unrecognized after=unrecognized\n"
        ).encode()
        expected = {
            **self.KNOWN,
            "appkit_initial_policy": "unrecognized",
            "appkit_after_no_policy": "unrecognized",
        }
        self.assertEqual(self.fact(line), expected if len(line) <= 128 else {})

    def test_a_single_digit_status_is_read(self):
        head = "Owned AppleEvent recipient registration failed: phase=transform-process-type"
        self.assertEqual(
            self.fact(f"{head}, osstatus=-5\n".encode()),
            {"phase": "transform-process-type", "osstatus": -5},
        )

    def test_both_descriptors_are_closed_again(self):
        opened, closed = [], []
        real_open, real_close = os.open, os.close

        def open_(*arguments, **options):
            opened.append(real_open(*arguments, **options))
            return opened[-1]

        def close(descriptor):
            closed.append(descriptor)
            real_close(descriptor)
            raise OSError("a failed release never hides the fact")

        cancelled = probe.OwnedProcessInterrupted("cancelled")
        with (
            mock.patch.object(probe.os, "open", open_),
            mock.patch.object(probe.os, "close", close),
        ):
            self.assertEqual(self.fact(self.LINE), self.KNOWN)
            self.assertEqual(len(opened), 2)
            self.assertEqual(closed, opened[::-1])
            with (
                mock.patch.object(probe.os, "read", side_effect=cancelled),
                self.assertRaises(probe.OwnedProcessInterrupted) as caught,
            ):
                self.fact(self.LINE)
        self.assertIs(caught.exception, cancelled, "a cancellation is no missing fact")
        self.assertEqual(closed[2:], opened[:1:-1])


def outcome(
    phase="reply-read",
    send=0,
    read=-1701,
    length="unobserved",
    match="unobserved",
    error_read=0,
    error_length=4,
    error_value=-1744,
):
    return (
        f"{FAILURE}phase={phase}, send={send}, read={read}, length={length}, match={match}, "
        f"error_read={error_read}, error_length={error_length}, error_value={error_value}\n"
    )


class SenderFacts(Temporary):
    def test_an_unknown_phase_is_never_a_reply(self):
        line = outcome("reply-match", read=0, length=36, match=1)
        self.assertEqual(probe.appleevent_sender_fact(line)["phase"], "reply-match")
        self.assertEqual(probe.appleevent_sender_fact(line.replace("reply-match", "private")), {})

    def test_every_field_is_written_as_key_equals_value(self):
        self.assertEqual(probe.appleevent_sender_fact(outcome().replace("send=", "send:")), {})

    def test_a_marker_snapshot_needs_its_terminating_newline(self):
        line = outcome("reply-match", read=0, length=36, match=1)[:-1] + ", marker1=absent"
        self.assertEqual(
            probe.appleevent_sender_marker_fact(line + "\n")["marker1_snapshot"], "absent"
        )
        self.assertEqual(probe.appleevent_sender_marker_fact(line + "X"), {})


class Combined(Temporary):
    def frame(self, packet=None, line=None):
        packet = packet or sender(send_status=0, nonce_read_status=0)
        line = (
            line
            or outcome("reply-match", read=0, length=36, match=1, error_value=-1708)[:-1]
            + ", marker1=absent\n"
        )
        return (
            f"Owned AppleEvent outcome admission failed: {packet['send_status']}\n"
            f"Owned AppleEvent sender diagnostic: {json.dumps(packet)}\n" + line
        )

    def reject(self, value, message):
        with self.assertRaises(probe.AdmissionError) as caught:
            probe._combined_sender_diagnostic(value)
        self.assertEqual(str(caught.exception), message)

    def test_the_frame_is_bounded_ascii_text_of_three_lines(self):
        self.reject(None, "Combined sender diagnostic is not text")
        self.reject("é", "Combined sender diagnostic is not ASCII")
        self.reject("x" * 1025, "Combined sender diagnostic exceeds its bound")
        self.reject("x" * 1024, "Combined sender diagnostic is not exact")
        self.reject("a\nb\n", "Combined sender diagnostic is not exact")

    def test_both_protocols_must_tell_the_same_send(self):
        packet, facts = probe._combined_sender_diagnostic(self.frame())
        self.assertEqual((packet["mode"], facts["phase"]), (1, "reply-match"))
        self.reject(
            self.frame(
                sender(
                    send_status=-600,
                    nonce_read_available=False,
                    nonce_read_status=None,
                    nonce_size=None,
                    nonce_match=None,
                )
            ),
            "Combined sender status facts differ",
        )
        self.reject(
            self.frame(sender(nonce_read_status=-1, nonce_match=False)),
            "Combined nonce read facts differ",
        )
        self.reject(
            self.frame(sender(nonce_size=35, nonce_match=False)),
            "Combined sender scalar facts differ",
        )

    def test_a_send_without_a_reply_needs_no_nonce_observation(self):
        packet = unread_error(
            send_status=-600,
            nonce_read_available=False,
            nonce_read_status=None,
            nonce_size=None,
            nonce_match=None,
        )
        line = outcome(
            "consent-status",
            send=-600,
            read="unobserved",
            error_read="unobserved",
            error_length="unobserved",
            error_value="unobserved",
        )
        line = line[:-1] + "\n"
        _packet, facts = probe._combined_sender_diagnostic(self.frame(packet, line))
        self.assertIsNone(facts["reply_read_osstatus"])


IDENTITY = dict(
    before=1, after=1, self=1, target=1, self_team=1, target_team=1, team=1, identifier=1, hash=0
)


def identity(**changes):
    values = IDENTITY | changes
    return "OWNED_APPLEEVENT_IDENTITY/1 " + " ".join(f"{k}={v}" for k, v in values.items()) + "\n"


class Identity(Temporary):
    LINE = outcome()

    def split(self, frame, line=None):
        value = (line or self.LINE) + frame
        return value, probe.appleevent_sender_identity_frame(value)

    def refused(test, /, **changes):
        value, result = test.split(identity(**changes))
        test.assertEqual(result, (value, {}), changes)

    def test_equal_teams_are_reported_as_equal(self):
        _value, (line, facts) = self.split(identity())
        self.assertEqual(line, self.LINE)
        self.assertEqual(
            (facts["self_team"], facts["team_equal"], facts["hash_equal"]), (True, True, False)
        )

    def test_a_construction_failure_with_zeros_is_an_admitted_failure(self):
        line = "Owned AppleEvent construction failed: -600\n"
        self.assertEqual(self.split(identity(), line)[1][0], line)

    def test_a_line_that_is_no_admitted_failure_gets_no_identity(self):
        value, result = self.split(identity(), "private path\n")
        self.assertEqual(result, (value, {}))

    def test_contradictory_observations_are_refused(self):
        unobserved = dict(team=-1, identifier=-1, hash=-1)
        self.refused(self=0, self_team=0, **unobserved)
        self.refused(target=0, target_team=0, **unobserved)
        self.refused(self_team=-1, team=-1)
        self.refused(target_team=-1, team=-1)
        self.refused(self=0, self_team=-1, team=-1, hash=-1)
        self.refused(target_team=0)
        self.refused(self_team=0)

    def test_anything_but_bounded_text_is_returned_untouched(self):
        self.assertEqual(probe.appleevent_sender_identity_frame(None), (None, {}))
        self.assertEqual(probe._composed_sender_identity_frame(None), (None, {}))
        self.assertEqual(probe._composed_sender_identity_frame("a\n"), ("a\n", {}))


if __name__ == "__main__":
    unittest.main()

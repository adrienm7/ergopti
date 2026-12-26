# tools/diagnostics/macos/update/tests/macos_brew_archive_acceptance_terminal_mutation_test.py
"""Pin the closed terminal, timeout and sender schemas at their edges."""

import unittest
import os
from types import SimpleNamespace
from unittest import mock

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import macos_brew_archive_acceptance as probe
from macos_brew_archive_acceptance_mutation_support import (
    INT32,
    Temporary,
    terminal,
    sender,
    unread_error,
)


class TerminalSchemaTests(Temporary):
    def admit(self, **changes):
        return probe._validate_appleevent_terminal(terminal(**changes))

    def reject(self, reason="", **changes):
        self.refuses(reason, probe._validate_appleevent_terminal, terminal(**changes))

    def test_a_valid_packet_is_copied(self):
        packet = terminal()
        result = probe._validate_appleevent_terminal(packet)
        self.assertEqual(result, packet)
        self.assertIsNot(result, packet)
        self.refuses("Unadmitted native terminal", probe._validate_appleevent_terminal, [])
        self.reject("Unadmitted native terminal", extra=1)

    def test_numeric_bounds(self):
        self.reject("schema", schema=2)
        self.reject("schema", schema=True)
        self.reject("child", si_pid=0)
        self.reject("child", si_pid=True)
        self.admit(si_pid=1)
        for code in (os.CLD_EXITED, os.CLD_KILLED, os.CLD_DUMPED):
            self.admit(si_code=code)
        self.reject("terminal status", si_code=4)
        self.admit(si_status=0)
        self.admit(si_status=255)
        self.reject("terminal status", si_status=-1)
        self.reject("terminal status", si_status=256)
        self.reject("terminal status", si_status=True)

    def test_capture_facts(self):
        for stream in ("stdout", "stderr"):
            kind = "unclassified" if stream == "stderr" else "none"
            self.admit(**{stream + "_bytes": 4096, "stderr_phase": kind})
            self.reject("capture fact", **{stream + "_bytes": 4097, "stderr_phase": kind})
            self.reject("capture fact", **{stream + "_bytes": -1, "stderr_phase": kind})
            self.reject("capture fact", **{stream + "_sha256": "A" * 64})
            self.reject("capture fact", **{stream + "_sha256": "a" * 63})
        self.reject("observation status", capture_status="other")
        unavailable = dict(
            capture_status="unavailable",
            stdout_bytes=None,
            stderr_bytes=None,
            stdout_sha256=None,
            stderr_sha256=None,
            stderr_phase="unavailable",
        )
        self.admit(**unavailable)
        for key in ("stdout_bytes", "stdout_sha256", "stderr_bytes", "stderr_sha256"):
            self.reject("invented bytes", **{**unavailable, key: 0})
        self.reject("phase differs", **{**unavailable, "stderr_phase": "none"})
        self.reject("phase differs", stderr_phase="unavailable")
        self.reject("Unadmitted native terminal phase", stderr_phase="secret")
        self.reject("Absent stderr", stderr_bytes=1)

    def test_osstatus_belongs_only_to_classified_phases(self):
        for phase in (
            "registration",
            "registration-current-process",
            "registration-transform",
            "handler",
            "receipt",
            "dispatch",
        ):
            self.admit(stderr_phase=phase, stderr_bytes=1, stderr_osstatus=-INT32)
            self.admit(stderr_phase=phase, stderr_bytes=1, stderr_osstatus=INT32 - 1)
            for bad in (None, -INT32 - 1, INT32, True):
                self.reject("OSStatus", stderr_phase=phase, stderr_bytes=1, stderr_osstatus=bad)
        self.reject("OSStatus", stderr_phase="unclassified", stderr_bytes=1, stderr_osstatus=0)

    def test_appkit_observation(self):
        def policy(**changes):
            value = {
                "reason": 1,
                "before_available": True,
                "before_policy": 0,
                "after_available": False,
                "after_policy": 3,
            }
            value.update(changes)
            return dict(appkit_policy=value, stderr_phase="appkit-policy", stderr_bytes=1)

        self.admit(**policy())
        self.admit(**policy(reason=3, before_policy=2, after_available=True, after_policy=1))
        for changes in ({"reason": 0}, {"reason": 4}, {"reason": True}, {"extra": 1}):
            self.reject("AppKit policy observation", **policy(**changes))
        for stage in ("before", "after"):
            for available, value in ((True, 3), (False, 0), (1, 1), (True, True), (True, -1)):
                self.reject(
                    "invented state",
                    **policy(**{stage + "_available": available, stage + "_policy": value}),
                )
        self.reject("phase differ", stderr_phase="appkit-policy", stderr_bytes=1)
        self.reject("phase differ", **{**policy(), "stderr_phase": "unclassified"})


class TerminalPacketTests(Temporary):
    def packet(self, stderr, stdout=b"", code=None, status=65, **observed):
        receiver = mock.Mock(pid=9, returncode=None)
        group = SimpleNamespace(process=receiver, reaped=False)
        children = SimpleNamespace(groups={receiver: group})
        observation = SimpleNamespace(si_pid=9, si_code=code or os.CLD_EXITED, si_status=status)
        with mock.patch.object(probe, "_appleevent_capture", return_value=(stdout, stderr)):
            return probe._appleevent_terminal_packet(children, receiver, group, observation)

    def test_every_fixed_line_maps_to_its_phase(self):
        for words, phase in (
            ("recipient registration", "registration"),
            ("recipient current-process registration", "registration-current-process"),
            ("recipient transform registration", "registration-transform"),
            ("handler admission", "handler"),
            ("receipt", "receipt"),
            ("dispatch", "dispatch"),
        ):
            for status in (-INT32, INT32 - 1):
                packet = self.packet(f"Owned AppleEvent {words} failed: {status}\n".encode())
                self.assertEqual(
                    (packet["stderr_phase"], packet["stderr_osstatus"]), (phase, status)
                )
        packet = self.packet(b"Owned AppleEvent dispatch failed: -2147483649\n")
        self.assertEqual(packet["stderr_phase"], "unclassified")

    def test_phase_qualified_registration_lines(self):
        head = "Owned AppleEvent recipient registration failed: phase="
        for name, phase in (
            ("get-current-process", "registration-current-process"),
            ("transform-process-type", "registration-transform"),
        ):
            for status in (-INT32, INT32 - 1, -50):
                packet = self.packet(f"{head}{name}, osstatus={status}\n".encode())
                self.assertEqual(
                    (packet["stderr_phase"], packet["stderr_osstatus"]), (phase, status)
                )
            for bad in ("-050", "2147483648"):
                packet = self.packet(f"{head}{name}, osstatus={bad}\n".encode())
                self.assertEqual(packet["stderr_phase"], "unclassified")

    def test_empty_stderr_and_sizes(self):
        packet = self.packet(b"", stdout=b"xy")
        self.assertEqual(
            (packet["stderr_phase"], packet["stdout_bytes"], packet["stderr_bytes"]), ("none", 2, 0)
        )
        self.assertNotIn("appkit_policy", packet)
        packet = self.packet(b"p" * 4096, stdout=b"q" * 4096)
        self.assertEqual(packet["capture_status"], "available")
        for stdout, stderr in (
            (b"q" * 4097, b""),
            (b"", b"p" * 4097),
            ("text", b""),
            (b"", "text"),
        ):
            packet = self.packet(stderr, stdout=stdout)
            self.assertEqual(packet["capture_status"], "unavailable")
            self.assertEqual(packet["stderr_phase"], "unavailable")

    def test_foreign_reservations_are_refused(self):
        receiver = mock.Mock(pid=9, returncode=None)
        group = SimpleNamespace(process=receiver, reaped=False)
        children = SimpleNamespace(groups={receiver: group})
        good = dict(si_pid=9, si_code=os.CLD_EXITED, si_status=0)

        def check(group_=group, **observed):
            self.refuses(
                "exact unreaped receiver",
                probe._appleevent_terminal_packet,
                children,
                receiver,
                group_,
                SimpleNamespace(**{**good, **observed}),
            )

        for changes in (
            {"si_pid": 8},
            {"si_code": 4},
            {"si_status": 256},
            {"si_status": -1},
            {"si_pid": True},
        ):
            check(**changes)
        check(group_=SimpleNamespace(process=receiver, reaped=False))
        group.reaped = True
        check()
        group.reaped = False
        receiver.returncode = 0
        check()


class TimeoutSchemaTests(Temporary):
    def packet(self, **changes):
        value = {
            "schema": 1,
            "budget_seconds": 180,
            "started_ns": 0,
            "expired_ns": 5,
            "spent_ns": 5,
        }
        value.update(changes)
        return value

    def test_bounds(self):
        check = probe._validate_command_timeout
        self.assertEqual(check(self.packet()), self.packet())
        self.assertTrue(check(self.packet(budget_seconds=0.5)))
        self.assertTrue(check(self.packet(expired_ns=0, spent_ns=0)))
        top = 2**64 - 1
        self.assertTrue(check(self.packet(started_ns=top, expired_ns=top, spent_ns=0)))
        for changes in (
            {"budget_seconds": 0},
            {"budget_seconds": 181},
            {"budget_seconds": True},
            {"schema": 2},
            {"started_ns": -1, "spent_ns": 6},
            {"expired_ns": 2**64, "spent_ns": 2**64},
            {"started_ns": 6, "spent_ns": 0},
            {"spent_ns": 4},
            {"extra": 1},
        ):
            self.refuses("timeout", check, self.packet(**changes))


class SenderSchemaTests(Temporary):
    def reject(self, packet, reason=""):
        self.refuses(reason, probe._validate_appleevent_sender, packet)

    def test_valid_packets_are_copied(self):
        for packet in (
            sender(),
            unread_error(),
            sender(
                mode=2,
                nonce_read_available=False,
                nonce_read_status=None,
                nonce_size=None,
                nonce_match=None,
            ),
        ):
            result = probe._validate_appleevent_sender(packet)
            self.assertEqual(result, packet)
            self.assertIsNot(result, packet)

    def test_shape_and_scalar_bounds(self):
        self.reject([], "Unadmitted sender")
        self.reject(dict(sender(), extra=1), "Unadmitted sender")
        self.reject(sender(schema=2), "schema")
        self.reject(sender(mode=3), "mode")
        self.reject(sender(mode=True), "mode")
        for bad in (-INT32 - 1, INT32, True):
            self.reject(
                unread_error(
                    send_status=bad,
                    nonce_read_available=False,
                    nonce_read_status=None,
                    nonce_size=None,
                    nonce_match=None,
                ),
                "native status",
            )
        for good in (-INT32, INT32 - 1):
            probe._validate_appleevent_sender(
                unread_error(
                    send_status=good,
                    nonce_read_available=False,
                    nonce_read_status=None,
                    nonce_size=None,
                    nonce_match=None,
                )
            )
        for bad in (-1, 2**32, True):
            self.reject(sender(reply_type=bad), "reply type")
        probe._validate_appleevent_sender(sender(reply_type=0))
        probe._validate_appleevent_sender(sender(reply_type=2**32 - 1))

    def test_observation_availability(self):
        self.reject(sender(nonce_read_available=1), "availability")
        for bad in (-INT32 - 1, INT32, None):
            self.reject(sender(nonce_read_status=bad, nonce_match=False), "status was invented")
        probe._validate_appleevent_sender(sender(nonce_read_status=-INT32, nonce_match=False))
        probe._validate_appleevent_sender(sender(nonce_read_status=INT32 - 1, nonce_match=False))
        probe._validate_appleevent_sender(sender(nonce_size=4096, nonce_match=False))
        probe._validate_appleevent_sender(sender(nonce_size=0, nonce_match=False))
        for bad in (-1, 4097, True):
            self.reject(sender(nonce_size=bad, nonce_match=False), "parameter size")
        self.reject(
            unread_error(
                nonce_read_available=False, nonce_read_status=0, nonce_size=None, nonce_match=None
            ),
            "status was invented",
        )
        self.reject(
            unread_error(
                nonce_read_available=False, nonce_read_status=None, nonce_size=1, nonce_match=None
            ),
            "parameter size",
        )
        self.reject(
            unread_error(
                nonce_read_available=False,
                nonce_read_status=None,
                nonce_size=None,
                nonce_match=False,
            ),
            "nonce observation was invented",
        )
        self.reject(sender(nonce_match=None), "nonce observation was invented")

    def test_nonce_needs_a_successful_direct_send(self):
        self.reject(sender(mode=2), "original execution")
        self.reject(sender(send_status=-1), "original execution")
        self.reject(sender(nonce_size=35), "nonce match")
        self.reject(sender(nonce_read_status=-1), "nonce match")

    def test_error_parameter(self):
        for bad in (-1, 2**32, None):
            self.reject(
                sender(error_type=bad, error_available=False, error_number=None), "error type"
            )
        probe._validate_appleevent_sender(
            sender(error_type=0, error_available=False, error_number=None)
        )
        probe._validate_appleevent_sender(
            sender(error_type=2**32 - 1, error_available=False, error_number=None)
        )
        self.reject(unread_error(nonce_read_available=True) | {"error_type": 0}, "error type")
        self.reject(sender(error_available=1), "error availability")
        for changes in ({"error_read_status": 1}, {"error_type": 1}, {"error_size": 2}):
            self.reject(sender(**changes), "type or size differs")
            probe._validate_appleevent_sender(
                sender(error_available=False, error_number=None, **changes)
            )
        self.reject(sender(error_available=False, error_number=None), "type or size differs")
        for bad in (-INT32 - 1, INT32, None, True):
            self.reject(sender(error_number=bad), "error was invented")
        probe._validate_appleevent_sender(sender(error_number=-INT32))
        probe._validate_appleevent_sender(sender(error_number=INT32 - 1))
        self.reject(sender(error_type=1, error_available=False), "error was invented")


if __name__ == "__main__":
    unittest.main()

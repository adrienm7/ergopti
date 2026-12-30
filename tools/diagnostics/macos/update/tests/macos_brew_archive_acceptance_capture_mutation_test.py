#!/usr/bin/env python3
# tools/diagnostics/macos/update/tests/macos_brew_archive_acceptance_capture_mutation_test.py
"""What the run accepts as the exact output of a native receiver it owns.

The captures are temporary regular files; reads are intercepted to model a file
that changes while it is observed.
"""

import os
import unittest
from types import SimpleNamespace
from unittest import mock
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_brew_archive_acceptance as probe
from macos_brew_archive_acceptance_mutation_support import INT32, Temporary, terminal

RECEIVER = "receiver"


class Capture(Temporary):
    def setUp(self):
        super().setUp()
        self.paths = [self.root / "out", self.root / "err"]
        self.write(b"out", b"")

    def write(self, *contents):
        for path, content in zip(self.paths, contents, strict=True):
            path.write_bytes(content)
        identities = [(p.stat().st_dev, p.stat().st_ino) for p in self.paths]
        self.children = SimpleNamespace(
            root=self.root,
            captures={RECEIVER: list(self.paths)},
            capture_identities={RECEIVER: identities},
        )

    def capture(self):
        return probe._appleevent_capture(self.children, RECEIVER)

    def reading(self, reader):
        with mock.patch.object(probe.os, "read", reader):
            return self.capture()

    def test_both_streams_are_returned_byte_for_byte(self):
        self.assertEqual(self.capture(), (b"out", b""))

    def test_a_capture_delivered_in_pieces_is_joined_without_a_separator(self):
        self.write(b"output", b"")
        real = os.read
        self.assertEqual(
            self.reading(lambda descriptor, size: real(descriptor, min(size, 2))),
            (b"output", b""),
        )

    def test_a_capture_list_that_does_not_match_its_identities_is_refused(self):
        self.children.captures[RECEIVER].append(self.paths[0])
        with self.assertRaises(ValueError):
            self.capture()

    def test_a_capture_that_grows_past_its_bound_while_read_is_refused(self):
        requested = []

        def endless(_descriptor, size):
            requested.append(size)
            return b"x" * size

        self.refuses("exceeded its bound", self.reading, endless)
        self.assertEqual(requested, [4097])

    def test_each_read_asks_for_at_most_one_byte_past_the_bound(self):
        requested = []
        real = os.read

        def watched(descriptor, size):
            requested.append(size)
            return real(descriptor, size)

        self.reading(watched)
        self.assertEqual(requested[:2], [4097, 4094])

    def test_a_capture_appended_to_after_its_bytes_were_read_is_refused(self):
        real = os.read

        def append_after(descriptor, size):
            chunk = real(descriptor, size)
            if not chunk:
                with self.paths[0].open("ab") as stream:
                    stream.write(b"more")
            return chunk

        self.refuses("changed during observation", self.reading, append_after)


class Packet(Temporary):
    def packet(self, stderr, status=65):
        receiver = mock.Mock(pid=9, returncode=None)
        group = SimpleNamespace(process=receiver, reaped=False)
        children = SimpleNamespace(groups={receiver: group})
        observation = SimpleNamespace(si_pid=9, si_code=os.CLD_EXITED, si_status=status)
        with mock.patch.object(probe, "_appleevent_capture", return_value=(b"", stderr)):
            return probe._appleevent_terminal_packet(children, receiver, group, observation)

    def test_every_exit_status_of_a_byte_is_accepted(self):
        for status in (0, 255):
            self.assertEqual(self.packet(b"", status)["si_status"], status)

    def test_a_status_outside_int32_is_not_classified(self):
        head = "Owned AppleEvent recipient registration failed: phase=transform-process-type"
        for text in (
            f"Owned AppleEvent receipt failed: {INT32}\n",
            f"Owned AppleEvent receipt failed: {-INT32 - 1}\n",
            f"{head}, osstatus={-INT32 - 1}\n",
            f"{head}, osstatus={INT32}\n",
        ):
            with self.subTest(text=text):
                self.assertEqual(self.packet(text.encode())["stderr_phase"], "unclassified")

    def test_an_unadmitted_policy_block_leaves_the_refusal_unclassified(self):
        refusal = (
            b"Owned AppleEvent recipient AppKit admission refused "
            b"(reason 1; before 1/0; after 0/3).\n"
        )
        self.assertEqual(self.packet(refusal)["stderr_phase"], "appkit-policy")
        with mock.patch.object(probe, "_appkit_joint_registration_fact", return_value={}):
            packet = self.packet(refusal + b"APPKIT_POLICY/1 unadmitted\n")
        self.assertEqual(packet["stderr_phase"], "unclassified")

    def test_a_policy_fact_does_not_open_the_schema_to_other_fields(self):
        policy = {
            "reason": 1,
            "before_available": True,
            "before_policy": 0,
            "after_available": False,
            "after_policy": 3,
        }
        packet = terminal(appkit_policy=policy, stderr_phase="appkit-policy", stderr_bytes=1)
        probe._validate_appleevent_terminal(packet)
        self.refuses(
            "Unadmitted native terminal fact",
            probe._validate_appleevent_terminal,
            packet | {"path": "/private"},
        )


if __name__ == "__main__":
    unittest.main()

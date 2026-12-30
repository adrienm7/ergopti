#!/usr/bin/env python3
# tools/diagnostics/macos/update/tests/macos_brew_archive_acceptance_boundary_mutation_test.py
"""The AppleEvent sandbox boundary run over a fake receiver and fake senders.

No compiler, signature or event is real: these pin what the boundary builds,
waits for and refuses.
"""

import sys
from pathlib import Path
import os
import plistlib
import unittest
import uuid
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_brew_archive_acceptance as probe
from macos_brew_archive_acceptance_mutation_support import Temporary, done

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (generated projection)

NONCE = uuid.UUID(int=7)
DENY = "(deny appleevent-send)\n"
CONTROLS = (
    "native_appkit_registration_controls=6\nnative_private_appleevent_controls=1\n"
    "native_sender_registration_controls=6\nnative_sender_identity_controls=7\n"
)
FLAGS = ["-std=c11", "-O2", "-fobjc-arc"]
for _framework in ("ApplicationServices", "Carbon", "AppKit", "Security"):
    FLAGS += ["-framework", _framework]


class Base(Temporary):
    def setUp(self):
        super().setUp()
        self.runs = []
        self.roles = []
        self.now = 0.0
        self.sleeps = []
        self.ready_after = 0.0
        self.ready = self.write_ready
        self.exit = None
        self.settles = True
        self.records = []
        (self.root / "sandbox.sb").write_text("(version 1)\n" + DENY)
        self.receiver = mock.Mock(pid=41)
        self.group = SimpleNamespace(observe_exit=lambda: self.exit, reaped=False)
        self.children = SimpleNamespace(
            root=self.root,
            run=self.run_child,
            start=self.start,
            settle=self.settle,
            groups={self.receiver: self.group},
            active=[self.receiver],
            evidence=SimpleNamespace(record=lambda *a, **k: self.records.append((a, k))),
        )

    def run_child(self, command, **options):
        self.runs.append((command, options))
        if command == [str(self.root / "native-appleevent-registration-test")]:
            return done(command, 0, CONTROLS, "")
        return done(command, 0, "", "")

    def start(self, command):
        self.started = command
        return self.receiver

    def write_ready(self):
        (self.root / "appleevent-ready").write_bytes(f"41\n{NONCE}\n".encode())

    def sleep(self, seconds):
        self.sleeps.append(seconds)
        self.now += seconds
        if self.ready and self.now >= self.ready_after:
            self.ready()

    def settle(self, process):
        self.group.reaped = self.settles

    def sender(self, children, receiver, group, role, arguments, *, confined=False):
        self.roles.append((role, arguments, confined))
        status = -1743 if role == "denied" else -1744
        return done(arguments, 0, f"native_appleevent_status={status}\n", "")

    def admit(self):
        self.repository = self.root / "repository"
        clock = SimpleNamespace(monotonic=lambda: self.now, sleep=self.sleep)
        if self.ready and self.ready_after == 0.0:
            self.ready()
        with (
            mock.patch.object(probe, "native_compiler", return_value=["clang"]),
            mock.patch.object(probe.uuid, "uuid4", return_value=NONCE),
            mock.patch.object(probe, "time", clock),
            mock.patch.object(probe, "_run_appleevent_sender", self.sender),
            mock.patch.object(probe, "DENIED_STATUSES", (-1743,)),
        ):
            return probe._admit_appleevent_boundary(self.children, self.repository)


class Boundary(Base):
    def test_the_three_controls_admit_the_boundary_and_retire_the_receiver(self):
        self.assertEqual(
            self.admit(),
            {
                "unconfined_status": -1744,
                "deny_removal_status": -1744,
                "denied_status": -1743,
                "delivered_events": 0,
                "receiver_retired": True,
            },
        )
        app = self.root / "OwnedAppleEvent.app"
        probe_binary = str(app / "Contents/MacOS/owned-probe")
        removed = self.root / "sandbox-appleevent-removed.sb"
        sender = [probe_binary, "sender", "41", str(NONCE)]
        self.assertEqual(
            self.roles,
            [
                ("unconfined-consent-required", sender + ["consent-required"], False),
                (
                    "deny-removal-consent-required",
                    ["/usr/bin/sandbox-exec", "-f", str(removed), *sender, "consent-required"],
                    False,
                ),
                ("denied", sender + ["denied"], True),
            ],
        )
        self.assertEqual(removed.read_text(), "(version 1)\n")
        self.assertEqual(self.children.active, [])

    def test_the_owned_images_are_compiled_signed_and_verified_confined(self):
        self.admit()
        app = self.root / "OwnedAppleEvent.app"
        registration = self.root / "native-appleevent-registration-test"
        sources = self.repository / rel("tools", "diagnostics")
        binary = str(app / "Contents/MacOS/owned-probe")
        confined = {"confined": True}
        self.assertEqual(
            self.runs,
            [
                (
                    [
                        "clang",
                        *FLAGS,
                        str(sources / "macos/apple-events/native_appleevent_registration_test.m"),
                    ]
                    + ["-o", str(registration)],
                    confined,
                ),
                ([str(registration)], confined),
                (
                    [
                        "clang",
                        *FLAGS,
                        str(sources / "macos/apple-events/native_appleevent_probe_pair.m"),
                    ]
                    + ["-o", binary],
                    confined,
                ),
                (["/usr/bin/codesign", "--force", "--sign", "-", str(app)], confined),
                (["/usr/bin/codesign", "--verify", "--deep", "--strict", str(app)], confined),
            ],
        )
        self.assertEqual(
            plistlib.loads((app / "Contents/Info.plist").read_bytes()),
            {
                "CFBundleIdentifier": f"com.ergopti.private.appleevent.{NONCE}",
                "CFBundleName": "Owned AppleEvent sandbox admission",
                "CFBundleExecutable": "owned-probe",
                "CFBundlePackageType": "APPL",
                "LSUIElement": True,
                "NSAppleEventsUsageDescription": "Private native sandbox delivery admission.",
            },
        )


class Readiness(Base):
    def test_a_late_receipt_is_waited_for_in_short_steps(self):
        self.ready_after = 0.1
        self.admit()
        self.assertEqual(set(self.sleeps), {0.02})

    def test_the_receiver_has_ten_seconds(self):
        self.ready = None
        self.sleep = self.long_step
        self.refuses("did not acknowledge readiness", self.admit)
        self.assertEqual(self.sleeps, [5.0, 5.0])

    def long_step(self, requested):
        self.sleeps.append(5.0)
        self.now += 5.0

    def test_a_receipt_that_is_not_an_ordinary_file_is_refused(self):
        def linked():
            target = self.root / "elsewhere"
            target.write_bytes(f"41\n{NONCE}\n".encode())
            (self.root / "appleevent-ready").symlink_to(target)

        def folder():
            (self.root / "appleevent-ready").mkdir()

        for make in (linked, folder):
            with self.subTest(make=make.__name__):
                self.setUp()
                self.ready = make
                self.refuses("not an ordinary private file", self.admit)
                self.assertEqual(self.roles, [])


class Refusals(Base):
    def test_the_policy_must_hold_exactly_one_denial(self):
        for text in ("(version 1)\n", DENY + DENY):
            with self.subTest(text=text):
                self.setUp()
                (self.root / "sandbox.sb").write_text(text)
                self.refuses("exactly one AppleEvent denial", self.admit)
                self.assertEqual(self.roles, [])

    def test_a_receiver_that_exited_is_recorded_as_refused(self):
        self.exit = SimpleNamespace(si_code=os.CLD_EXITED, si_status=1)
        with mock.patch.object(probe, "_appleevent_terminal_packet", return_value={"t": 1}):
            self.refuses("no longer live: checkpoint=readiness", self.admit)
        self.assertEqual(
            self.records,
            [
                (
                    ("appleevent.receiver-exit",),
                    {"status": "refused", "groups": [self.group], "native_terminal": {"t": 1}},
                )
            ],
        )

    def test_a_receiver_that_is_not_reaped_keeps_its_ownership(self):
        self.settles = False
        self.refuses("retirement remains incomplete", self.admit)
        self.assertEqual(self.children.active, [self.receiver])


if __name__ == "__main__":
    unittest.main()

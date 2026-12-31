# tools/build/remap-runtime/tests/build/sink/remap_runtime_build_sink_between_commands_mutation_test.py
"""Nothing that moved goes unanswered, before the next command or after a failed one.

Covers: BeforeTheNextCommand, AfterAFailedCommand.
"""

import contextlib
import os
import unittest
from unittest.mock import patch
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "signing"))
from remap_runtime_build_signing_mutation_support import BUILD, CLI, SigningCase
from remap_runtime_build_sink_checks_mutation_test import Clock


class Case(SigningCase):
    def patched(self, owner, name, replacement):
        patcher = patch.object(owner, name, replacement)
        self.addCleanup(patcher.stop)
        patcher.start()

    def changes(self):
        """One change per thing a check looks at, with the refusal it earns."""
        return (
            (
                "input",
                "source_identity",
                lambda: (self.source_root / "input.txt").write_bytes(b"edited"),
            ),
            (
                "unsigned copy",
                "identity_changed",
                lambda: (self.owner / ".unsigned-runtime-preparation" / CLI).write_bytes(b"x"),
            ),
            ("keychain", "identity_changed", lambda: self.keychain.chmod(0o644)),
            ("signed tree", "signed_content", lambda: self.rewrite(CLI)),
            (
                "verification folder",
                "signature_leaf",
                lambda: (self.work / "unknown").write_bytes(b"x"),
            ),
        )


class BeforeTheNextCommand(Case):
    def test_a_change_after_a_command_was_judged_stops_the_next_one(self):
        for name, code, change in self.changes():
            with self.subTest(changed=name):
                self.setUp()
                usual, done = BUILD._ordinary, []

                # The command's output is read once everything after it was judged.
                def reading(path, *arguments, **keywords):
                    row = usual(path, *arguments, **keywords)
                    if not done and path.name == "signing_identity.stdout":
                        done.append(True)
                        change()
                    return row

                with patch.object(BUILD, "_ordinary", reading):
                    self.refused(code)
                self.assertEqual([call[0] for call in self.calls], ["signing_identity"])

    def test_no_command_starts_when_the_time_ran_out_in_the_last_listing(self):
        clock, usual, listed = Clock(), os.scandir, []

        @contextlib.contextmanager
        def ending_late(path):
            def rows(entries):
                yield from entries
                listed.append(True)
                # The second listing is the one right before the first command.
                if len(listed) == 2:
                    clock.expire()

            with usual(path) as entries:
                yield rows(entries) if path == self.work else entries

        self.patched(BUILD.time, "monotonic", clock)
        self.patched(BUILD.os, "scandir", ending_late)
        self.refused("deadline")
        self.assertEqual(self.calls, [])


class AfterAFailedCommand(Case):
    def fail(self):
        raise BUILD.BASE.NativeBuildError("command_failed", "The tool failed")

    def test_what_a_failed_command_moved_is_still_named(self):
        for name, code, change in self.changes():
            with self.subTest(changed=name):
                self.setUp()

                def broken():
                    change()
                    self.fail()

                self.hooks["signing_0_0_verify"] = broken
                self.refused(code)

    def test_a_failed_command_past_its_time_is_a_deadline_refusal(self):
        clock, usual, failed = Clock(), os.scandir, []

        @contextlib.contextmanager
        def ending_late(path):
            def rows(entries):
                yield from entries
                clock.expire()

            with usual(path) as entries:
                yield rows(entries) if failed and path == self.work else entries

        def broken():
            failed.append(True)
            self.fail()

        self.hooks["signing_0_0_verify"] = broken
        self.patched(BUILD.time, "monotonic", clock)
        self.patched(BUILD.os, "scandir", ending_late)
        self.refused("deadline")


if __name__ == "__main__":
    unittest.main()

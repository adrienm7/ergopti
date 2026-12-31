# tools/build/remap-runtime/tests/build/sink/remap_runtime_build_sink_private_copy_mutation_test.py
"""The private copy stays private and writes nothing once a reason to stop exists.

Covers: Credentials, Privacy, Deadline, Custody.
"""

import contextlib
import os
import stat
import unittest
from unittest.mock import patch
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "signing"))
from remap_runtime_build_signing_mutation_support import BUILD, CLI, CORE_RESOURCE, SigningCase, put
from remap_runtime_build_sink_checks_mutation_test import Clock


class Case(SigningCase):
    def patched(self, owner, name, replacement):
        patcher = patch.object(owner, name, replacement)
        self.addCleanup(patcher.stop)
        patcher.start()

    def files(self):
        return [path for path in self.tree.rglob("*") if path.is_file()]

    def folders(self):
        return [path for path in self.tree.rglob("*") if path.is_dir()]

    def opened_folder_of_the_copy(self, descriptor):
        """Whether the descriptor is a folder of the signed copy, not of the unsigned one."""
        return self.tree.is_dir() and os.fstat(descriptor).st_ino in {
            path.stat().st_ino for path in self.folders()
        }

    def folders_of_the_copy(self):
        """As many as the retained unsigned copy holds."""
        unsigned = self.owner / ".unsigned-runtime-preparation"
        return len([path for path in unsigned.rglob("*") if path.is_dir()])


class Credentials(Case):
    def test_a_keychain_removed_while_it_is_judged_creates_nothing(self):
        sha1 = BUILD.hashlib.sha1

        def vanishing(data):
            self.keychain.unlink()
            return sha1(data)

        self.patched(BUILD.hashlib, "sha1", vanishing)
        self.refused("signing_credentials")
        self.assertFalse(self.tree.exists())

    def test_a_keychain_of_one_byte_is_admitted(self):
        put(self.keychain, b"k", 0o600)
        self.assertEqual(self.sign().signing.status, "prepared_signed_snapshot", self.log)

    def test_the_folders_above_a_keychain_are_no_longer_read_once_the_time_is_up(self):
        clock, after = Clock(), []
        root, usual = os.stat("/").st_ino, BUILD._directory_identity

        def identity(info):
            if clock.late:
                after.append(info.st_ino)
            elif info.st_ino == root:
                clock.expire()
            return usual(info)

        self.patched(BUILD.time, "monotonic", clock)
        self.patched(BUILD, "_directory_identity", identity)
        self.refused("deadline")
        self.assertEqual(after, [])


class Privacy(Case):
    def test_the_two_working_roots_stay_private(self):
        self.assertEqual(self.sign().signing.status, "prepared_signed_snapshot", self.log)
        for root in (self.tree, self.work):
            self.assertEqual(stat.S_IMODE(root.stat().st_mode), 0o700, root.name)

    def test_a_copied_folder_is_private_until_it_is_opened(self):
        usual, modes = os.open, []

        def opening(path, flags, *rest, **keywords):
            if flags & os.O_DIRECTORY and self.tree in getattr(path, "parents", ()):
                if not modes or path not in [seen for seen, _ in modes]:
                    modes.append((path, stat.S_IMODE(path.stat().st_mode)))
            return usual(path, flags, *rest, **keywords)

        self.patched(BUILD.os, "open", opening)
        self.sign()
        self.assertTrue(modes)
        self.assertEqual({mode for _, mode in modes}, {0o700})


class Deadline(Case):
    def expiring_after_the_check(self, number, change=lambda: None):
        """Let the time run out as one check of the unsigned copy returns."""
        clock, load, seen = Clock(), BUILD._load_artifact, []

        def loading(*arguments):
            module = load(*arguments)
            scope = module._unsigned_handoff_scope

            @contextlib.contextmanager
            def watched(*inner):
                with scope(*inner) as live:

                    class Live:
                        outcome = live.outcome
                        members = staticmethod(live.members)

                        def current(_):
                            live.current()
                            seen.append(True)
                            if len(seen) == number(live):
                                clock.expire()
                                change()

                    yield Live()

            module._unsigned_handoff_scope = watched
            return module

        self.patched(BUILD, "_load_artifact", loading)
        self.patched(BUILD.time, "monotonic", clock)
        return clock

    def test_no_folder_is_made_when_the_time_ran_out_in_the_check_before_it(self):
        # The first check precedes the two roots, the second the first folder.
        self.expiring_after_the_check(lambda live: 2)
        self.refused("deadline")
        self.assertEqual(self.folders(), [])

    def first_file_check(self, live):
        """One check precedes the roots and one each copied folder."""
        return 2 + len(live.members()[0])

    def test_an_expired_copy_is_not_looked_at_again_before_the_first_file(self):
        self.expiring_after_the_check(
            self.first_file_check, lambda: self.tree.rename(self.base / "gone")
        )
        self.refused("deadline")

    def test_no_file_is_made_when_the_time_runs_out_while_the_folders_are_read(self):
        clock, usual, armed = Clock(), BUILD._directory_identity, []

        def identity(info):
            if armed and info.st_ino == armed[0]:
                clock.expire()
            return usual(info)

        def arm():
            armed.append(min(self.folders()).stat().st_ino)

        self.expiring_after_the_check(lambda live: 0)
        self.patched(BUILD.time, "monotonic", clock)
        self.patched(BUILD, "_directory_identity", identity)
        fchmod = BUILD.os.fchmod
        made = []

        def counting(descriptor, mode):
            fchmod(descriptor, mode)
            if self.opened_folder_of_the_copy(descriptor):
                made.append(mode)
                # Arm once the last folder is complete.
                if len(made) == self.folders_of_the_copy():
                    arm()

        self.patched(BUILD.os, "fchmod", counting)
        self.refused("deadline")
        self.assertEqual(self.files(), [])

    def test_nothing_is_written_once_the_time_is_up(self):
        clock, written = Clock(), []
        fchmod, write = BUILD.os.fchmod, BUILD.os.write

        def expiring(descriptor, mode):
            fchmod(descriptor, mode)
            if stat.S_ISREG(os.fstat(descriptor).st_mode) and self.tree.is_dir():
                if os.fstat(descriptor).st_ino in {p.stat().st_ino for p in self.files()}:
                    clock.expire()

        def writing(descriptor, data):
            if clock.late:
                written.append(len(data))
            return write(descriptor, data)

        self.patched(BUILD.time, "monotonic", clock)
        self.patched(BUILD.os, "fchmod", expiring)
        self.patched(BUILD.os, "write", writing)
        self.refused("deadline")
        self.assertEqual(written, [])


class Custody(Case):
    def after_the_last_folder(self, change):
        """Apply a change while the last folder gets its final mode."""
        fchmod, made = BUILD.os.fchmod, []

        def counting(descriptor, mode):
            fchmod(descriptor, mode)
            if self.opened_folder_of_the_copy(descriptor):
                made.append(mode)
                if len(made) == self.folders_of_the_copy():
                    change()

        self.patched(BUILD.os, "fchmod", counting)

    def test_no_file_is_copied_once_an_input_changed_under_the_last_folder(self):
        self.after_the_last_folder(lambda: (self.source_root / "input.txt").write_bytes(b"edited"))
        self.refused("source_identity")
        self.assertEqual(self.files(), [])

    def test_no_file_is_copied_once_the_unsigned_copy_changed_under_the_last_folder(self):
        program = self.owner / ".unsigned-runtime-preparation" / CLI
        self.after_the_last_folder(lambda: program.write_bytes(b"other program"))
        self.refused("identity_changed")
        self.assertEqual(self.files(), [])

    def test_a_folder_exchanged_as_a_file_is_about_to_enter_it_receives_nothing(self):
        usual, exchanged = os.open, []

        def opening(path, flags, *rest, **keywords):
            parent = getattr(path, "parents", ())
            if not exchanged and flags & os.O_DIRECTORY and self.tree in parent:
                # Folders are complete once none of them is still private.
                if stat.S_IMODE(path.stat().st_mode) == 0o755:
                    exchanged.append(path)
                    path.rename(self.base / "exchanged")
                    path.mkdir(mode=0o755)
                    path.chmod(0o755)
            return usual(path, flags, *rest, **keywords)

        self.patched(BUILD.os, "open", opening)
        self.refused("signed_inventory")
        self.assertEqual(list(exchanged[0].iterdir()), [])

    def test_a_write_of_a_single_byte_is_progress(self):
        write, done = os.write, []

        def short(descriptor, data):
            # The unsigned custody writes too; only the signed copy is cut short.
            if not done and self.tree.is_dir():
                done.append(True)
                return write(descriptor, data[:1])
            return write(descriptor, data)

        self.patched(BUILD.os, "write", short)
        self.assertEqual(self.sign().signing.status, "prepared_signed_snapshot", self.log)


if __name__ == "__main__":
    unittest.main()

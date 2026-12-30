# tools/build/remap-runtime/tests/build/sink/remap_runtime_build_sink_phase_checks_mutation_test.py
"""What moves between two signing commands is refused and named in the log.

Covers: Folders, Logs, Comparator, Verification, Outputs.
"""

import contextlib
import os
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "signing"))
from remap_runtime_build_signing_mutation_support import (
    BUILD,
    CLI,
    CORE_PRIMARY,
    PHASES,
    PRODUCTS,
    SigningCase,
)
from remap_runtime_build_sink_checks_mutation_test import Clock

CONSOLE = PRODUCTS[1][0]


class Case(SigningCase):
    def patched(self, owner, name, replacement):
        patcher = patch.object(owner, name, replacement)
        self.addCleanup(patcher.stop)
        patcher.start()

    def after_the_last_file(self, change):
        """Apply a change as the check that follows the last copied file returns."""
        load, seen = BUILD._load_artifact, []

        def loading(*arguments):
            module = load(*arguments)
            scope = module._unsigned_handoff_scope

            @contextlib.contextmanager
            def watched(*inner):
                with scope(*inner) as live:
                    directories, files = live.members()
                    # One check before the roots, one per folder, two per file.
                    last = 1 + len(directories) + 2 * len(files)

                    class Live:
                        outcome = live.outcome
                        members = staticmethod(live.members)

                        def current(_):
                            live.current()
                            seen.append(True)
                            if len(seen) == last:
                                change()

                    yield Live()

            module._unsigned_handoff_scope = watched
            return module

        self.patched(BUILD, "_load_artifact", loading)

    def exchange(self, folder):
        """The same members under a new folder of the same name and mode."""
        old = folder.rename(self.base / "exchanged")
        folder.mkdir(mode=0o755)
        folder.chmod(0o755)
        for member in list(old.iterdir()):
            member.rename(folder / member.name)


class Folders(Case):
    def setUp(self):
        super().setUp()
        empty = next(self.stage.rglob("ordinary.txt")).parent.parent / "Empty"
        empty.mkdir(mode=0o755)
        empty.chmod(0o755)

    def test_an_empty_folder_is_copied_and_signed_with_the_rest(self):
        self.assertEqual(self.sign().signing.status, "prepared_signed_snapshot", self.log)
        self.assertTrue(list(self.tree.rglob("Empty")))

    def test_an_empty_folder_that_vanishes_before_signing_is_refused(self):
        self.after_the_last_file(lambda: next(self.tree.rglob("Empty")).rmdir())
        self.refused("signed_inventory")
        self.assertEqual(self.calls, [])

    def test_a_folder_exchanged_before_the_first_look_at_the_tree_is_refused(self):
        self.after_the_last_file(lambda: self.exchange(self.tree / "Runtime/bin"))
        self.refused("signed_inventory")
        self.assertEqual(self.calls, [])

    def test_a_signature_folder_exchanged_between_two_commands_is_refused(self):
        def exchange():
            self.exchange(min(self.tree.rglob("_CodeSignature")))

        self.hooks["signing_0_1_verify"] = exchange
        self.refused("signed_inventory")
        self.assertEqual(self.calls[-1][0], "signing_0_1_verify")

    def test_a_signature_folder_recreated_by_a_second_signing_is_refused(self):
        def recreate():
            self.exchange(self.tree / PRODUCTS[0][0] / "Contents/_CodeSignature")

        self.hooks["signing_0_1_sign"] = recreate
        self.refused("signed_inventory")

    @unittest.skipIf(
        sys.version_info < (3, 13), "its paths call each other through what is replaced here"
    )
    def test_an_expired_tree_listing_is_not_compared_any_further(self):
        clock, usual, ended = Clock(), os.scandir, []

        def plant():
            # An early signature, which the comparison after the listing would refuse.
            folder = self.tree / CONSOLE / "Contents/_CodeSignature"
            folder.mkdir(mode=0o755)
            folder.chmod(0o755)

        @contextlib.contextmanager
        def counting(path):
            def rows(entries):
                yield from entries
                ended.append(path)
                # The root and every folder have now been listed once.
                if len(ended) == 1 + sum(p.is_dir() for p in self.tree.rglob("*")):
                    clock.expire()

            with usual(path) as entries:
                yield rows(entries) if self.tree in (path, *path.parents) else entries

        self.after_the_last_file(plant)
        self.patched(BUILD.os, "scandir", counting)
        self.patched(BUILD.time, "monotonic", clock)
        self.refused("deadline")


class Logs(Case):
    def test_a_clean_signing_reports_no_difference(self):
        self.assertEqual(self.sign().signing.status, "prepared_signed_snapshot", self.log)
        for words in ("differ", "changed", "unowned"):
            self.assertNotIn(words, self.log)

    def signatures(self):
        return [CONSOLE + "/Contents/_CodeSignature", PRODUCTS[0][0] + "/Contents/_CodeSignature"]

    def test_signatures_that_appear_too_early_are_listed(self):
        def early():
            for relative in self.signatures():
                folder = self.tree / relative
                folder.mkdir(mode=0o755)
                folder.chmod(0o755)
                seal = folder / "CodeResources"
                seal.write_bytes(b"early")
                seal.chmod(0o644)

        self.hooks["signing_identity"] = early
        self.refused("signed_inventory")
        folders = sorted(self.signatures())
        self.assertIn("extra " + ",".join(folders) + " missing ", self.log)

    def test_signatures_that_disappear_are_listed(self):
        removed = []

        def remove():
            for folder in sorted(self.tree.rglob("_CodeSignature")):
                removed.append(str(folder.relative_to(self.tree)))
                (folder / "CodeResources").unlink()
                folder.rmdir()

        # By now the first two products hold a signature.
        self.hooks["signing_1_0_verify"] = remove
        self.refused("signed_inventory")
        self.assertEqual(len(removed), 2)
        self.assertIn("extra  missing " + ",".join(removed), self.log)

    def test_signature_files_that_appear_or_disappear_are_listed(self):
        seals = []

        def remove():
            for seal in sorted(self.tree.rglob("CodeResources")):
                seals.append(str(seal.relative_to(self.tree)))
                seal.unlink()

        self.hooks["signing_1_0_verify"] = remove
        self.refused("signed_inventory")
        self.assertEqual(len(seals), 2)
        self.assertIn("files differ: extra  missing " + ",".join(seals), self.log)

    def test_early_signature_files_are_listed(self):
        names = [
            CONSOLE + "/Contents/_CodeSignature/CodeResources",
            PRODUCTS[0][0] + "/Contents/_CodeSignature/CodeResources",
        ]

        def early():
            for folder in self.tree.rglob("_CodeSignature"):
                folder.rmdir()
            for name in names:
                seal = self.tree / name
                seal.parent.mkdir(mode=0o755, exist_ok=True)
                seal.parent.chmod(0o755)
                seal.write_bytes(b"early")
                seal.chmod(0o644)

        # The folders are known one command before their files are expected.
        self.hooks["signing_identity"] = early
        self.refused("signed_inventory")


class Comparator(Case):
    def comparing(self, answer):
        def build(*arguments):
            sink = BUILD._SigningSink(*arguments)
            macho, real = sink.macho, sink.macho.compare_macho
            self.patched(macho, "compare_macho", lambda *args: answer(macho, real, *args))
            return sink

        self.sink_class = build

    def test_a_comparison_out_of_time_is_a_deadline_refusal(self):
        def late(macho, real, *arguments):
            raise macho.MachORefusal("deadline")

        self.comparing(late)
        self.refused("deadline")

    def test_no_later_file_is_compared_once_the_time_is_up(self):
        clock, usual = Clock(), os.scandir

        def answer(macho, real, *arguments):
            result = real(*arguments)
            clock.expire()
            return result

        @contextlib.contextmanager
        def in_order(path):
            # The signed program's folder is listed last and so read first.
            with usual(path) as entries:
                rows = sorted(
                    entries,
                    key=lambda row: str(Path(row.path)) in str(self.tree / CORE_PRIMARY),
                )
            yield iter(rows)

        self.hooks["signing_0_0_sign"] = lambda: self.rewrite(CLI)
        self.comparing(answer)
        self.patched(BUILD.time, "monotonic", clock)
        self.patched(BUILD.os, "scandir", in_order)
        self.refused("deadline")


class Verification(Case):
    def refused_after(self, phase, change, code="signature_leaf"):
        self.hooks[phase] = change
        self.refused(code)

    def leaf(self):
        return min(self.work.iterdir())

    def test_an_unknown_entry_is_refused_by_name(self):
        def plant():
            (self.work / "unknown").write_bytes(b"x")

        self.refused_after("signing_0_0_verify", plant)

    def test_a_certificate_turned_into_a_link_is_refused_by_name(self):
        def link():
            leaf = self.leaf()
            leaf.rename(self.base / "moved")
            leaf.symlink_to(self.base / "moved")

        self.refused_after("signing_0_0_arm64_requirement", link)

    def test_an_altered_certificate_is_refused_by_name(self):
        self.refused_after(
            "signing_0_0_arm64_requirement", lambda: self.leaf().write_bytes(b"altered")
        )

    def after_a_certificate(self, change):
        usual, clock = BUILD._ordinary, Clock()

        def reading(path, *arguments, **keywords):
            row = usual(path, *arguments, **keywords)
            if path.parent == self.work and not clock.late:
                change(clock)
            return row

        self.patched(BUILD, "_ordinary", reading)
        self.patched(BUILD.time, "monotonic", clock)
        return clock

    def test_an_expired_run_does_not_list_the_verification_folder(self):
        def expire(clock):
            clock.expire()
            self.work.rename(self.base / "gone")

        self.after_a_certificate(expire)
        self.refused("deadline")

    def test_an_expired_run_does_not_judge_the_next_verification_entry(self):
        usual, expired = os.scandir, []

        def expire(clock):
            expired.append(clock)

        clock = self.after_a_certificate(expire)

        def listing(path):
            if path == self.work and expired and not clock.late:
                (self.work / "unknown").write_bytes(b"x")
                clock.expire()
            return usual(path)

        self.patched(BUILD.os, "scandir", listing)
        self.refused("deadline")


class Outputs(Case):
    def test_a_command_output_of_the_read_bound_is_read_and_one_more_byte_is_not(self):
        phase = PHASES[2]
        self.outputs[phase] = b"x" * 65536
        self.assertEqual(self.sign().signing.status, "prepared_signed_snapshot", self.log)
        self.setUp()
        self.outputs[phase] = b"x" * 65537
        self.assertEqual(self.sign().signing.status, "refused", self.log)

    def test_a_command_error_output_has_the_same_bound(self):
        phase = PHASES[2]

        def fill(size):
            (self.owner / (phase + ".stderr")).write_bytes(b"x" * size)

        self.hooks[phase] = lambda: fill(65536)
        self.assertEqual(self.sign().signing.status, "prepared_signed_snapshot", self.log)
        self.setUp()
        self.hooks[phase] = lambda: fill(65537)
        self.assertEqual(self.sign().signing.status, "refused", self.log)


if __name__ == "__main__":
    unittest.main()

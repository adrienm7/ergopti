# tools/build/remap_runtime_build_sink_tree_scan_mutation_test.py
"""Every entry the signer leaves in the tree is judged, up to the exact limits.

Covers: Entries, Limits, Deadline.
"""

import contextlib
import os
from pathlib import Path
import unittest
from unittest.mock import patch

from remap_runtime_build_signing_mutation_support import BUILD, SigningCase, put
from remap_runtime_build_sink_checks_mutation_test import Clock


class Case(SigningCase):
    def patched(self, owner, name, replacement):
        patcher = patch.object(owner, name, replacement)
        self.addCleanup(patcher.stop)
        patcher.start()

    def after_a_seal(self, change):
        """Apply a change once, after the first signature the signer writes."""
        done = []

        def once():
            seals = sorted(self.tree.rglob("CodeResources"))
            if seals and not done:
                done.append(True)
                change(seals[0])

        for name in ("signing_0_0_sign", "signing_0_1_sign"):
            self.hooks[name] = once

    def prepared(self):
        self.assertEqual(self.sign().signing.status, "prepared_signed_snapshot", self.log)


class Entries(Case):
    def test_an_ordinary_signing_reports_no_unowned_entry(self):
        self.prepared()
        self.assertNotIn("unowned entry", self.log)

    def test_a_signature_folder_another_account_owns_is_refused(self):
        usual = Path.lstat

        def foreign(path):
            info = usual(path)
            if path.name != "_CodeSignature" or self.tree not in path.parents:
                return info
            row = list(info)
            row[4] = os.getuid() + 1
            return os.stat_result(row)

        self.patched(Path, "lstat", foreign)
        self.refused("signed_inventory")

    def test_a_signature_folder_left_private_is_refused(self):
        self.after_a_seal(lambda seal: seal.parent.chmod(0o700))
        self.refused("signed_inventory")

    def test_a_signature_left_unreadable_to_others_is_refused(self):
        self.after_a_seal(lambda seal: seal.chmod(0o600))
        self.refused("signed_inventory")


class Limits(Case):
    """The custody limits of the signed tree, set to what a whole tree needs."""

    def measured(self):
        probe = Case("prepared")
        probe.setUp()
        self.addCleanup(probe.doCleanups)
        probe.prepared()
        entries = list(probe.tree.rglob("*"))
        return len(entries), sum(path.stat().st_size for path in entries if path.is_file())

    def limit(self, **limits):
        def build(*arguments):
            sink = BUILD._SigningSink(*arguments)
            real = sink.module

            class Limited:
                def __getattr__(_, name):
                    return limits[name] if name in limits else getattr(real, name)

            sink.module = Limited()
            return sink

        self.sink_class = build

    def test_a_tree_of_exactly_the_member_limit_is_accepted(self):
        entries, _ = self.measured()
        # Each of the three signatures may add a folder and a file.
        self.limit(MAX_MEMBERS=entries - 6)
        self.prepared()

    def test_one_member_above_the_limit_is_refused(self):
        entries, _ = self.measured()
        self.limit(MAX_MEMBERS=entries - 7)
        self.refused("signed_inventory")

    def test_a_tree_of_exactly_the_size_limit_is_accepted(self):
        _, size = self.measured()
        self.limit(MAX_TOTAL_BYTES=size)
        self.prepared()


class Deadline(Case):
    def test_no_further_entry_is_judged_once_the_time_is_up(self):
        clock, usual = Clock(), os.scandir

        def scanning(path):
            if Path(path) == self.tree and not clock.late:
                put(self.tree / "unowned", b"x", 0o644)
                clock.expire()
            return usual(path)

        self.patched(BUILD.time, "monotonic", clock)
        self.patched(BUILD.os, "scandir", scanning)
        self.refused("deadline")

    def test_an_expired_tree_is_not_looked_at_again(self):
        clock, load, seen = Clock(), BUILD._load_artifact, []

        def loading(*arguments):
            module = load(*arguments)
            scope = module._unsigned_handoff_scope

            @contextlib.contextmanager
            def watched(*inner):
                with scope(*inner) as live:
                    directories, files = live.members()
                    # One check before the roots, one per folder, two per file
                    # but the first of them comes before the file is written.
                    last = 1 + len(directories) + 2 * len(files)

                    class Live:
                        outcome = live.outcome
                        members = staticmethod(live.members)

                        def current(_):
                            live.current()
                            seen.append(True)
                            if len(seen) == last:
                                clock.expire()
                                self.tree.rename(self.base / "gone")

                    yield Live()

            module._unsigned_handoff_scope = watched
            return module

        self.patched(BUILD, "_load_artifact", loading)
        self.patched(BUILD.time, "monotonic", clock)
        self.refused("deadline")


if __name__ == "__main__":
    unittest.main()

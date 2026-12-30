# tools/build/remap-runtime/artifact/tests/remap_runtime_artifact_deadline_mutation_test.py
"""Where an expired deadline is reported, and what the held handoff rechecks.

Covers: Deadlines, Capture, Handoff.
"""

import contextlib
import os
import shutil
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

from remap_runtime_artifact_mutation_support import (
    APP,
    SOURCES,
    SUBJECT,
    PrepareFixture,
    write,
)


class Clocked(PrepareFixture):
    def setUp(self):
        super().setUp()
        self.now = self.deadline - 100
        patcher = patch.object(SUBJECT, "time", SimpleNamespace(monotonic=lambda: self.now))
        patcher.start()
        self.addCleanup(patcher.stop)

    def expire(self):
        self.now = self.deadline + 1

    def scandir(self, before=None, after=None):
        """Run code when a directory listing opens and when it closes."""
        real = os.scandir

        @contextlib.contextmanager
        def listing(path):
            # The standard library lists by descriptor through the same function.
            if isinstance(path, int):
                with real(path) as entries:
                    yield entries
                return
            if before:
                before(Path(path))
            with real(path) as entries:
                yield entries
            if after:
                after(Path(path))

        patcher = patch.object(SUBJECT.os, "scandir", listing)
        patcher.start()
        self.addCleanup(patcher.stop)


class Deadlines(Clocked):
    def test_every_entry_point_reports_expiry_before_anything_else(self):
        self.expire()
        self.refused("deadline", lambda: SUBJECT.capture_owner(self.owner, self.deadline))
        self.refused(
            "deadline",
            lambda: SUBJECT.capture_shipping("nothing", self.stage, self.deadline),
        )
        self.refused(
            "deadline",
            lambda: SUBJECT.prepare_unsigned(None, (), self.deadline, SUBJECT._OneUse()),
        )

    def nested(self):
        # Sorted first, so nothing else is read between the listing and its refusal.
        write(self.core / "Contents/A.so", b"x", 0o644)

    def test_expiry_while_a_directory_is_listed_wins_over_the_quota(self):
        self.scandir(before=lambda path: self.expire())
        self.refused("deadline", lambda: self.capture(remaining_members=1))

    def test_expiry_after_a_listing_wins_over_the_next_member(self):
        self.nested()
        self.scandir(after=lambda path: path == self.core / "Contents" and self.expire())
        self.refused("deadline", self.capture)

    def test_expiry_during_the_last_recheck_refuses_the_snapshot(self):
        last = self.stage / Path(SOURCES["core"]).parent
        real, seen = SUBJECT._directory, []

        def directory(path, mode=None):
            answer = real(path, mode)
            if path == last:
                seen.append(True)
                if len(seen) == 2:
                    self.expire()
            return answer

        with patch.object(SUBJECT, "_directory", directory):
            self.refused("deadline", self.capture)

    def test_expiry_during_a_boundary_stops_before_the_next_directory(self):
        snapshots, stamp = self.snapshots(), self.stamp()
        real, seen = SUBJECT._directory, []

        def directory(path, mode=None):
            answer = real(path, mode)
            if path == self.root():
                seen.append(True)
                # Created, checked once by its own boundary, then by the loop's.
                if len(seen) == 3:
                    self.expire()
            return answer

        with patch.object(SUBJECT, "_directory", directory):
            self.refused(
                "deadline",
                lambda: SUBJECT.prepare_unsigned(
                    stamp, snapshots, self.deadline, SUBJECT._OneUse()
                ),
            )
        self.assertEqual(list(self.root().iterdir()), [])

    def test_expiry_after_the_roster_check_is_not_reported_as_a_bad_owner(self):
        snapshots = self.snapshots()
        looks = [self.now]
        SUBJECT.time.monotonic = lambda: looks.pop() if looks else self.deadline + 1
        self.refused(
            "deadline",
            lambda: SUBJECT.prepare_unsigned(object(), snapshots, self.deadline, SUBJECT._OneUse()),
        )


class Capture(Clocked):
    def test_any_ordinary_name_is_captured(self):
        write(self.core / "Contents/mutated", b"m", 0o644)
        self.assertIn("Contents/mutated", [row.path for row in self.capture().files])

    def test_a_member_beyond_the_quota_is_refused_even_without_a_listing(self):
        self.refused("inventory", lambda: self.capture("cli", remaining_members=0))
        write(self.core / "Contents/zz", b"z", 0o644)
        total = len(self.capture().files) + len(self.capture().directories)
        self.capture(remaining_members=total)
        self.refused("inventory", lambda: self.capture(remaining_members=total - 1))

    def test_a_listing_stops_at_what_the_quota_still_allows(self):
        for index in range(30):
            write(self.core / f"Contents/zz/{index:02}", b"z", 0o644)
        (self.core / "Contents/zz").chmod(0o755)
        real, read = os.scandir, []

        @contextlib.contextmanager
        def counting(path):
            with real(path) as entries:
                if Path(path).name != "zz":
                    yield entries
                    return
                yield (read.append(entry) or entry for entry in entries)

        with patch.object(SUBJECT.os, "scandir", counting):
            self.refused("inventory", lambda: self.capture(remaining_members=10))
        # Root, Contents, MacOS, zz, the plist and the program leave four names.
        self.assertEqual(len(read), 5)


class Handoff(Clocked):
    def test_only_a_captured_owner_is_accepted(self):
        self.refused(
            "inventory",
            lambda: SUBJECT.prepare_unsigned(
                object(), self.snapshots(), self.deadline, SUBJECT._OneUse()
            ),
        )

    def test_the_owner_is_rechecked_while_the_handoff_is_held(self):
        def use(live, guard):
            self.owner.chmod(0o750)
            self.refused("identity_changed", live.current)
            self.owner.chmod(0o700)

        self.live(use)

    def test_members_are_listed_shallowest_first_then_by_name(self):
        def use(live, guard):
            names = [name for name, _ in live.members()[0]]
            self.assertEqual(names, sorted(names, key=lambda name: (name.count("/"), name)))
            self.assertEqual(names[0], "Runtime")

        self.live(use)

    def test_a_replaced_output_directory_without_files_of_its_own_is_refused(self):
        bundle = self.root() / f"Runtime/{APP}-Remap-Core.app"

        def use(live, guard):
            bundle.rename(self.owner / "aside")
            bundle.mkdir(mode=0o755)
            bundle.chmod(0o755)
            (self.owner / "aside/Contents").rename(bundle / "Contents")
            self.refused("identity_changed", live.current)

        self.live(use)

    def test_a_retired_handoff_refuses_before_looking_at_the_outputs(self):
        def use(live, guard):
            return live

        live = self.live(use)
        shutil.rmtree(self.root() / "Runtime")
        self.refused("handoff_required", live.current)

    def test_a_reentry_during_a_recheck_refuses_that_recheck(self):
        def use(live, guard):
            def reenter(path):
                if path == self.root():
                    with contextlib.suppress(SUBJECT.ArtifactRefusal), guard.claim():
                        pass

            self.scandir(after=reenter)
            self.refused("reentered", live.current)

        with self.assertRaises(SUBJECT.ArtifactRefusal):
            self.live(use)

    def test_a_stage_changed_during_the_inventory_refuses_the_recheck(self):
        plist = self.core / "Contents/Info.plist"

        def use(live, guard):
            self.scandir(after=lambda path: path == self.root() and plist.write_bytes(b"other!\n"))
            self.refused("identity_changed", live.current)

        self.live(use)

    def test_the_recheck_compares_custody_before_listing_the_outputs(self):
        def use(live, guard):
            (self.core / "Contents/Info.plist").write_bytes(b"other!\n")
            (self.root() / "a\nb").write_bytes(b"")
            self.refused("identity_changed", live.current)

        self.live(use)

    def test_a_stage_changed_during_the_first_inventory_yields_no_outcome(self):
        plist = self.core / "Contents/Info.plist"
        self.scandir(after=lambda path: path == self.root() and plist.write_bytes(b"other!\n"))
        self.refused("identity_changed", self.prepare)


class Inventory(Clocked):
    """What the final listing itself notices, before the next custody recheck."""

    def swapped_listing(self, relative, populate):
        """Show another directory only while this one is being listed."""
        target = self.root() / relative
        aside = self.owner / "aside"

        def before(path):
            if path == target:
                target.rename(aside)
                target.mkdir()
                target.chmod(0o755)
                populate(target, aside)

        def after(path):
            if path == target:
                shutil.rmtree(target)
                aside.rename(target)

        self.scandir(before=before, after=after)

    def test_an_entry_missing_from_the_listing_is_refused(self):
        self.swapped_listing("Runtime/bin", lambda target, aside: None)
        self.refused("identity_changed", self.prepare)

    def test_a_planned_file_that_is_not_regular_is_refused(self):
        def populate(target, aside):
            for entry in aside.iterdir():
                os.mkfifo(target / entry.name)

        self.swapped_listing("Runtime/bin", populate)
        self.refused("identity_changed", self.prepare)

    def test_a_planned_directory_with_another_mode_is_refused(self):
        inner = self.root() / f"Runtime/{APP}-Remap-Core.app/Contents/MacOS"
        parent = inner.parent

        def before(path):
            if path == parent:
                inner.chmod(0o700)

        def after(path):
            if path == parent:
                inner.chmod(0o755)

        self.scandir(before=before, after=after)
        self.refused("unsafe_path", self.prepare)

    def test_an_unprintable_entry_is_an_unsafe_path(self):
        def populate(target, aside):
            (target / "a\nb").write_bytes(b"")

        self.swapped_listing("Runtime/bin", populate)
        self.refused("unsafe_path", self.prepare)

    def test_expiry_during_a_listing_wins_over_a_stray_entry(self):
        def populate(target, aside):
            (target / "stray").write_bytes(b"")
            self.expire()

        self.swapped_listing("Runtime/bin", populate)
        self.refused("deadline", self.prepare)

    def test_expiry_between_listings_wins_over_a_failed_listing(self):
        def use(live, guard):
            listed = []

            def before(path):
                if listed:
                    raise OSError("unreadable")

            def after(path):
                if path == self.root():
                    listed.append(path)
                    self.expire()

            self.scandir(before=before, after=after)
            self.refused("deadline", live.current)

        self.live(use)


class Reading(Clocked):
    @unittest.skipIf(
        sys.version_info < (3, 13), "the standard library tells a loop of links another way"
    )
    def test_a_member_turned_into_a_link_loop_while_read_is_an_unsafe_path(self):
        cli = self.stage / SOURCES["cli"]
        real = os.read

        def read(descriptor, size):
            data = real(descriptor, size)
            if not cli.is_symlink():
                cli.unlink()
                cli.symlink_to(cli)
            return data

        with patch.object(SUBJECT.os, "read", read):
            self.refused("unsafe_path", lambda: self.capture("cli"))


if __name__ == "__main__":
    unittest.main()

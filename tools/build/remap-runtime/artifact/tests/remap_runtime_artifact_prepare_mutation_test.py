# tools/build/remap-runtime/artifact/tests/remap_runtime_artifact_prepare_mutation_test.py
"""Edges of the unsigned snapshot custody: every refusal code, limit and recheck.

Covers: Prepare.
"""

import dataclasses
import os
from pathlib import Path
import stat
import unittest
from unittest.mock import patch
from remap_runtime_artifact_mutation_support import (
    APP,
    PrepareFixture,
    ROOT_NAME,
    SLUG,
    SUBJECT,
    write,
)


class Prepare(PrepareFixture):
    def test_layout_bytes_and_modes(self):
        write(self.core / "Contents/Resources/r.txt", b"r", 0o644)
        (self.core / "Contents/Resources").chmod(0o755)
        previous = os.umask(0o077)
        self.addCleanup(os.umask, previous)
        outcome = self.prepare()
        os.umask(previous)
        self.assertEqual(outcome.root, self.root())
        self.assertEqual(stat.S_IMODE(self.root().lstat().st_mode), 0o700)
        produced = {
            path.relative_to(self.root()).as_posix(): (
                stat.S_IMODE(path.lstat().st_mode),
                None if path.is_dir() else path.read_bytes(),
            )
            for path in self.root().rglob("*")
        }
        expected = {"Runtime": (0o755, None), "Runtime/bin": (0o755, None)}
        expected[("Runtime/bin/" + SLUG + "_remap_cli")] = (0o755, b"cli image\n")
        for name, label in (("Core", b"core"), ("Console", b"console")):
            top = ("Runtime/" + APP + "-Remap-%s.app") % name
            for directory in ("", "/Contents", "/Contents/MacOS"):
                expected[top + directory] = (0o755, None)
            expected[top + "/Contents/Info.plist"] = (0o644, b"plist\n")
            expected[top + ("/Contents/MacOS/" + APP + "-Remap-") + name] = (
                0o755,
                label + b" image\n",
            )
        expected[("Runtime/" + APP + "-Remap-Core.app/Contents/Resources")] = (0o755, None)
        expected[("Runtime/" + APP + "-Remap-Core.app/Contents/Resources/r.txt")] = (0o644, b"r")
        self.assertEqual(produced, expected)

    def test_snapshot_roster_refusals(self):
        core, console, cli = self.snapshots()
        for rows in (
            [core, console, cli],
            (core, console),
            (core, console, cli, cli),
            (core, console, object()),
            (console, core, cli),
        ):
            with self.subTest(rows=len(rows)):
                self.refused("inventory", lambda: self.prepare(rows))
        self.refused(
            "handoff_required",
            lambda: SUBJECT.prepare_unsigned(self.stamp(), (core, console, cli), 1, object()),
        )
        self.assertFalse(self.root().exists())

    def test_snapshots_must_share_one_stage_under_the_owner(self):
        core, console, cli = self.snapshots()
        other = self.owner / "other-stage"
        self.stage.rename(other)
        for path in (self.stage,):
            path.mkdir(mode=0o755)
        self.stage.rmdir()
        other.rename(self.stage)
        moved = dataclasses.replace(cli, stage=self.stage / "src")
        self.refused("unsafe_path", lambda: self.prepare((core, console, moved)))
        outside = dataclasses.replace(cli, stage=self.owner)
        self.refused(
            "unsafe_path",
            lambda: self.prepare(
                tuple(
                    dataclasses.replace(row, stage=self.owner) for row in (core, console, outside)
                )
            ),
        )

    def test_aggregate_bounds_cover_all_three_products(self):
        rows = self.snapshots()
        members = sum(len(row.directories) + len(row.files) for row in rows)
        total = sum(len(file.data) for row in rows for file in row.files)
        largest = max(len(file.data) for row in rows for file in row.files)
        for name, value in (
            ("MAX_MEMBERS", members),
            ("MAX_TOTAL_BYTES", total),
            ("MAX_FILE_BYTES", largest),
        ):
            with self.subTest(limit=name), patch.object(SUBJECT, name, value - 1):
                with patch.object(SUBJECT, "current_shipping") as current:
                    self.refused("inventory", lambda: self.prepare(rows))
                    current.assert_not_called()
            self.assertFalse(self.root().exists())

    def test_existing_root_is_refused(self):
        self.root().mkdir(mode=0o700)
        self.refused("unsafe_path", self.prepare)
        self.assertEqual(list(self.root().iterdir()), [])

    def test_live_handoff_members_and_lifetime(self):
        def inspect_(live, guard):
            live.current()
            directories, files = live.members()
            self.assertEqual(
                sorted(name for name, _ in directories),
                sorted(
                    path.relative_to(self.root()).as_posix()
                    for path in self.root().rglob("*")
                    if path.is_dir()
                ),
            )
            for name, identity in directories:
                self.assertEqual(identity, SUBJECT._stable((self.root() / name).lstat()))
            for row in files:
                path = self.root() / row.path
                self.assertEqual(row.identity, SUBJECT._identity(path.lstat()))
                self.assertEqual(row.data, path.read_bytes())
                self.assertEqual(row.mode, stat.S_IMODE(path.lstat().st_mode))
            self.assertEqual(len(files), 5)
            return live

        live = self.live(inspect_)
        self.assertEqual(live.outcome.status, "prepared_unsigned_snapshot")
        self.refused("handoff_required", live.current)
        self.refused("handoff_required", live.members)

    def test_live_handoff_dies_with_its_scope_even_if_the_guard_stays_active(self):
        holder = []

        def keep(live, guard):
            holder.append((live, guard))

        self.live(keep)
        live, guard = holder[0]
        guard._state = "active"
        self.refused("handoff_required", live.members)

    def test_live_handoff_refuses_reentry_and_expiry(self):
        def reenter(live, guard):
            self.refused("reentered", lambda: guard.claim().__enter__())
            self.refused("reentered", live.members)
            self.refused("reentered", live.current)

        self.refused("reentered", lambda: self.live(reenter))

    def test_live_handoff_checks_the_deadline(self):
        def expire(live, guard):
            with patch.object(SUBJECT.time, "monotonic", return_value=self.deadline):
                self.refused("deadline", live.members)

        self.live(expire)

    def test_current_detects_output_changes(self):
        def change(alter):
            def operation(live, guard):
                alter(self.root())
                with self.assertRaises(SUBJECT.ArtifactRefusal) as caught:
                    live.current()
                return caught.exception.code

            return operation

        cli = "Runtime/bin/" + SLUG + "_remap_cli"

        def replace_file(root):
            data = (root / cli).read_bytes()
            (root / cli).unlink()
            write(root / cli, data, 0o755)

        cases = {
            "file bytes": lambda root: (root / cli).write_bytes(b"other bytes"),
            "file replaced": replace_file,
            "directory mode": lambda root: (root / "Runtime/bin").chmod(0o700),
            "root mode": lambda root: root.chmod(0o755),
            "added file": lambda root: write(root / "Runtime/extra", b"x", 0o644),
            "removed file": lambda root: (root / cli).unlink(),
        }
        for name, alter in cases.items():
            with self.subTest(case=name):
                code = self.live(change(alter))
                self.assertIn(code, ("identity_changed", "unsafe_path"))
                for path in sorted(self.root().rglob("*"), reverse=True):
                    path.rmdir() if path.is_dir() else path.unlink()
                self.root().rmdir()

    def test_current_rechecks_held_bytes_even_with_the_same_identity(self):
        def operation(live, guard):
            with patch.object(SUBJECT, "_read", return_value=b"not the retained bytes"):
                with patch.object(SUBJECT, "current_shipping"):
                    self.refused("identity_changed", live.current)

        self.live(operation)

    def test_current_detects_replaced_output_directory(self):
        def operation(live, guard):
            bin_ = self.root() / "Runtime/bin"
            parked = self.owner / "parked"
            bin_.rename(parked)
            bin_.mkdir(mode=0o755)
            bin_.chmod(0o755)
            (parked / (SLUG + "_remap_cli")).rename(bin_ / (SLUG + "_remap_cli"))
            self.refused("identity_changed", live.current)

        self.live(operation)

    def test_current_detects_replaced_root(self):
        def operation(live, guard):
            parked = self.owner / "parked"
            self.root().rename(parked)
            self.root().mkdir(mode=0o700)
            (parked / "Runtime").rename(self.root() / "Runtime")
            self.refused("identity_changed", live.current)

        self.live(operation)

    def test_final_inventory_refuses_special_members_and_scan_failures(self):
        cli = "Runtime/bin/" + SLUG + "_remap_cli"

        def fifo(live, guard):
            (self.root() / cli).unlink()
            os.mkfifo(self.root() / cli, 0o755)
            with patch.object(SUBJECT, "_identity", return_value=()):
                with self.assertRaises(SUBJECT.ArtifactRefusal):
                    live.current()

        self.live(fifo)

    def test_scan_failure_during_final_inventory(self):
        actual = os.scandir

        def scan(path):
            if Path(path).is_relative_to(self.root()):
                raise OSError("unreadable")
            return actual(path)

        with patch.object(SUBJECT.os, "scandir", scan):
            self.refused("consumer_failed", self.prepare)

    def test_final_inventory_member_limit(self):
        actual = SUBJECT._validate_bounds
        rows = self.snapshots()
        members = sum(len(row.directories) + len(row.files) for row in rows)
        # The output holds the members plus Runtime and Runtime/bin.
        count = members + 2
        with patch.object(SUBJECT, "_validate_bounds", lambda *args: None):
            with patch.object(SUBJECT, "current_shipping"):
                with patch.object(SUBJECT, "MAX_MEMBERS", count - 2):
                    self.prepare(rows)
                for path in sorted(self.root().rglob("*"), reverse=True):
                    path.rmdir() if path.is_dir() else path.unlink()
                self.root().rmdir()
                with patch.object(SUBJECT, "MAX_MEMBERS", count - 3):
                    self.refused("inventory", lambda: self.prepare(rows))
        self.assertIs(SUBJECT._validate_bounds, actual)

    def test_write_results_are_closed(self):
        for result in (0, -1, 10**9, None, 1.0):
            with self.subTest(result=result):
                with patch.object(SUBJECT.os, "write", return_value=result):
                    self.refused("consumer_failed", self.prepare)
            for path in sorted(self.root().rglob("*"), reverse=True):
                path.rmdir() if path.is_dir() else path.unlink()
            self.root().rmdir()

    def test_large_files_are_written_in_bounded_chunks(self):
        data = os.urandom(2 * 1024 * 1024 + 3)
        write(self.core / "Contents/big", data, 0o644)
        sizes = []
        actual = os.write

        def counted(descriptor, chunk):
            sizes.append(len(chunk))
            return actual(descriptor, chunk)

        with patch.object(SUBJECT.os, "write", side_effect=counted):
            self.prepare()
        self.assertEqual([s for s in sizes if s > 100], [1048576, 1048576])
        self.assertIn(3, sizes)
        copied = self.root() / ("Runtime/" + APP + "-Remap-Core.app/Contents/big")
        self.assertEqual(copied.read_bytes(), data)

    def test_one_byte_writes_complete_the_file(self):
        actual = os.write
        with patch.object(SUBJECT.os, "write", side_effect=lambda fd, c: actual(fd, c[:1])):
            outcome = self.prepare()
        self.assertEqual(
            (outcome.root / ("Runtime/bin/" + SLUG + "_remap_cli")).read_bytes(), b"cli image\n"
        )

    def test_mkdir_and_open_failures(self):
        actual = os.open

        def refuse_directory(path, flags, *rest, **kwargs):
            if flags & os.O_DIRECTORY and ROOT_NAME in str(path):
                raise OSError("refused")
            return actual(path, flags, *rest, **kwargs)

        with patch.object(SUBJECT.os, "open", side_effect=refuse_directory):
            self.refused("consumer_failed", self.prepare)

    def test_output_open_flags(self):
        seen = []
        actual = os.open

        def record(path, flags, *rest, **kwargs):
            seen.append((str(path), flags))
            return actual(path, flags, *rest, **kwargs)

        with patch.object(SUBJECT.os, "open", side_effect=record):
            self.prepare()
        outputs = [flags for _, flags in seen if flags & os.O_WRONLY]
        self.assertEqual(len(outputs), 5)
        for flags in outputs:
            for required in (os.O_CREAT, os.O_EXCL, os.O_NOFOLLOW):
                self.assertTrue(flags & required)
        directories = [
            flags for path, flags in seen if ROOT_NAME in path and flags & os.O_DIRECTORY
        ]
        self.assertTrue(directories)
        for flags in directories:
            self.assertTrue(flags & os.O_NOFOLLOW)

    def test_every_descriptor_is_closed_once(self):
        opened, closed = [], []
        actual_open, actual_close = os.open, os.close

        def record(*args, **kwargs):
            opened.append(actual_open(*args, **kwargs))
            return opened[-1]

        def close(descriptor):
            closed.append(descriptor)
            actual_close(descriptor)

        with patch.object(SUBJECT.os, "open", side_effect=record):
            with patch.object(SUBJECT.os, "close", side_effect=close):
                self.prepare()
        self.assertEqual(sorted(opened), sorted(closed))

    def test_directory_close_failure(self):
        self.fail_close_of(lambda path, flags: path.endswith(ROOT_NAME + "/Runtime"))

    def test_parent_close_failure(self):
        self.fail_close_of(
            lambda path, flags: (
                bool(flags & os.O_DIRECTORY) and path.endswith("/Runtime/bin") and ROOT_NAME in path
            )
        )


if __name__ == "__main__":
    unittest.main()

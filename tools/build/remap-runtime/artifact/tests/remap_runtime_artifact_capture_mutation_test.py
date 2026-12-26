# tools/build/remap-runtime/artifact/tests/remap_runtime_artifact_capture_mutation_test.py
"""Edges of the unsigned snapshot custody: every refusal code, limit and recheck.

Covers: Capture, OneUse.
"""

import os
import stat
import unittest
from unittest.mock import patch
from remap_runtime_artifact_mutation_support import Base, PRIMARY, SOURCES, SRC, SUBJECT, write


class Capture(Base):
    def test_exact_observation_of_a_bundle(self):
        write(self.core / "Contents/Resources/b.txt", b"bb", 0o644)
        write(self.core / "Contents/Resources/a.txt", b"a", 0o644)
        (self.core / "Contents/Resources").chmod(0o755)
        snapshot = self.capture()
        self.assertEqual(snapshot.target, "core")
        self.assertEqual(snapshot.stage, self.stage)
        self.assertEqual(snapshot.source, self.core)
        self.assertEqual(snapshot.stage_identity, SUBJECT._stable(self.stage.lstat()))
        parts = SOURCES["core"].split("/")
        self.assertEqual(
            [row.path for row in snapshot.ancestors],
            ["/".join(parts[: index + 1]) for index in range(len(parts) - 1)],
        )
        for row in snapshot.ancestors:
            self.assertEqual(row.identity, SUBJECT._stable((self.stage / row.path).lstat()))
            self.assertEqual(row.mode, 0o755)
        self.assertEqual(
            [(row.path, row.mode) for row in snapshot.directories],
            [
                (".", 0o755),
                ("Contents", 0o755),
                ("Contents/MacOS", 0o755),
                ("Contents/Resources", 0o755),
            ],
        )
        self.assertEqual(
            [(row.path, row.mode, row.data) for row in snapshot.files],
            [
                ("Contents/Info.plist", 0o644, b"plist\n"),
                (PRIMARY["core"], 0o755, b"core image\n"),
                ("Contents/Resources/a.txt", 0o644, b"a"),
                ("Contents/Resources/b.txt", 0o644, b"bb"),
            ],
        )
        for row in snapshot.files:
            self.assertEqual(row.identity, SUBJECT._identity((self.core / row.path).lstat()))

    def test_cli_is_one_executable_file(self):
        snapshot = self.capture("cli")
        self.assertEqual(snapshot.directories, ())
        self.assertEqual([(row.path, row.data) for row in snapshot.files], [(".", b"cli image\n")])
        (self.stage / SOURCES["cli"]).chmod(0o644)
        self.refused("unsafe_path", lambda: self.capture("cli"))
        (self.stage / SOURCES["cli"]).unlink()
        (self.stage / SOURCES["cli"]).mkdir(mode=0o755)
        self.refused("unsafe_path", lambda: self.capture("cli"))

    def test_target_and_quota_arguments(self):
        for target in ("stock", None, b"core", 1):
            with self.subTest(target=target):
                self.refused("inventory", lambda: self.capture(target))
        for quota in ({"remaining_members": -1}, {"remaining_bytes": -1}):
            self.refused("inventory", lambda: self.capture(**quota))
        self.refused("deadline", lambda: SUBJECT.capture_shipping("core", self.stage, 1))
        # The quota arguments are checked before the stage is touched.
        self.refused(
            "inventory",
            lambda: SUBJECT.capture_shipping(
                "core", self.owner / "absent", self.deadline, remaining_members=2049
            ),
        )

    def test_member_and_byte_quotas_are_inclusive(self):
        snapshot = self.capture()
        members = len(snapshot.directories) + len(snapshot.files)
        size = sum(len(row.data) for row in snapshot.files)
        self.capture(remaining_members=members, remaining_bytes=size)
        self.refused("inventory", lambda: self.capture(remaining_members=members - 1))
        self.refused("inventory", lambda: self.capture(remaining_bytes=size - 1))

    def test_single_file_limit(self):
        largest = len(b"core image\n")
        with patch.object(SUBJECT, "MAX_FILE_BYTES", largest):
            self.capture()
        with patch.object(SUBJECT, "MAX_FILE_BYTES", largest - 1):
            self.refused("inventory", self.capture)

    def test_modes(self):
        plist = self.core / "Contents/Info.plist"
        primary = self.core / PRIMARY["core"]
        for path, mode, code in (
            (plist, 0o600, "unsafe_path"),
            (plist, 0o755, "inventory"),
            (plist, 0o654, "inventory"),
            (primary, 0o700, "unsafe_path"),
            (self.core / "Contents", 0o700, "unsafe_path"),
        ):
            previous = stat.S_IMODE(path.lstat().st_mode)
            path.chmod(mode)
            with self.subTest(path=path.name, mode=mode):
                self.refused(code, self.capture)
            path.chmod(previous)

    def test_nested_code_and_native_magic(self):
        for suffix in (".app", ".FRAMEWORK", ".xpc", ".appex", ".bundle", ".dylib", ".so"):
            extra = self.core / ("Contents/nested" + suffix)
            write(extra, b"data", 0o644)
            with self.subTest(suffix=suffix):
                self.refused("inventory", self.capture)
            extra.unlink()
        extra = self.core / "Contents/opaque"
        for magic in sorted(SUBJECT._MACHO_MAGIC):
            write(extra, magic, 0o644)
            self.refused("inventory", self.capture)
        write(extra, b"\xfe\xed\xfa", 0o644)
        self.capture()

    def test_required_members(self):
        for name in ("Contents/Info.plist", PRIMARY["core"]):
            path = self.core / name
            data, mode = path.read_bytes(), stat.S_IMODE(path.lstat().st_mode)
            path.unlink()
            with self.subTest(name=name):
                self.refused("inventory", self.capture)
            write(path, data, mode)

    def test_unsafe_names_are_refused(self):
        write(self.core / "Contents/bad\nname", b"x", 0o644)
        self.refused("unsafe_path", self.capture)

    def test_linked_ancestor_and_stage_modes(self):
        build = self.stage / (SRC + "/apps/CoreService/build")
        build.chmod(0o775)
        self.refused("unsafe_path", self.capture)
        build.chmod(0o755)
        self.stage.chmod(0o777)
        self.refused("unsafe_path", self.capture)

    def test_listing_is_bounded_while_scanning(self):
        for number in range(40):
            write(self.core / ("extra%02d" % number), b"x", 0o644)
        seen = []
        actual = os.scandir

        class Scan:
            def __init__(self, path):
                self.inner = actual(path)

            def __enter__(self):
                return self

            def __exit__(self, *args):
                self.inner.close()

            def __iter__(self):
                for entry in self.inner:
                    seen.append(entry.name)
                    yield entry

        with patch.object(SUBJECT.os, "scandir", Scan):
            self.refused("inventory", lambda: self.capture(remaining_members=5))
        # one directory is recorded, so the fifth name is the first refused
        self.assertEqual(len(seen), 5)

    def test_scan_failure_is_refused(self):
        with patch.object(SUBJECT.os, "scandir", side_effect=OSError("gone")):
            self.refused("unsafe_path", self.capture)

    def mutate_during_read(self, change):
        """Run `change` while the last file of the walk is being read."""
        actual = SUBJECT._read
        last = self.core / PRIMARY["core"]

        def read(path, info, deadline):
            data = actual(path, info, deadline)
            if path == last:
                change()
            return data

        with patch.object(SUBJECT, "_read", side_effect=read):
            return self.capture()

    def test_tree_changes_during_the_walk_refuse(self):
        def add_to_contents():
            write(self.core / "Contents/late", b"x", 0o644)

        self.refused("identity_changed", lambda: self.mutate_during_read(add_to_contents))

    def test_directory_mode_change_during_the_walk(self):
        self.refused(
            "unsafe_path",
            lambda: self.mutate_during_read(lambda: (self.core / "Contents").chmod(0o700)),
        )

    def test_stage_and_ancestor_replacement_during_the_walk(self):
        for moved in (self.stage, self.stage / (SRC + "/apps")):
            parked = self.owner / "parked"

            def replace(moved=moved):
                children = list(moved.iterdir())
                moved.rename(parked)
                moved.mkdir(mode=0o755)
                moved.chmod(0o755)
                for child in children:
                    (parked / child.name).rename(moved / child.name)
                parked.rmdir()

            with self.subTest(moved=moved.name):
                self.refused("identity_changed", lambda: self.mutate_during_read(replace))

    def test_current_shipping(self):
        snapshot = self.capture()
        SUBJECT.current_shipping(snapshot, self.deadline)
        self.refused("inventory", lambda: SUBJECT.current_shipping(None, self.deadline))
        self.refused("deadline", lambda: SUBJECT.current_shipping(snapshot, 1))
        (self.core / "Contents/Info.plist").write_bytes(b"other\n")
        self.refused("identity_changed", lambda: SUBJECT.current_shipping(snapshot, self.deadline))
        (self.core / "Contents/Info.plist").unlink()
        error = self.refused(
            "identity_changed", lambda: SUBJECT.current_shipping(snapshot, self.deadline)
        )
        self.assertEqual(error.__cause__.code, "inventory")
        (self.core / "Contents").chmod(0o700)
        self.refused("identity_changed", lambda: SUBJECT.current_shipping(snapshot, self.deadline))


class OneUse(Base):
    def test_states(self):
        guard = SUBJECT._OneUse()
        with guard.claim():
            self.assertEqual(guard._state, "active")
        self.assertEqual(guard._state, "used")
        self.refused("handoff_required", lambda: guard.claim().__enter__())


if __name__ == "__main__":
    unittest.main()

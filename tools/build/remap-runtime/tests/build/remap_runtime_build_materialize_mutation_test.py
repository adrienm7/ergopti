# tools/build/remap-runtime/tests/build/remap_runtime_build_materialize_mutation_test.py
"""The owned source tree is the inventory's bytes, published once or not at all.

Covers: Published, TamperedInput, Publication.
"""

import os
import stat
import unittest
from types import SimpleNamespace
from unittest.mock import patch

from remap_runtime_build_owned_mutation_support import BUILD, OwnedCase, Refusal, put, sha


class Projection(SimpleNamespace):
    pass


class Case(OwnedCase):
    def setUp(self):
        super().setUp()
        self.factory.PreparedSource = Projection
        patcher = patch.object(BUILD, "_source_factory", lambda: self.factory)
        patcher.start()
        self.addCleanup(patcher.stop)
        self.upstream = self.base / "pristine"
        put(self.upstream / "sub/plain.txt", b"plain\n", 0o600)
        put(self.upstream / "tool.sh", b"#!/bin/sh\n", 0o700)
        put(self.upstream / "replaced.txt", b"before\n", 0o755)
        os.symlink("../missing", self.upstream / "sub/link")
        self.inventory = [
            ("vendor/module", "160000", "", ""),
            ("sub/plain.txt", "100644", "", sha(b"plain\n")),
            ("tool.sh", "100755", "", sha(b"#!/bin/sh\n")),
            ("replaced.txt", "100755", "", sha(b"before\n")),
            ("sub/link", "120000", "", sha(b"../missing")),
        ]
        self.replacements = [("replaced.txt", b"after\n"), ("extra/new.txt", b"new\n")]
        self.image = object()
        self.factory.answers["validate_staged_source"] = self.image

    def projection(self):
        return Projection(
            upstream=self.upstream,
            inventory=self.inventory,
            replacements=self.replacements,
        )

    def materialize(self, seconds=60, projection=None, owner=None):
        return BUILD.materialize_owned_source(
            projection or self.projection(),
            owner or self.owner,
            BUILD.time.monotonic() + seconds,
        )

    @property
    def destination(self):
        return self.owner / "upstream"

    def unpublished(self, code, message=None):
        error = self.refused(code, self.materialize, message)
        self.assertFalse(self.destination.exists())
        return error


class Published(Case):
    def test_the_tree_holds_the_inventory_with_fixed_modes_and_overlays(self):
        self.assertIs(self.materialize(), self.image)
        out = self.destination
        found = {
            str(path.relative_to(out))
            for path in out.rglob("*")
            if path.is_symlink() or not path.is_dir()
        }
        self.assertEqual(
            found,
            {"sub/plain.txt", "tool.sh", "replaced.txt", "sub/link", "extra/new.txt"},
        )
        self.assertFalse((out / "vendor").exists())
        self.assertEqual(os.readlink(out / "sub/link"), "../missing")
        for name, data, mode in (
            ("sub/plain.txt", b"plain\n", 0o644),
            ("tool.sh", b"#!/bin/sh\n", 0o755),
            ("replaced.txt", b"after\n", 0o755),
            ("extra/new.txt", b"new\n", 0o644),
        ):
            self.assertEqual((out / name).read_bytes(), data, name)
            self.assertEqual(stat.S_IMODE((out / name).stat().st_mode), mode, name)
        self.assertEqual([path.name for path in self.owner.iterdir()], ["upstream"])

    def test_the_folders_it_creates_are_private(self):
        self.materialize()
        for path in (self.destination, self.destination / "sub", self.destination / "extra"):
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o700, path)

    def test_the_factory_judges_the_source_then_the_staging_then_the_publication(self):
        self.materialize()
        self.assertEqual(
            self.factory.names(),
            [
                "revalidate_owned_source",
                "validate_staged_source",
                "revalidate_owned_source",
                "validate_staged_source",
                "current_staged_source",
            ],
        )
        staged, published = self.factory.calls[1], self.factory.calls[3]
        self.assertTrue(staged[2].name.startswith(".owned-source-staging-"), staged[2])
        self.assertEqual(published[2], self.destination)
        self.assertIs(self.factory.calls[4][1], self.image)


class TamperedInput(Case):
    def test_only_the_factory_projection_is_accepted(self):
        forged = SimpleNamespace(**vars(self.projection()))
        self.refused(
            "source_identity",
            lambda: self.materialize(projection=forged),
            "The source projection is not the actual fixed factory result",
        )
        self.assertEqual(self.factory.calls, [])

    def test_a_tracked_file_edited_since_the_inventory_is_refused(self):
        (self.upstream / "tool.sh").write_bytes(b"#!/bin/sh\nrm\n")
        self.unpublished(
            "source_identity", "An actual tracked input differs from the factory inventory"
        )

    def test_a_hard_linked_input_is_refused(self):
        os.link(self.upstream / "tool.sh", self.base / "other-name")
        self.unpublished("unsafe_path")

    def test_a_tracked_link_replaced_by_a_file_is_refused(self):
        (self.upstream / "sub/link").unlink()
        put(self.upstream / "sub/link", b"../missing", 0o644)
        self.unpublished(
            "source_identity", "A tracked symbolic link changed its physical type or owner"
        )

    def test_a_retargeted_link_is_refused(self):
        (self.upstream / "sub/link").unlink()
        os.symlink("/etc/passwd", self.upstream / "sub/link")
        self.unpublished(
            "source_identity", "The genuine tracked link changed during materialization"
        )

    def test_a_link_swapped_while_it_is_read_is_refused(self):
        real = BUILD.os.readlink

        def swapping(path):
            value = real(path)
            (self.upstream / "sub/link").unlink()
            os.symlink(value, self.upstream / "sub/link")
            return value

        with patch.object(BUILD.os, "readlink", swapping):
            self.unpublished(
                "source_identity", "The genuine tracked link changed during materialization"
            )

    def test_an_unknown_mode_is_refused(self):
        self.inventory[1] = ("sub/plain.txt", "100666", "", sha(b"plain\n"))
        self.unpublished("source_identity", "Unknown tracked mode")

    def test_names_that_leave_the_staging_are_refused(self):
        for relative in ("../escape", "/etc/passwd", "sub/../tool.sh"):
            for where in ("inventory", "replacements"):
                with self.subTest(relative=relative, where=where):
                    self.setUp()
                    if where == "inventory":
                        self.inventory = [(relative, "100644", "", "0" * 64)]
                    else:
                        self.replacements = [(relative, b"x")]
                    self.unpublished("unsafe_path")


class Publication(Case):
    def test_an_expired_deadline_touches_nothing(self):
        self.refused("phase_deadline", lambda: self.materialize(-1))
        self.assertEqual(list(self.owner.iterdir()), [])
        self.assertEqual(self.factory.calls, [])

    def test_the_staging_may_not_overlap_the_pristine_source(self):
        inside = self.upstream / "owner"
        inside.mkdir(mode=0o700)
        self.upstream.chmod(0o700)
        for owner in (self.upstream, inside):
            with self.subTest(owner=owner.name):
                self.refused(
                    "unsafe_path",
                    lambda: self.materialize(owner=owner),
                    "Detached owned staging overlaps the retained pristine source",
                )
        self.assertEqual(self.factory.calls, [])

    def test_an_existing_destination_is_never_replaced(self):
        for kind in ("folder", "dangling link"):
            with self.subTest(kind=kind):
                self.setUp()
                if kind == "folder":
                    self.destination.mkdir()
                else:
                    os.symlink("nowhere", self.destination)
                self.refused(
                    "unsafe_path",
                    self.materialize,
                    "The owned source destination already exists",
                )
                self.assertEqual(self.factory.calls, [])

    def test_a_refused_staging_is_kept_and_not_published(self):
        def refuse():
            raise Refusal("source_changed")

        self.factory.hooks["validate_staged_source"] = refuse
        self.unpublished("source_changed", "The fixed actual source operation refused")
        self.assertEqual(len(list(self.owner.glob(".owned-source-staging-*"))), 1)

    def test_an_owner_changed_before_publication_is_refused(self):
        def replaced():
            self.owner.rename(self.base / "old")
            self.owner.mkdir(mode=0o700)

        self.factory.hooks["validate_staged_source"] = replaced
        self.unpublished("owner_identity", "The owned staging root changed before publication")

    def test_a_destination_taken_at_the_last_moment_is_refused(self):
        taken = []

        def take():
            if not taken:
                taken.append(True)
            else:
                self.destination.mkdir()

        self.factory.hooks["revalidate_owned_source"] = take
        self.refused("unsafe_path", self.materialize, "Exclusive owned publication refused")
        self.assertEqual(list(self.destination.iterdir()), [])

    def test_a_reserved_destination_that_is_not_empty_is_refused(self):
        real = BUILD._directory_identity

        def filling(info):
            if self.destination.is_dir():
                (self.destination / "foreign").write_bytes(b"x")
            return real(info)

        with patch.object(BUILD, "_directory_identity", filling):
            self.refused(
                "owner_identity",
                self.materialize,
                "The reserved owned source destination changed",
            )
        self.assertEqual([path.name for path in self.destination.iterdir()], ["foreign"])


if __name__ == "__main__":
    unittest.main()

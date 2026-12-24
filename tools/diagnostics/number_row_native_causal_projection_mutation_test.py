#!/usr/bin/env python3
# tools/diagnostics/number_row_native_causal_projection_mutation_test.py
"""Composed projections and historical controls of number_row_native_causal.py."""

import json
import os
import unittest
from pathlib import Path
from unittest import mock

import number_row_native_causal as core
from number_row_causal_mutation_support import (
    AUXILIARY,
    NEEDLE,
    PRODUCER,
    REMAP,
    WithWorld,
    sha,
)


class Projections(WithWorld):
    """A composed projection with one approved auxiliary row."""

    def setUp(self):
        super().setUp()
        world = self.world
        for path in REMAP + world.network:
            world.write(path, world.old[path])
        world.head = world.commit()
        self.record = world.record(AUXILIARY)
        self.use(self.record)

    def use(self, envelope):
        world = self.world
        self.envelope = envelope
        self.approval_path, self.approval_sha = self.approval(envelope)
        self.composition = core.create_composition(
            world.repo, world.head, world.recipe_path, self.approval_path, self.approval_sha
        )
        self.composition_path = world.put("composition.json", self.composition)
        self.composition_sha = sha(self.composition_path.read_bytes())

    def arguments(self):
        world = self.world
        return (
            world.repo,
            world.head,
            world.recipe_path,
            self.approval_path,
            self.approval_sha,
            self.composition_path,
            self.composition_sha,
        )

    def materialize(self):
        self.destination = self.world.fresh("projection")
        self.evidence = self.world.fresh("evidence")
        return core.materialize_composed_projection(
            *self.arguments(), self.destination, self.evidence
        )

    def verify(self, root=None, original=None):
        return core.verify_composed_projection(
            *self.arguments(),
            self.destination if root is None else root,
            self.world.old[PRODUCER] if original is None else original,
        )

    def test_the_projection_has_one_omission_and_full_provenance(self):
        proof = self.materialize()
        world = self.world
        mutated = world.old[PRODUCER].replace(NEEDLE, b"true")
        expected = {**world.old, AUXILIARY: world.new[AUXILIARY], PRODUCER: mutated}
        self.assertEqual(
            {
                p.relative_to(self.destination).as_posix(): p.read_bytes()
                for p in self.destination.rglob("*")
                if p.is_file()
            },
            expected,
        )
        self.assertEqual(
            (self.evidence / "NumberRowSourceProbe.original.swift").read_bytes(),
            world.old[PRODUCER],
        )
        text = (self.evidence / "actual-git-projection.json").read_text()
        self.assertEqual(text, json.dumps(proof, sort_keys=True) + "\n")
        rows = {row["path"]: row for row in proof.pop("paths")}
        self.assertIsNone(rows[PRODUCER]["projected_git_blob"])
        self.assertEqual(rows[PRODUCER]["projected_sha256"], sha(mutated))
        self.assertEqual(rows[AUXILIARY]["projected_git_blob"], rows[AUXILIARY]["git_blob"])
        self.assertEqual(rows[AUXILIARY]["projected_sha256"], sha(world.new[AUXILIARY]))
        self.assertEqual(
            {
                k: proof[k]
                for k in (
                    "actual_commit",
                    "historical_recipe_sha256",
                    "composition_sha256",
                    "source_approval_sha256",
                    "approved_auxiliary_source_commit",
                )
            },
            {
                "actual_commit": world.head,
                "historical_recipe_sha256": core.MANIFEST_SHA,
                "composition_sha256": self.composition_sha,
                "source_approval_sha256": self.approval_sha,
                "approved_auxiliary_source_commit": world.published,
            },
        )
        self.assertNotIn("approved_auxiliary_sources", proof)

    def test_a_list_approval_publishes_its_reviewed_sources(self):
        self.use(self.world.envelope([AUXILIARY]))
        proof = self.materialize()
        record = self.envelope["approvals"][0]
        self.assertEqual(
            proof["approved_auxiliary_sources"],
            [
                {
                    key: record[key]
                    for key in (
                        "path",
                        "published_source_commit",
                        "git_blob",
                        "sha256",
                        "source_review_sha256",
                    )
                }
            ],
        )
        self.assertNotIn("approved_auxiliary_source_commit", proof)
        self.assertEqual(
            (proof["actual_commit"], proof["source_approval_sha256"]),
            (self.world.head, self.approval_sha),
        )
        self.assertEqual(proof["composition_sha256"], self.composition_sha)
        self.assertEqual(proof["historical_recipe_sha256"], core.MANIFEST_SHA)

    def test_the_root_must_be_an_outside_regular_directory(self):
        self.materialize()
        message = "outside regular projection required"
        (self.world.root / "link").symlink_to(self.destination)
        inside = self.world.repo / "p"
        inside.mkdir()
        for root in (self.world.root / "link", self.world.root / "no", inside, self.world.root):
            self.refused(message, self.verify, root)

    def test_extra_missing_irregular_or_changed_members_are_refused(self):
        self.materialize()
        extra = self.destination / "extra"
        extra.write_bytes(b"")
        self.refused("exact ninety-nine composed projection inputs required", self.verify)
        extra.unlink()
        os.mkfifo(extra)
        self.refused("regular projection members required", self.verify)
        extra.unlink()
        extra.symlink_to(self.destination / PRODUCER)
        self.refused("regular projection members required", self.verify)
        extra.unlink()
        self.refused("original producer detached from actual Git", self.verify, original=b"other")
        (self.destination / AUXILIARY).write_bytes(b"edited")
        self.refused("composed projection source image refused: " + AUXILIARY, self.verify)

    def test_materializing_needs_fresh_separate_outside_directories(self):
        world = self.world
        good_destination, good_evidence = world.fresh("d"), world.fresh("e")
        full = world.fresh("full")
        (full / "x").write_bytes(b"")
        inside = world.repo / "in"
        inside.mkdir()
        (world.root / "link").symlink_to(good_destination)
        (world.root / "elink").symlink_to(good_evidence)
        nested = good_destination / "n"
        projection = "fresh empty outside projection required"
        for destination in (world.root / "link", world.root / "no", full, inside):
            self.refused(
                projection,
                core.materialize_composed_projection,
                *self.arguments(),
                destination,
                good_evidence,
            )
        separate = "fresh separate outside evidence required"
        outer = world.fresh("outer")
        (outer / "destination").mkdir()
        for destination, evidence in (
            (good_destination, world.root / "elink"),
            (good_destination, world.root / "no"),
            (good_destination, full),
            (good_destination, inside),
            (good_destination, good_destination),
            (outer / "destination", outer),
        ):
            self.refused(
                separate,
                core.materialize_composed_projection,
                *self.arguments(),
                destination,
                evidence,
            )
        nested.mkdir()
        self.refused(
            projection,
            core.materialize_composed_projection,
            *self.arguments(),
            good_destination,
            nested,
        )
        self.assertEqual(os.listdir(good_evidence), [])

    def test_a_directory_holding_the_repository_is_refused(self):
        world = self.world
        holder = Path(self.folder())
        with mock.patch.object(Path, "iterdir", lambda path: iter(())):
            self.refused(
                "fresh empty outside projection required",
                core.materialize_composed_projection,
                *self.arguments(),
                world.root,
                holder,
            )
            self.refused(
                "fresh separate outside evidence required",
                core.materialize_composed_projection,
                *self.arguments(),
                holder,
                world.root,
            )

    def controls(self, destination=None, evidence=None, projection=None):
        return core.materialize_historical_controls(
            *self.arguments(),
            destination or self.world.fresh("controls"),
            evidence or self.evidence,
            projection or self.destination,
        )

    def test_the_historical_controls_keep_every_old_byte_but_the_omission(self):
        self.materialize()
        world = self.world
        proof = self.controls()
        destination = world.root / "controls"
        mutated = world.old[PRODUCER].replace(NEEDLE, b"true")
        for path, data in world.old.items():
            self.assertEqual(
                (destination / path).read_bytes(), mutated if path == PRODUCER else data, path
            )
        rows = {row["path"]: row for row in proof.pop("paths")}
        self.assertEqual(
            rows[AUXILIARY],
            {
                "path": AUXILIARY,
                "historical_commit": world.original_head,
                "git_blob": world.blob(world.old[AUXILIARY]),
                "sha256": sha(world.old[AUXILIARY]),
                "mode": "100644",
                "projected_sha256": sha(world.old[AUXILIARY]),
                "projected_git_blob": world.blob(world.old[AUXILIARY]),
            },
        )
        self.assertIsNone(rows[PRODUCER]["projected_git_blob"])
        self.assertEqual(rows[PRODUCER]["projected_sha256"], sha(mutated))
        self.assertEqual(
            proof,
            {
                "schema": 1,
                "role": "historical-original-53-controls-only-not-current-native-source",
                "actual_orchestrating_commit": world.head,
                "historical_source_commit": world.original_head,
                "historical_recipe_sha256": core.MANIFEST_SHA,
                "source_approval_sha256": self.approval_sha,
                "composition_sha256": self.composition_sha,
                "native_execution": "UNRUN",
                "native_source_projection": False,
            },
        )
        written = json.loads((self.evidence / "historical-controls-projection.json").read_text())
        self.assertEqual(written, {**proof, "paths": list(rows.values())})

    def test_the_controls_directories_are_outside_and_separate(self):
        self.materialize()
        world = self.world
        evidence = "outside regular historical-control evidence required"
        inside = world.repo / "in"
        inside.mkdir()
        (world.root / "elink").symlink_to(self.evidence)
        for other in (world.root / "elink", world.root / "no", inside, world.root):
            self.refused(evidence, self.controls, world.root / "unused", other)
        fresh = "fresh empty historical-controls directory required"
        empty = world.fresh("empty")
        (world.root / "dlink").symlink_to(empty)
        full = world.fresh("full")
        (full / "x").write_bytes(b"")
        for destination in (world.root / "dlink", world.root / "no", full):
            self.refused(fresh, self.controls, destination)
        separate = "separate outside historical-controls directory required"
        for parent in (inside, self.evidence, self.destination):
            target = parent / "target"
            target.mkdir()
            if parent == self.destination:
                with mock.patch.object(core, "verify_composed_projection"):
                    self.refused(separate, self.controls, target)
            else:
                self.refused(separate, self.controls, target)
            target.rmdir()

    def test_an_original_row_or_producer_that_changed_is_refused(self):
        self.materialize()
        world = self.world
        real = core._git_input

        def drift(repo, head, path):
            data, blob, mode = real(repo, head, path)
            if head == world.original_head and path == PRODUCER and drift.armed:
                return data, "0" * 40, mode
            return data, blob, mode

        def arm(*arguments, **options):
            drift.armed = True

        drift.armed = False
        with (
            mock.patch.object(core, "_git_input", drift),
            mock.patch.object(core, "verify_composed_projection", arm),
        ):
            self.refused("original historical-control source input refused", self.controls)


if __name__ == "__main__":
    unittest.main()

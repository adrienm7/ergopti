#!/usr/bin/env python3
# tools/diagnostics/macos/number-row/tests/number_row_native_causal_joins_test.py
"""Linked roots, late joins and evidence bytes of number_row_native_causal.py.

Git answers from memory.
"""

import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import number_row_current_network_causal as network
import number_row_native_causal as core
import number_row_native_causal_projection_mutation_test as projection
import number_row_native_causal_verdict_mutation_test as verdict
from number_row_causal_fake_git_support import FakeGit
from number_row_causal_mutation_support import (
    AUXILIARY,
    NEEDLE,
    PRODUCER,
    REMAP,
    SOURCES,
    WithWorld,
    sha,
)
from repo_paths import rel

OUTSIDE = "fresh empty outside projection required"


class Constants(unittest.TestCase):
    def test_the_transport_digest_is_the_one_the_companion_pins(self):
        transport = rel("tools", "diagnostics/macos/xctest/tis_evidence_transport.cjs")
        self.assertEqual(core.TRANSPORT_SHA, network.FIXED_SOURCE_PINS[transport])

    def test_an_ordinary_line_naming_an_assertion_is_no_error(self):
        log = verdict.red_log() + "note: XCTAssertThrowsError is what line 321 calls\n"
        result = verdict.Verdict().evaluate(log=log)
        self.assertTrue(result["expected_red_received"])


class Names(FakeGit, WithWorld):
    def test_a_name_holding_a_tab_is_read_whole(self):
        world = self.world
        world.write("a\tb", b"x")
        head = world.commit()
        self.assertEqual(
            core._git_input(world.repo, head, "a\tb"), (b"x", world.blob(b"x"), "100644")
        )


class Linked(FakeGit, WithWorld):
    """A repository reached through a link is still the repository."""

    def setUp(self):
        super().setUp()
        self.alias = self.world.root / "alias"
        self.alias.symlink_to(self.world.repo)

    def test_the_first_projection_refuses_linked_roots(self):
        world = self.world
        arguments = (world.original_head, world.recipe_path)
        world.git("reset", "-q", "--hard", world.original_head)
        link = world.root / "link"
        link.symlink_to(world.repo / "new")
        for repo, destination in ((self.alias, world.repo / "new"), (world.repo, link)):
            self.refused(
                "fresh outside projection required",
                core.materialize_projection,
                repo,
                *arguments,
                destination,
            )
        self.assertFalse((world.repo / "new").exists())

    def test_a_refused_mutation_writes_nothing(self):
        world = self.world
        world.git("reset", "-q", "--hard", world.original_head)
        destination = world.root / "first"
        with mock.patch.object(core, "TEST_SHA", "0" * 64):
            self.refused(
                "original producer/test source unavailable",
                core.materialize_projection,
                world.repo,
                world.original_head,
                world.recipe_path,
                destination,
            )
        self.assertFalse(destination.exists())

    def test_a_producer_with_two_needles_is_named_as_the_wrong_source(self):
        world = self.world
        original = b"let a = " + NEEDLE + b"\nlet b = " + NEEDLE + b"\n"
        root = world.fresh("copy")
        for path, data in world.old.items():
            (root / path).parent.mkdir(parents=True, exist_ok=True)
            (root / path).write_bytes(data)
        (root / PRODUCER).write_bytes(original.replace(NEEDLE, b"true", 1))
        self.refused(
            "original producer/test source unavailable",
            core.verify_projection,
            world.recipe_path,
            root,
            original,
        )


class Joins(FakeGit, WithWorld):
    """One approved auxiliary row, and changes made while it is read again."""

    arguments = projection.Projections.arguments
    materialize = projection.Projections.materialize
    verify = projection.Projections.verify
    use = projection.Projections.use
    DRIFT = "reviewed actual source input drift refused: " + REMAP[0]

    def setUp(self):
        FakeGit.setUp(self)
        world = self.world
        for path in REMAP + world.network:
            world.write(path, world.old[path])
        world.head = world.commit()
        self.record = world.record(AUXILIARY)
        self.use(self.record)

    def drift(self):
        (self.world.repo / REMAP[0]).write_bytes(b"drift")

    def controls(self, destination=None, evidence=None):
        return core.materialize_historical_controls(
            *self.arguments(),
            destination or self.world.fresh("controls"),
            evidence or self.evidence,
            self.destination,
        )

    def after(self, owner, name, change, at=1):
        """Runs a change once, after the given call of a function."""
        real, calls = getattr(owner, name), []

        def call(*arguments, **options):
            answer = real(*arguments, **options)
            calls.append(1)
            if len(calls) == at:
                change()
            return answer

        return mock.patch.object(owner, name, call)

    def test_a_linked_repository_still_reads_its_current_sources(self):
        legacy, approval, composition = core._composition_contract(
            self.world.recipe_path, self.approval_path, self.approval_sha
        )
        alias = self.world.root / "alias"
        alias.symlink_to(self.world.repo)
        inputs, _ = core._current_composition_inputs(
            alias, self.world.head, legacy, approval, composition
        )
        self.assertEqual(inputs[PRODUCER], self.world.old[PRODUCER])

    def test_a_linked_repository_still_refuses_an_inside_destination(self):
        self.materialize()
        world = self.world
        inside = world.repo / "inside"
        inside.mkdir()
        alias = world.root / "alias"
        alias.symlink_to(world.repo)
        arguments = (alias, *self.arguments()[1:])
        self.refused(
            "outside regular projection required",
            core.verify_composed_projection,
            *arguments,
            inside,
            world.old[PRODUCER],
        )
        self.refused(
            OUTSIDE,
            core.materialize_composed_projection,
            *arguments,
            inside,
            world.fresh("e"),
        )
        self.refused(
            "separate outside historical-controls directory required",
            core.materialize_historical_controls,
            *arguments,
            inside,
            self.evidence,
            self.destination,
        )

    def test_a_refused_mutation_leaves_the_destination_empty(self):
        destination = self.world.fresh("d")
        with mock.patch.object(core, "TEST_SHA", "0" * 64):
            self.refused(
                "original producer/test source unavailable",
                core.materialize_composed_projection,
                *self.arguments(),
                destination,
                self.world.fresh("e"),
            )
        self.assertEqual(list(destination.iterdir()), [])

    def test_a_source_changed_during_the_verification_is_refused(self):
        self.materialize()
        with self.after(core, "verify_mutation", self.drift):
            self.refused(self.DRIFT, self.verify)

    def test_a_recipe_changed_while_controls_are_written_is_refused(self):
        self.materialize()

        def tamper():
            self.world.recipe_path.write_bytes(b"{}")

        with self.after(core, "verify_mutation", tamper, at=2):
            self.refused("pinned projection recipe refused", self.controls)

    def test_a_source_changed_before_the_control_proof_publishes_nothing(self):
        self.materialize()
        with self.after(core, "verify_projection", self.drift):
            self.refused(self.DRIFT, self.controls)
        self.assertFalse((self.evidence / "historical-controls-projection.json").exists())

    def test_a_source_changed_while_the_control_proof_is_written_is_refused(self):
        self.materialize()
        with self.after(core.json, "dump", self.drift):
            self.refused(self.DRIFT, self.controls)

    def test_the_control_proof_is_one_sorted_line(self):
        self.materialize()
        proof = self.controls()
        written = (self.evidence / "historical-controls-projection.json").read_text()
        self.assertEqual(written, json.dumps(proof, sort_keys=True) + "\n")


class Companion(FakeGit, unittest.TestCase):
    def test_a_pinned_name_holding_a_tab_is_admitted(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        repo = Path(folder.name).resolve()
        pinned = SOURCES + "a\tb"
        files = {pinned: b"pinned", network.COMPANION_PATH: b"companion"}
        self.operate(repo, ["init", "-q"])
        for path, data in files.items():
            (repo / path).parent.mkdir(parents=True, exist_ok=True)
            (repo / path).write_bytes(data)
        head = self.repositories[repo].commit()
        with mock.patch.object(network, "FIXED_SOURCE_PINS", {pinned: sha(b"pinned")}):
            self.assertEqual(network.source_frame(repo, head, sha(b"companion")), files)


if __name__ == "__main__":
    unittest.main()

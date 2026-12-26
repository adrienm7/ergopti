#!/usr/bin/env python3
# tools/diagnostics/macos/number-row/tests/number_row_native_causal_mutation_test.py
"""Git reads and current-input joins of number_row_native_causal.py."""

import json
import subprocess
import unittest
from unittest import mock

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import number_row_native_causal as core
from number_row_causal_mutation_support import (
    AUXILIARY,
    PRODUCER,
    REMAP,
    TESTS,
    WithWorld,
    World,
    sha,
)


class GitInputs(WithWorld):
    def test_bytes_blob_and_mode_come_from_the_named_commit(self):
        world = self.world
        self.assertEqual(
            core._git_input(world.repo, world.original_head, AUXILIARY),
            (world.old[AUXILIARY], world.blob(world.old[AUXILIARY]), "100644"),
        )
        (world.repo / AUXILIARY).chmod(0o755)
        head = world.commit()
        self.assertEqual(core._git_input(world.repo, head, AUXILIARY)[2], "100755")

    def test_absent_many_or_irregular_entries_are_refused(self):
        world = self.world
        self.refused(
            "one exact Git source path required", core._git_input, world.repo, world.head, "no"
        )
        (world.repo / "link").symlink_to("x")
        head = world.commit()
        for path in ("link", "apps"):
            self.refused(
                "regular Git source input required", core._git_input, world.repo, head, path
            )

    def test_a_pattern_that_names_another_path_is_refused(self):
        with mock.patch.object(
            core.subprocess, "check_output", return_value=b"100644 blob " + b"a" * 40 + b"\tb\0"
        ):
            self.refused("regular Git source input required", core._git_input, "r", "h", "a")


class CurrentInputs(WithWorld):
    def composed(self, envelope):
        path, digest = self.approval(envelope)
        return core._composition_contract(self.world.recipe_path, path, digest)

    def inputs(self, envelope=None, head=None):
        legacy, approval, composition = self.composed(envelope or self.world.record(AUXILIARY))
        return core._current_composition_inputs(
            self.world.repo, head or self.world.head, legacy, approval, composition
        )

    def both(self):
        return (self.world.record(AUXILIARY), self.world.envelope([AUXILIARY]))

    def test_the_current_bytes_and_their_provenance(self):
        world = self.world
        for path in REMAP + world.network:
            world.write(path, world.old[path])
        world.head = world.commit()
        for envelope in self.both():
            inputs, provenance = self.inputs(envelope)
            self.assertEqual(inputs, {**world.old, AUXILIARY: world.new[AUXILIARY]})
            self.assertEqual(
                provenance[2],
                {
                    "path": AUXILIARY,
                    "historical_commit": world.original_head,
                    "historical_git_blob": world.blob(world.old[AUXILIARY]),
                    "historical_sha256": sha(world.old[AUXILIARY]),
                    "actual_commit": world.head,
                    "git_blob": world.blob(world.new[AUXILIARY]),
                    "sha256": sha(world.new[AUXILIARY]),
                    "mode": "100644",
                },
            )

    def restore_unapproved(self):
        for path in REMAP + self.world.network:
            self.world.write(path, self.world.old[path])
        self.world.head = self.world.commit()

    def test_a_moved_head_or_an_abbreviated_commit_is_refused(self):
        self.restore_unapproved()
        self.refused("actual current source commit changed", self.inputs, head=self.world.published)
        with mock.patch.object(core.subprocess, "check_output", return_value="abc\n"):
            self.refused("actual full source commit required", self.inputs, head="abc")

    def test_the_approved_commit_must_be_an_ancestor_with_that_image(self):
        self.restore_unapproved()
        world = self.world
        branch = world.git("commit-tree", world.published + "^{tree}", "-m", "side").strip()
        record = world.record(AUXILIARY, published_source_commit=branch)
        for envelope in (record, {**world.envelope([AUXILIARY]), "approvals": [record]}):
            self.refused("approved committed source is not an ancestor", self.inputs, envelope)
        for change in (
            {"published_source_commit": world.original_head},
            {"git_blob": "1" * 40},
            {"sha256": "1" * 64},
        ):
            record = world.record(AUXILIARY, **change)
            envelope = {**world.envelope([AUXILIARY]), "approvals": [record]}
            for value in (record, envelope):
                self.refused("approved committed auxiliary tuple refused", self.inputs, value)

    def test_an_executable_approved_image_is_refused(self):
        world = self.world
        (world.repo / AUXILIARY).chmod(0o755)
        self.restore_unapproved()
        world.published = world.head
        for envelope in self.both():
            self.refused("approved committed auxiliary tuple refused", self.inputs, envelope)

    def test_historical_rows_must_match_the_historical_commit(self):
        self.restore_unapproved()
        legacy, approval, composition = self.composed(self.world.record(AUXILIARY))
        for key in ("git_blob", "sha256"):
            changed = json.loads(json.dumps(legacy))
            changed["paths"][0][key] = "0" * len(changed["paths"][0][key])
            self.refused(
                "immutable historical Git input refused",
                core._current_composition_inputs,
                self.world.repo,
                self.world.head,
                changed,
                approval,
                composition,
            )
        for key in ("git_blob", "sha256"):
            changed = json.loads(json.dumps(composition))
            changed["paths"][0][key] = "0" * len(changed["paths"][0][key])
            self.refused(
                "reviewed actual source input drift refused: " + PRODUCER,
                core._current_composition_inputs,
                self.world.repo,
                self.world.head,
                legacy,
                approval,
                changed,
            )

    def test_a_drifted_mode_working_file_or_link_is_refused(self):
        self.restore_unapproved()
        world = self.world
        target = world.repo / World.FILLERS[0]
        drift = "reviewed actual source input drift refused: " + World.FILLERS[0]
        target.write_bytes(b"edited")
        self.refused(drift, self.inputs)
        target.unlink()
        self.refused("regular current source image required", self.inputs)
        (world.root / "outside").write_bytes(world.old[World.FILLERS[0]])
        target.symlink_to(world.root / "outside")
        self.refused("regular current source image required", self.inputs)
        target.unlink()
        target.write_bytes(world.old[World.FILLERS[0]])
        target.chmod(0o755)
        world.head = world.commit()
        self.refused(drift, self.inputs)

    def test_a_folder_redirected_outside_is_refused(self):
        self.restore_unapproved()
        folder = self.world.repo / TESTS
        folder.rename(self.world.root / "moved")
        folder.symlink_to(self.world.root / "moved")
        self.refused("regular current source image required", self.inputs)

    def test_a_head_that_moves_during_the_reads_is_refused(self):
        self.restore_unapproved()
        answers = iter([self.world.head + "\n", "0" * 40 + "\n"])
        real = subprocess.check_output

        def check(command, **options):
            if command[1] == "rev-parse":
                return next(answers)
            return real(command, **options)

        with mock.patch.object(core.subprocess, "check_output", side_effect=check):
            self.refused("actual current source commit changed", self.inputs)


if __name__ == "__main__":
    unittest.main()

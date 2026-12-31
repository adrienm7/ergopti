# tools/diagnostics/macos/number-row/tests/number_row_current_network_causal_reasons_mutation_test.py
"""Every refusal of the current-network contract names the clause that refused."""

import sys
import copy
import shutil
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (the generated projection)

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import number_row_current_network_causal as subject
import number_row_current_network_causal_admission_mutation_test as admission
import number_row_native_causal as core
from number_row_causal_mutation_support import PRODUCER, TEST_PATH, Composed, Refusals, sha


class Contract(Composed):
    def judged(self, reason, change=None, composition=None):
        value = self.world.envelope(tuple(subject.CURRENT_NETWORK_ROLES))
        if change:
            change(value)
        path, digest = self.put("changed", value)
        self.refused(
            reason,
            subject._current_network_contract,
            core,
            self.world.recipe_path,
            self.base,
            self.base_sha,
            path,
            digest,
            composition,
        )

    def test_the_base_approval_is_the_historical_two_roles(self):
        arguments = (core, self.world.recipe_path, self.base)
        self.refused(
            "exact historical two-role base approval required",
            subject._current_network_contract,
            *arguments,
            "0" * 64,
            self.network,
            self.network_sha,
        )
        with mock.patch.object(subject, "CURRENT_NETWORK_BASE_PATHS", ("other",)):
            self.judged("exact historical two-role base required")

    def test_each_envelope_and_role_clause(self):
        envelope = "exact independently received four-role network envelope required"
        role = "exact ordered current network source role required"
        identity = "externally received network source identity required"

        def first(value):
            return value["approvals"][0]

        for reason, change in (
            (envelope, lambda v: v["approvals"].pop()),
            (role, lambda v: first(v).update(extra=1)),
            (role, lambda v: v["approvals"].reverse()),
            (
                "exact received network source tuple required",
                lambda v: first(v).update(sha256="0" * 64),
            ),
            (identity, lambda v: first(v).update(published_source_commit="c" * 39)),
            (identity, lambda v: first(v).update(source_review_sha256=None)),
        ):
            with self.subTest(reason=reason):
                self.judged(reason, change)

    def test_the_predecessor_must_be_the_historical_row(self):
        changed = copy.deepcopy(subject.CURRENT_NETWORK_ROLES)
        path = next(iter(changed))
        changed[path] = ("0" * 40, "0" * 64, *changed[path][2:])

        def change(value):
            value["approvals"][0].update(original_git_blob="0" * 40, original_sha256="0" * 64)

        with mock.patch.object(subject, "CURRENT_NETWORK_ROLES", changed):
            self.judged("immutable network source predecessor required", change)

    def test_a_received_composition_must_be_the_closed_one(self):
        self.judged(
            "exact closed six-role current network composition required", composition={"schema": 2}
        )


class Projection(Composed):
    def setUp(self):
        super().setUp()
        world = self.world
        composition = subject.create_current_network_composition(
            core, world.repo, world.head, *self.arguments()
        )
        self.composition, self.composition_sha = self.put("composition", composition)
        self.destination = world.fresh("projection")
        self.proof = subject.materialize_current_network_projection(
            core,
            world.repo,
            world.head,
            world.recipe_path,
            self.base,
            self.base_sha,
            self.composition,
            self.composition_sha,
            self.destination,
            world.fresh("evidence"),
            network_approval_path=self.network,
            network_approval_sha=self.network_sha,
        )

    def arguments(self):
        return (
            self.world.recipe_path,
            self.base,
            self.base_sha,
            self.network,
            self.network_sha,
        )

    def verify(self, root=None, original=None):
        world = self.world
        return subject.verify_current_network_projection(
            core,
            world.repo,
            world.head,
            world.recipe_path,
            self.base,
            self.base_sha,
            self.composition,
            self.composition_sha,
            self.destination if root is None else root,
            world.old[PRODUCER] if original is None else original,
            network_approval_path=self.network,
            network_approval_sha=self.network_sha,
        )

    def test_the_proof_names_each_approved_source(self):
        approved = self.proof["approved_auxiliary_sources"]
        self.assertEqual(len(approved), 6)
        for row in approved:
            self.assertEqual(
                set(row),
                {"path", "published_source_commit", "git_blob", "sha256", "source_review_sha256"},
            )
            self.assertEqual(row["sha256"], sha(self.world.new[row["path"]]))
        self.assertEqual(self.proof["network_source_approval_sha256"], self.network_sha)
        self.assertEqual(self.verify(), self.proof)

    def test_the_root_is_a_separate_regular_folder(self):
        reason = "outside regular projection required"
        root = self.world.root
        (root / "link").symlink_to(self.destination)
        inside = self.world.repo / "inside"
        inside.mkdir()
        for other in (root / "link", root / "missing", inside, root):
            with self.subTest(other=other.name):
                self.refused(reason, self.verify, other)

    def test_members_images_and_original_are_exact(self):
        extra = self.destination / "extra"
        extra.write_bytes(b"")
        self.refused("exact ninety-nine composed projection inputs required", self.verify)
        extra.unlink()
        extra.symlink_to(self.destination / PRODUCER)
        self.refused("regular projection members required", self.verify)
        extra.unlink()
        self.refused(
            "original producer detached from actual Git", self.verify, self.destination, b"x"
        )
        (self.destination / TEST_PATH).write_bytes(b"changed")
        self.refused("composed projection source image refused: " + TEST_PATH, self.verify)

    def materialize(self, destination, evidence):
        world = self.world
        return subject.materialize_current_network_projection(
            core,
            world.repo,
            world.head,
            world.recipe_path,
            self.base,
            self.base_sha,
            self.composition,
            self.composition_sha,
            destination,
            evidence,
            network_approval_path=self.network,
            network_approval_sha=self.network_sha,
        )

    def test_the_destination_and_evidence_are_fresh_and_separate(self):
        root = self.world.root
        fresh = self.world.fresh
        inside = self.world.repo / "inside"
        inside.mkdir()
        (root / "link").symlink_to(fresh("target"))
        used = fresh("used")
        (used / "f").write_bytes(b"")
        for destination in (root / "link", root / "missing", used, inside):
            with self.subTest(destination=destination.name):
                self.refused(
                    "fresh empty outside projection required",
                    self.materialize,
                    destination,
                    fresh("e" + destination.name),
                )
        reason = "fresh separate outside evidence required"
        for name, evidence in (
            ("link", root / "link"),
            ("missing", root / "missing"),
            ("used", used),
            ("inside", inside),
        ):
            with self.subTest(evidence=name):
                self.refused(reason, self.materialize, fresh("d" + name), evidence)
        nested = fresh("outer")
        (nested / "inner").mkdir()
        self.refused(reason, self.materialize, fresh("d-same"), root / "d-same")


class Redirected(Refusals):
    """The admission controls' committed images, without rerunning those controls."""

    CORE = admission.Admission.CORE
    setUp = admission.Admission.setUp
    frame = admission.Admission.frame

    def test_a_folder_redirected_outside_the_repository_is_refused(self):
        folder = self.world.repo / rel("tools", "diagnostics/fixtures")
        shutil.move(folder, self.world.root / "moved")
        folder.symlink_to(self.world.root / "moved")
        self.refused("original or companion committed source binding refused", self.frame)

    def test_every_committed_pin_is_a_complete_digest(self):
        with mock.patch.object(subject, "FIXED_SOURCE_PINS", {}):
            self.assertEqual(list(self.frame()), [subject.COMPANION_PATH])


class Pins(unittest.TestCase):
    def test_every_pin_names_a_complete_sha256(self):
        for path, digest in subject.FIXED_SOURCE_PINS.items():
            self.assertRegex(digest, r"\A[0-9a-f]{64}\Z", path)
        for path, images in subject.CURRENT_NETWORK_ROLES.items():
            self.assertEqual([len(image) for image in images], [40, 64, 40, 64], path)


if __name__ == "__main__":
    unittest.main()

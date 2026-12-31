# tools/diagnostics/macos/number-row/tests/number_row_current_test_causal_projection_mutation_test.py
"""Materialization and verification of the outside current-test projection."""

import os
import unittest

from number_row_current_test_causal_support import (
    MUTATED,
    ORIGINAL,
    PRODUCER,
    TEST_PATH,
    TESTS,
    Controlled,
    core,
    git_row,
    inputs_145,
    sha,
    subject,
)


class Projection(Controlled):
    """The contract and Git joins are recorded fakes; the file system is real."""

    def setUp(self):
        super().setUp()
        self.root = self.folder()
        self.repo = self.fresh(self.root, "repo")
        self.inputs = inputs_145()
        self.legacy = {"permitted_omission": {"path": PRODUCER}}
        self.approved = {"approvals": [{"role": "one"}]}
        self.build = {"published_source_commit": "c" * 40}
        self.composition = {"paths": "expected"}
        self.contracts, self.reads = [], []

        def contract(*arguments):
            self.contracts.append(arguments)
            return self.legacy, self.approved, self.build, self.composition

        def read(*arguments):
            self.reads.append(arguments)
            provenance = [git_row(path, data) for path, data in self.inputs.items()]
            return self.inputs, provenance

        self.patch(subject, "current_build_contract", contract)
        self.patch(subject, "current_build_inputs", read)
        self.composition_path = self.root / "composition.json"
        self.composition_path.write_bytes(b'{"schema": 4}')
        self.composition_sha = sha(b'{"schema": 4}')
        self.head = "a" * 40
        self.approvals = ("contract", "test", "test-sha", "build", "build-sha")

    def assert_joined(self, count, last):
        first = (core, "network", *self.approvals)
        self.assertEqual(self.contracts[0], (*first, {"schema": 4}))
        self.assertEqual(self.contracts[1:], [(*first, self.composition)] * (count - 1))
        read = (core, self.repo, self.head, self.legacy, self.approved, self.build, last)
        self.assertEqual(self.reads, [read] * len(self.reads))

    def arguments(self):
        return (core, "network", self.repo, self.head, *self.approvals)


class Verification(Projection):
    def setUp(self):
        super().setUp()
        self.projection = self.fresh(self.root, "projection")
        self.project(MUTATED)

    def project(self, producer):
        for path, data in self.inputs.items():
            target = self.projection / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(producer if path == PRODUCER else data)

    def verify(self, root=None, original=ORIGINAL, leg=None):
        legs = () if leg is None else (leg,)
        return subject.verify_projection(
            *self.arguments(),
            self.composition_path,
            self.composition_sha,
            root or self.projection,
            original,
            *legs,
        )

    def paths(self, producer, blob):
        rows = []
        for path, data in self.inputs.items():
            image = producer if path == PRODUCER else data
            row = git_row(path, data)
            row.update(projected_sha256=sha(image), projected_git_blob=row["git_blob"])
            if path == PRODUCER:
                row["projected_git_blob"] = blob(row)
            rows.append(row)
        return rows

    def common(self, leg):
        return {
            "actual_commit": self.head,
            "historical_recipe_sha256": core.MANIFEST_SHA,
            "composition_sha256": self.composition_sha,
            "test_source_approval_sha256": "test-sha",
            "build_source_approval_sha256": "build-sha",
            "local_input_count": 145,
            "target_input_count": 140,
            "qualification_profile": None,
            "leg": leg,
            "signed_application_qualified": False,
            "external_dependency_native_receiving": "UNRUN",
            "approved_source_roles": self.approved["approvals"],
        }

    def test_receives_the_counterfactual(self):
        proof = self.verify()
        self.assertEqual(
            proof,
            {
                "original_producer_sha256": sha(ORIGINAL),
                "counterfactual_producer_sha256": sha(MUTATED),
                "historical_test_sha256": core.TEST_SHA,
                "test_sha256": sha(TESTS),
                "causal_assertion_line": 339,
                "image_role": "private-current-test-counterfactual-not-canonical-product",
                "counterfactual_git_blob": None,
                "paths": self.paths(MUTATED, lambda row: None),
                **self.common("counterfactual"),
            },
        )
        self.assert_joined(2, self.composition)
        self.assertEqual(len(self.reads), 2)

    def test_receives_the_positive(self):
        self.project(ORIGINAL)
        self.assertEqual(
            self.verify(leg="positive"),
            {
                "original_producer_sha256": sha(ORIGINAL),
                "test_sha256": sha(TESTS),
                "image_role": "private-current-positive-not-canonical-product",
                "paths": self.paths(ORIGINAL, lambda row: row["git_blob"]),
                **self.common("positive"),
            },
        )

    def test_refuses_another_leg_and_original(self):
        self.refused(
            "exact positive or counterfactual projection leg required", self.verify, leg="other"
        )
        self.refused("original producer detached from actual Git", self.verify, original=b"x")

    def test_refuses_an_image_of_the_other_leg(self):
        message = "current-test projected source image refused: " + PRODUCER
        self.refused(message, self.verify, leg="positive")
        self.project(ORIGINAL)
        self.refused(message, self.verify)

    def test_refuses_a_changed_input_image(self):
        (self.projection / TEST_PATH).write_bytes(TESTS + b" ")
        self.refused("current-test projected source image refused: " + TEST_PATH, self.verify)

    def test_refuses_an_irregular_or_overlapping_root(self):
        message = "outside regular current-test projection required"
        link = self.root / "link"
        link.symlink_to(self.projection)
        inside = self.fresh(self.repo, "inside")
        for root in (link, self.root / "absent", inside, self.root, self.repo):
            with self.subTest(root=root):
                self.refused(message, self.verify, root)

    def test_refuses_irregular_members(self):
        message = "regular current-test projection members required"
        member = self.projection / "odd"
        member.symlink_to(self.projection / PRODUCER)
        self.refused(message, self.verify)
        member.unlink()
        os.mkfifo(member)
        self.refused(message, self.verify)

    def test_refuses_another_membership(self):
        message = "exact complete current local projection inputs required"
        extra = self.projection / "extra"
        extra.write_bytes(b"")
        self.refused(message, self.verify)
        extra.unlink()
        (self.projection / TEST_PATH).unlink()
        self.refused(message, self.verify)
        del self.inputs[TEST_PATH]
        self.refused(message, self.verify)


class Materialization(Projection):
    def setUp(self):
        super().setUp()
        self.destination = self.fresh(self.root, "destination")
        self.evidence = self.fresh(self.root, "evidence")
        self.verified = []

        def verify(*arguments):
            self.verified.append(arguments)
            return {"proof": "é", "b": 1}

        self.patch(subject, "verify_projection", verify)

    def materialize(self, destination=None, evidence=None, leg=None):
        legs = () if leg is None else (leg,)
        return subject.materialize(
            *self.arguments(),
            self.composition_path,
            self.composition_sha,
            destination or self.destination,
            evidence or self.evidence,
            *legs,
        )

    def written(self, root):
        return {
            item.relative_to(root).as_posix(): item.read_bytes()
            for item in root.rglob("*")
            if item.is_file()
        }

    def check(self, leg, producer, chosen):
        proof = self.materialize(leg=chosen)
        self.assertEqual(proof, {"proof": "é", "b": 1})
        self.assertEqual(self.written(self.destination), {**self.inputs, PRODUCER: producer})
        self.assertEqual(
            self.written(self.evidence),
            {
                "NumberRowSourceProbe.original.swift": ORIGINAL,
                "actual-git-projection.json": b'{"b": 1, "proof": "\\u00e9"}\n',
            },
        )
        self.assertEqual(
            self.verified,
            [
                (
                    *self.arguments(),
                    self.composition_path,
                    self.composition_sha,
                    self.destination,
                    ORIGINAL,
                    leg,
                )
            ],
        )
        self.assert_joined(1, self.composition)

    def test_writes_the_counterfactual_by_default(self):
        self.check("counterfactual", MUTATED, None)

    def test_writes_the_positive(self):
        self.check("positive", ORIGINAL, "positive")

    def test_refuses_another_leg_before_writing(self):
        self.refused(
            "exact positive or counterfactual materialization leg required",
            self.materialize,
            leg="other",
        )
        self.assertEqual(list(self.destination.iterdir()), [])

    def test_refuses_an_unreviewed_fixture_before_writing(self):
        self.inputs[TEST_PATH] = TESTS + b" "
        self.refused("reviewed producer/current-test source required", self.materialize)
        self.assertEqual(list(self.destination.iterdir()), [])

    def test_refuses_an_unusable_directory(self):
        message = "fresh empty outside current-test directory required"
        link = self.root / "link"
        link.symlink_to(self.fresh(self.root, "target"))
        full = self.fresh(self.root, "full")
        (full / "f").write_bytes(b"")
        inside = self.fresh(self.repo, "inside")
        for bad in (link, full, inside, self.root / "full" / "f"):
            for name in ("destination", "evidence"):
                with self.subTest(bad=bad, name=name):
                    self.refused(message, self.materialize, **{name: bad})

    def test_refuses_a_directory_holding_the_repository(self):
        outer = self.fresh(self.root, "outer")
        self.patch(subject.Path, "iterdir", lambda item: iter(()))
        self.repo = self.fresh(outer, "repo")
        self.refused(
            "fresh empty outside current-test directory required",
            self.materialize,
            destination=outer,
        )

    def test_refuses_nested_projection_and_evidence(self):
        message = "separate current-test projection and evidence required"
        inner = self.fresh(self.destination, "inner")
        self.patch(subject.Path, "iterdir", lambda item: iter(()))
        self.refused(message, self.materialize, evidence=inner)
        self.refused(message, self.materialize, destination=inner, evidence=self.destination)


class Creation(Projection):
    def test_emits_the_composition_only_after_both_joins(self):
        self.assertIs(
            subject.create_composition(*self.arguments()),
            self.composition,
        )
        first = (core, "network", *self.approvals)
        self.assertEqual(self.contracts, [first, (*first, self.composition)])
        self.assertEqual(len(self.reads), 1)
        self.assertEqual(self.reads[0][-2:], (self.build, self.composition))


if __name__ == "__main__":
    unittest.main()

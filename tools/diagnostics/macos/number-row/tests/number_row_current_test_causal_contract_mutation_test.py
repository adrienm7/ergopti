# tools/diagnostics/macos/number-row/tests/number_row_current_test_causal_contract_mutation_test.py
"""The seven-role test contract and the closed current build roster."""

import copy
import json
import unittest
from types import SimpleNamespace

from number_row_current_test_causal_support import (
    CONTROLS,
    PRODUCER,
    REPOSITORY,
    TEST_PATH,
    TESTS,
    Controlled,
    World,
    core,
    inputs_145,
    sha,
    subject,
)

OTHER = "other/kept.swift"
ROSTER_ROLE = "reviewed-current-selected-carbon-local-build-input-roster"
RECEIVED_ROLE = "independently-reviewed-current-number-row-test"
BUILD_ROLE = "independently-reviewed-complete-current-carbon-local-inputs"


class Contracts(Controlled):
    """Fake predecessors, real closed-JSON reading, a controlled roster."""

    def setUp(self):
        super().setUp()
        self.patch(core, "TEST_SHA", "1" * 64)
        self.patch(subject, "CURRENT_TEST_BLOB", World.blob(TESTS))
        self.root = self.folder()
        self.images = inputs_145()
        self.historical = [PRODUCER, TEST_PATH, *list(CONTROLS)]
        old = {p: (World.blob(p.encode()), sha(p.encode())) for p in self.historical}
        old[TEST_PATH] = (old[TEST_PATH][0], core.TEST_SHA)
        self.legacy = {
            "original_test_source_unchanged": TEST_PATH,
            "permitted_omission": {"path": PRODUCER},
            "paths": [{"path": p, "git_blob": b, "sha256": s} for p, (b, s) in old.items()],
        }
        self.approved = {"approvals": [self.approval_row(OTHER_MEMBER)]}
        self.previous = {
            "schema": 2,
            "source_approval_sha256": "2" * 64,
            "network_source_approval_sha256": "3" * 64,
            "paths": [dict(row) for row in self.legacy["paths"]],
        }
        self.calls = []
        self.network = SimpleNamespace(_current_network_contract=self.predecessor)
        self.contract = ("recipe", "base", "base-sha", "network", "network-sha")
        self.record = {
            "schema": 1,
            "role": RECEIVED_ROLE,
            "path": TEST_PATH,
            "original_git_blob": old[TEST_PATH][0],
            "original_sha256": core.TEST_SHA,
            "published_source_commit": "c" * 40,
            "git_blob": subject.CURRENT_TEST_BLOB,
            "sha256": subject.CURRENT_TEST_SHA,
            "source_review_sha256": "d" * 64,
            "causal_method": core.TARGET,
            "causal_assertion_line": subject.CURRENT_ASSERTION_LINE,
        }

    def approval_row(self, path):
        data = self.images[path]
        return {"path": path, "git_blob": World.blob(data), "sha256": sha(data)}

    def predecessor(self, *arguments):
        self.calls.append(arguments)
        return self.legacy, self.approved, self.previous

    def put(self, name, value):
        path = self.root / name
        data = json.dumps(value).encode()
        path.write_bytes(data)
        return path, sha(data)

    def test_contract(self, record=None, composition=None):
        path, digest = self.put("test.json", self.record if record is None else record)
        return subject.current_test_contract(
            core, self.network, self.contract, path, digest, composition
        )


OTHER_MEMBER = next(iter(CONTROLS))


class TestContract(Contracts):
    def test_layers_the_reviewed_role_over_the_predecessor(self):
        before = copy.deepcopy(self.previous)
        legacy, combined, expected = self.test_contract()
        digest = sha((self.root / "test.json").read_bytes())
        self.assertEqual(self.calls, [(core, *self.contract)])
        self.assertIs(legacy, self.legacy)
        self.assertEqual(combined["approvals"], [*self.approved["approvals"], self.record])
        rows = [dict(row) for row in before["paths"]]
        rows[1].update(git_blob=subject.CURRENT_TEST_BLOB, sha256=subject.CURRENT_TEST_SHA)
        self.assertEqual(
            expected,
            {
                **before,
                "schema": 3,
                "role": "reviewed-current-test-historical-roster-predecessor-not-current-build",
                "test_source_approval_sha256": digest,
                "paths": rows,
            },
        )
        self.assertEqual(self.previous, before)
        self.assertEqual(self.test_contract(composition=expected)[2], expected)

    def test_refuses_a_record_that_is_not_the_exact_role(self):
        message = "exact separately approved current-test role required"
        missing = dict(self.record)
        del missing["role"]
        for record in (
            list(self.record),
            missing,
            {**self.record, "extra": 1},
            {**self.record, "schema": 1.0},
            {**self.record, "schema": 2},
            {**self.record, "role": "x"},
            {**self.record, "path": "x"},
            {**self.record, "git_blob": "x"},
            {**self.record, "sha256": "x"},
            {**self.record, "causal_method": "x"},
            {**self.record, "causal_assertion_line": float(subject.CURRENT_ASSERTION_LINE)},
            {**self.record, "causal_assertion_line": subject.CURRENT_ASSERTION_LINE + 1},
        ):
            with self.subTest(record=record):
                self.refused(message, self.test_contract, record)

    def test_refuses_a_predecessor_that_is_not_the_historical_test(self):
        message = "immutable historical test predecessor required"
        for field in ("original_git_blob", "original_sha256"):
            with self.subTest(field=field):
                self.refused(message, self.test_contract, {**self.record, field: "0" * 40})
        self.legacy["paths"][1]["sha256"] = "9" * 64
        self.refused(message, self.test_contract, {**self.record, "original_sha256": "9" * 64})
        self.legacy["paths"][1]["sha256"] = core.TEST_SHA
        self.legacy["original_test_source_unchanged"] = PRODUCER
        self.refused(message, self.test_contract)

    def test_refuses_unreceived_identities(self):
        message = "independently received current-test identity required"
        for field, length in (("published_source_commit", 40), ("source_review_sha256", 64)):
            for value in (None, "a" * (length - 1), "a" * (length + 1), "A" * length):
                with self.subTest(field=field, value=value):
                    self.refused(message, self.test_contract, {**self.record, field: value})

    def test_refuses_a_foreign_composition(self):
        _, _, expected = self.test_contract()
        message = "exact seven-role current-test composition required"
        for composition in (
            list(expected),
            {**expected, "schema": 3.0},
            {**expected, "role": "x"},
        ):
            with self.subTest(composition=composition):
                self.refused(message, self.test_contract, composition=composition)


class BuildContract(Contracts):
    def setUp(self):
        super().setUp()
        old = {row["path"]: row for row in self.legacy["paths"]}
        self.rows = []
        for path, data in self.images.items():
            member = old.get(path)
            self.rows.append(
                {
                    "path": path,
                    "git_blob": World.blob(data),
                    "sha256": sha(data),
                    "mode": "100644",
                    "input_kind": CONTROLS.get(path, "target-input"),
                    "historical_roster_member": member is not None,
                    "historical_git_blob": member and member["git_blob"],
                    "historical_sha256": member and member["sha256"],
                }
            )
        self.roster = {
            "schema": 1,
            "role": ROSTER_ROLE,
            "target_input_count": 140,
            "local_input_count": 145,
            "paths": self.rows,
        }
        self.patch(subject, "__file__", str(self.root / subject.OWNER_PATH))

    def build(self, record=None, composition=None, **changes):
        path = self.root / subject.ROSTER_PATH
        path.parent.mkdir(parents=True, exist_ok=True)
        data = json.dumps(self.roster).encode()
        path.write_bytes(data)
        self.patch(subject, "ROSTER_SHA", sha(data))
        test_path, test_sha = self.put("test.json", self.record)
        received = {
            "schema": 1,
            "role": BUILD_ROLE,
            "roster_sha256": sha(data),
            "published_source_commit": "e" * 40,
            "source_review_sha256": "f" * 64,
            "test_source_approval_sha256": test_sha,
            "base_source_approval_sha256": "2" * 64,
            "network_source_approval_sha256": "3" * 64,
            **changes,
        }
        build_path, build_sha = self.put("build.json", received if record is None else record)
        self.received, self.shas = received, (sha(data), build_sha, test_sha)
        return subject.current_build_contract(
            core,
            self.network,
            self.contract,
            test_path,
            test_sha,
            build_path,
            build_sha,
            composition,
        )

    def row(self, path):
        return next(row for row in self.rows if row["path"] == path)

    def test_admits_the_complete_roster(self):
        legacy, approved, received, expected = self.build()
        roster_sha, build_sha, test_sha = self.shas
        self.assertIs(legacy, self.legacy)
        self.assertEqual(approved["approvals"][-1], self.record)
        self.assertEqual(received, self.received)
        self.assertEqual(
            expected,
            {
                "schema": 4,
                "role": "reviewed-complete-current-carbon-local-inputs-not-native-qualification",
                "historical_recipe_sha256": core.MANIFEST_SHA,
                "roster_sha256": roster_sha,
                "build_source_approval_sha256": build_sha,
                "test_source_approval_sha256": test_sha,
                "source_approval_sha256": "2" * 64,
                "network_source_approval_sha256": "3" * 64,
                "qualification_profile": None,
                "local_input_count": 145,
                "target_input_count": 140,
                "paths": self.rows,
            },
        )
        self.assertEqual(self.build(composition=expected)[3], expected)
        for composition in (
            {**expected, "local_input_count": 145.0},
            {**expected, "role": "x"},
        ):
            self.refused(
                "exact complete-current local build composition required",
                self.build,
                composition=composition,
            )

    def test_reads_the_roster_beside_the_committed_owner(self):
        self.patch(subject, "__file__", str(REPOSITORY / subject.OWNER_PATH))
        self.refused("reviewed provenance image refused", self.build)

    def test_refuses_an_incomplete_roster(self):
        message = "exact complete current local build roster required"
        kept = self.roster
        for changed in (
            list(kept),
            {**kept, "extra": 1},
            {**kept, "schema": 1.0},
            {**kept, "schema": 2},
            {**kept, "role": "x"},
            {**kept, "target_input_count": 140.0},
            {**kept, "target_input_count": 141},
            {**kept, "local_input_count": 145.0},
            {**kept, "local_input_count": 146},
            {**kept, "paths": "a" * 145},
            {**kept, "paths": self.rows[:-1]},
        ):
            self.roster = changed
            with self.subTest(roster=str(changed)[:80]):
                self.refused(message, self.build)

    def test_refuses_unordered_or_repeated_paths(self):
        message = "ordered unique complete current input paths required"
        self.roster["paths"] = self.rows[::-1]
        self.refused(message, self.build)
        self.roster["paths"] = [*self.rows[:-1], self.rows[-2]]
        self.refused(message, self.build)

    def test_refuses_every_wrong_row_fact(self):
        message = "closed current input identity/predecessor refused"
        for path, field, value in (
            (PRODUCER, "extra", 1),
            (PRODUCER, "mode", "100755"),
            (PRODUCER, "git_blob", "A" * 40),
            (PRODUCER, "git_blob", "a" * 39),
            (PRODUCER, "sha256", "a" * 63),
            (PRODUCER, "historical_roster_member", 1),
            (PRODUCER, "historical_roster_member", False),
            (PRODUCER, "historical_git_blob", None),
            (PRODUCER, "historical_sha256", None),
            (PRODUCER, "input_kind", "package-manifest"),
            (OTHER_MEMBER, "input_kind", "target-input"),
        ):
            row = self.row(path)
            kept = dict(row)
            row[field] = value
            with self.subTest(path=path, field=field, value=value):
                self.refused(message, self.build)
            row.clear()
            row.update(kept)

    def test_refuses_a_member_outside_the_roots_or_of_a_foreign_kind(self):
        message = "closed current input identity/predecessor refused"
        last = next(row for row in self.rows if "Filler137" in row["path"])
        kept = dict(last)
        for path in ("zz/foreign.swift", subject.TARGET_ROOTS[2] + "zz.json"):
            last["path"] = path
            self.rows.sort(key=lambda row: row["path"])
            with self.subTest(path=path):
                self.refused(message, self.build)
            last.update(kept)
            self.rows.sort(key=lambda row: row["path"])
        for suffix in (".c", ".cpp", ".h"):
            last["path"] = kept["path"] + "z" + suffix
            self.build()
            last.update(kept)

    def test_refuses_an_omitted_historical_or_control_input(self):
        message = "historical or runtime/package input omitted"
        self.legacy["paths"].append({"path": "gone", "git_blob": "0", "sha256": "0"})
        self.previous["paths"].append(self.legacy["paths"][-1])
        self.refused(message, self.build)
        self.legacy["paths"].pop()
        absent = next(reversed(CONTROLS))
        self.legacy["paths"] = [r for r in self.legacy["paths"] if r["path"] != absent]
        self.row(absent).update(
            path=subject.TARGET_ROOTS[0] + "a.c",
            input_kind="target-input",
            historical_roster_member=False,
            historical_git_blob=None,
            historical_sha256=None,
        )
        self.rows.sort(key=lambda row: row["path"])
        self.refused(message, self.build)

    def test_refuses_a_detached_approval_or_a_changed_predicate(self):
        row = self.approved["approvals"][0]
        for field in ("git_blob", "sha256"):
            kept = row[field]
            row[field] = "0"
            with self.subTest(field=field):
                self.refused(
                    "separately approved source role detached from complete roster", self.build
                )
            row[field] = kept
        self.patch(core, "PRODUCER_SHA", "0" * 64)
        self.refused("unchanged production predicate required", self.build)

    def test_refuses_a_foreign_build_approval(self):
        message = "separate complete-current build approval required"
        self.build()
        good = self.received
        for record in (
            list(good),
            {**good, "extra": 1},
        ):
            with self.subTest(record=str(record)[:40]):
                self.refused(message, self.build, record)
        for field, value in (
            ("schema", 1.0),
            ("schema", 2),
            ("role", "x"),
            ("roster_sha256", "0" * 64),
            ("test_source_approval_sha256", "0" * 64),
            ("base_source_approval_sha256", "0" * 64),
            ("network_source_approval_sha256", "0" * 64),
        ):
            with self.subTest(field=field, value=value):
                self.refused(message, self.build, **{field: value})

    def test_refuses_unreceived_build_identities(self):
        message = "independently received complete-current identity required"
        for field, length in (("published_source_commit", 40), ("source_review_sha256", 64)):
            for value in (None, "a" * (length - 1), "A" * length):
                with self.subTest(field=field, value=value):
                    self.refused(message, self.build, **{field: value})


if __name__ == "__main__":
    unittest.main()

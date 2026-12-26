#!/usr/bin/env python3
# tools/diagnostics/macos/number-row/tests/number_row_native_causal_approvals_mutation_test.py
"""Approval envelopes and compositions number_row_native_causal.py accepts."""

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
    Refusals,
    WithWorld,
    sha,
)


class ClosedJson(Refusals):
    def check(self, data, digest=None):
        path = self.folder() / "j"
        path.write_bytes(data)
        return core._closed_json(path, sha(data) if digest is None else digest)

    def test_the_reviewed_image_is_parsed_up_to_its_bound(self):
        self.assertEqual(self.check(b'{"a":[1]}'), {"a": [1]})
        self.assertEqual(self.check(b'"' + b"x" * (131072 - 2) + b'"')[:1], "x")

    def test_digest_form_file_kind_size_and_duplicates_are_refused(self):
        for digest in ("0" * 63, "G" * 64, 5):
            self.refused("independently received digest required", self.check, b"1", digest)
        image = "reviewed provenance image refused"
        self.refused(image, self.check, b"1", "0" * 64)
        self.refused(image, self.check, b'"' + b"x" * (131072 - 1) + b'"')
        self.refused("duplicate provenance field refused", self.check, b'{"a":1,"a":1}')
        folder = self.folder()
        (folder / "real").write_bytes(b"1")
        (folder / "link").symlink_to(folder / "real")
        for path in (folder / "link", folder, folder / "absent"):
            self.refused("regular provenance input required", core._closed_json, path, sha(b"1"))


class SingleApproval(WithWorld):
    def contract(self, record, composition=None):
        path, digest = self.approval(record)
        return core._composition_contract(self.world.recipe_path, path, digest, composition), digest

    def test_only_the_auxiliary_row_is_replaced(self):
        record = self.world.record(AUXILIARY)
        (legacy, approval, expected), digest = self.contract(record)
        self.assertEqual((legacy, approval), (self.world.recipe, record))
        rows = [dict(row) for row in self.world.recipe["paths"]]
        rows[2] = self.world.row(AUXILIARY, self.world.new[AUXILIARY])
        self.assertEqual(
            expected,
            {
                "schema": 1,
                "role": "reviewed-build-input-composition-not-native-qualification",
                "historical_recipe_sha256": core.MANIFEST_SHA,
                "source_approval_sha256": digest,
                "paths": rows,
            },
        )
        self.assertEqual(self.contract(record, expected)[0][2], expected)
        for wrong in (
            {**expected, "schema": True},
            {**expected, "schema": 1.0},
            {**expected, "role": "x"},
            [],
        ):
            self.refused(
                "sole reviewed auxiliary row composition refused", self.contract, record, wrong
            )

    def test_the_record_is_closed_and_identified(self):
        record = self.world.record(AUXILIARY)
        for value in ({**record, "x": 1}, []):
            self.refused("exact source approval record required", self.contract, value)
        for change in ({"schema": True}, {"schema": 2}, {"role": "x"}):
            self.refused("source-input approval role refused", self.contract, {**record, **change})
        self.refused(
            "only the named auxiliary source may compose",
            self.contract,
            {**record, "path": REMAP[0]},
        )
        for key in ("published_source_commit", "git_blob", "sha256", "source_review_sha256"):
            for bad in (record[key][:-1], 3):
                self.refused(
                    "exact received source identity required", self.contract, {**record, key: bad}
                )
        for key in ("original_git_blob", "original_sha256"):
            self.refused(
                "historical auxiliary predecessor refused", self.contract, {**record, key: "0"}
            )
        for key, old in (("git_blob", "original_git_blob"), ("sha256", "original_sha256")):
            self.refused(
                "unchanged input is not a new composition",
                self.contract,
                {**record, key: record[old]},
            )

    def test_the_historical_census_is_ninety_nine_distinct_rows(self):
        for rows in (
            self.world.recipe["paths"][:98],
            self.world.recipe["paths"][:98] + [self.world.recipe["paths"][2]],
        ):
            recipe = self.world.put("short.json", {**self.world.recipe, "paths": rows})
            path, digest = self.approval(self.world.record(AUXILIARY))
            with mock.patch.object(core, "MANIFEST_SHA", sha(recipe.read_bytes())):
                self.refused(
                    "original ninety-nine input census refused",
                    core._composition_contract,
                    recipe,
                    path,
                    digest,
                )


class ListApproval(WithWorld):
    def contract(self, envelope, composition=None, recipe=None):
        path, digest = self.approval(envelope)
        return (
            core._composition_contract(recipe or self.world.recipe_path, path, digest, composition),
            digest,
        )

    def test_one_to_three_named_rows_are_replaced(self):
        for count in (1, 2, 3):
            paths = (AUXILIARY, *REMAP)[:count]
            envelope = self.world.envelope(paths)
            (_, approval, expected), digest = self.contract(envelope)
            self.assertEqual(approval, envelope)
            changed = [
                new["path"]
                for new, old in zip(expected["paths"], self.world.recipe["paths"])
                if new != old
            ]
            self.assertEqual(sorted(changed), sorted(paths))
            self.assertEqual(
                expected["paths"][2], self.world.row(AUXILIARY, self.world.new[AUXILIARY])
            )
            self.assertEqual(
                {k: v for k, v in expected.items() if k != "paths"},
                {
                    "schema": 1,
                    "role": "reviewed-build-input-composition-not-native-qualification",
                    "historical_recipe_sha256": core.MANIFEST_SHA,
                    "source_approval_sha256": digest,
                },
            )
            self.assertEqual(self.contract(envelope, expected)[0][2], expected)
            for wrong in ({**expected, "schema": True}, {**expected, "paths": []}, 4):
                self.refused(
                    "exact reviewed auxiliary list composition refused",
                    self.contract,
                    envelope,
                    wrong,
                )

    def test_the_envelope_is_closed_and_bounded(self):
        envelope = self.world.envelope([AUXILIARY])
        for change in ({"x": 1}, {"schema": True}, {"schema": 2}, {"role": "x"}):
            self.refused(
                "exact source approval envelope required", self.contract, {**envelope, **change}
            )
        record = envelope["approvals"][0]
        for rows in ([], [record] * 4, {"a": record}):
            self.refused(
                "bounded nonempty source approval list required",
                self.contract,
                {**envelope, "approvals": rows},
            )

    def test_each_row_is_closed_named_once_and_identified(self):
        envelope = self.world.envelope([AUXILIARY])
        record = envelope["approvals"][0]

        def one(**changes):
            return {**envelope, "approvals": [{**record, **changes}]}

        for value in (
            one(extra=1),
            one(schema=True),
            one(schema=2),
            one(role="x"),
            {**envelope, "approvals": [4]},
        ):
            self.refused("exact received source approval row required", self.contract, value)
        for value in (
            one(path=4),
            one(path=PRODUCER),
            {**envelope, "approvals": [record, record]},
        ):
            self.refused("named unique auxiliary source required", self.contract, value)
        for key in (
            "original_git_blob",
            "original_sha256",
            "published_source_commit",
            "git_blob",
            "sha256",
            "source_review_sha256",
        ):
            for bad in (record[key][:-1], 3):
                self.refused(
                    "exact received source identity required", self.contract, one(**{key: bad})
                )
        for key in ("original_git_blob", "original_sha256"):
            self.refused(
                "historical auxiliary predecessor refused",
                self.contract,
                one(**{key: "0" * len(record[key])}),
            )
        for key, old in (("git_blob", "original_git_blob"), ("sha256", "original_sha256")):
            self.refused(
                "unchanged input is not a new composition", self.contract, one(**{key: record[old]})
            )

    def test_the_census_and_membership_are_required(self):
        envelope = self.world.envelope([AUXILIARY])
        rows = self.world.recipe["paths"]
        for index, (short, message) in enumerate(
            (
                (rows[:98], "original ninety-nine input census refused"),
                (rows[:98] + rows[:1], "original ninety-nine input census refused"),
                (
                    rows[:2] + rows[3:] + [{**rows[0], "path": "other"}],
                    "named unique auxiliary source required",
                ),
            )
        ):
            recipe = self.world.put(f"short{index}.json", {**self.world.recipe, "paths": short})
            with mock.patch.object(core, "MANIFEST_SHA", sha(recipe.read_bytes())):
                self.refused(message, self.contract, envelope, recipe=recipe)


if __name__ == "__main__":
    unittest.main()

# tools/build/remap-runtime/source/tests/remap_runtime_source_revalidation_mutation_test.py
"""Decision logic of the owned source projection over a synthetic pinned factory.

Covers: Revalidation, SDK, Expectations, StagedPrimitives.
"""

import dataclasses
import os
import unittest
from unittest.mock import patch
import remap_runtime_source_mutation_support as S
from remap_runtime_source_mutation_support import (
    BUILD_REL,
    Base,
    EXECUTABLE,
    LIFECYCLE,
    SRC,
    SUBJECT,
    original,
    refresh,
    sha,
    write,
)
from remap_runtime_source_mutation_support import setUpModule, tearDownModule  # noqa: F401


class Revalidation(Base):
    def check(self, projection, deadline=None):
        SUBJECT.revalidate_owned_source(projection, deadline or S.WORLD.deadline)

    def test_accepts_both_projections(self):
        self.check(S.PROJECTION)
        self.check(S.SDK_PROJECTION)

    def test_type_owner_and_pins(self):
        self.refused(
            "source_changed",
            "Projection is not the actual immutable source type",
            lambda: self.check(object()),
        )
        owner = "Actual source/dependency owner changed"
        for field in ("repository_identity", "upstream_identity"):
            with self.subTest(field=field):
                self.refused(
                    "source_changed",
                    owner,
                    lambda: self.check(dataclasses.replace(S.PROJECTION, **{field: ()})),
                )
        self.refused(
            "pin",
            "Retained source projection pins differ",
            lambda: self.check(dataclasses.replace(S.PROJECTION, pins=S.PROJECTION.pins[:2])),
        )
        self.refused(
            "inventory",
            "Complete pinned source changed before publication",
            lambda: self.check(dataclasses.replace(S.PROJECTION, inventory=())),
        )

    def test_retained_inputs_are_reread(self):
        retained = "Retained source input changed before publication"
        for path in (
            S.WORLD.upstream / LIFECYCLE,
            S.WORLD.repository / SUBJECT.DEPENDENCIES[0][0],
        ):
            projection = SUBJECT.prepare_owned_source(
                S.WORLD.repository, S.WORLD.upstream, S.WORLD.deadline
            )
            data = path.read_bytes()
            os.utime(path, ns=(1, 1))
            with self.subTest(path=path.name):
                self.refused("source_changed", retained, lambda: self.check(projection))
            path.write_bytes(data)
            refresh(path)

    def test_dependencies_must_be_the_closed_factory(self):
        projection = dataclasses.replace(S.PROJECTION, dependencies=S.PROJECTION.dependencies[:-1])
        self.refused(
            "dependency_changed",
            "Retained executable dependencies differ from the closed factory",
            lambda: self.check(projection),
        )

    def test_sdk_descriptor_shapes_and_replacements(self):
        for field in ("sdk_dependencies", "sdk_originals"):
            with self.subTest(field=field):
                self.refused(
                    "source_changed",
                    "SDK input descriptor types differ",
                    lambda: self.check(dataclasses.replace(S.PROJECTION, **{field: []})),
                )
        self.refused(
            "inventory",
            "SDK originals have no fixed supplier owner",
            lambda: self.check(
                dataclasses.replace(S.PROJECTION, sdk_originals=S.PROJECTION.source_inputs[:1])
            ),
        )
        caller = "Caller replacement bytes differ from the actual fixed source generator"
        for projection in (S.PROJECTION, S.SDK_PROJECTION):
            tampered = dataclasses.replace(projection, replacements=projection.replacements[:-1])
            self.refused("source_changed", caller, lambda: self.check(tampered))

    def test_deadline_bounds_the_whole_revalidation(self):
        self.refused(
            "deadline",
            "The original absolute source deadline expired",
            lambda: SUBJECT.revalidate_owned_source(S.PROJECTION, 1),
        )
        now = [0.0]
        actual = SUBJECT._assemble_vhd_outputs

        def late(*arguments):
            result = actual(*arguments)
            now[0] = 100.0
            return result

        with patch.object(SUBJECT.time, "monotonic", lambda: now[0]):
            with patch.object(SUBJECT, "_assemble_vhd_outputs", late):
                self.refused(
                    "deadline",
                    "The original absolute source deadline expired",
                    lambda: SUBJECT.revalidate_owned_source(S.PROJECTION, 50),
                )


class SDK(Base):
    def capture(self):
        return SUBJECT.capture_sdk_dependencies(S.WORLD.repository, S.WORLD.deadline)

    def test_capture_returns_supplier_then_rows(self):
        rows = self.capture()
        self.assertEqual(rows[0].path, SUBJECT.SDK_SOURCE_PATH)
        self.assertEqual(
            [row.path for row in rows[1:]],
            [SUBJECT.SDK_SOURCE_PREFIX + row[0] for row in S.WORLD.sdk_rows],
        )

    def test_capture_refusals(self):
        with patch.object(SUBJECT, "SDK_SOURCE_SHA256", "0" * 64):
            self.refused("dependency_changed", "Fixed SDK source supplier changed", self.capture)
        roster = "Fixed SDK source roster differs"
        good = S.WORLD.sdk_rows
        for rows in (list(good), good[:-1], good[:-1] + good[:1]):
            with patch.object(S.WORLD, "sdk_rows", rows):
                self.refused("inventory", roster, self.capture)
        first = good[0]
        for bad in (
            (first[0], first[1], first[2], first[3] + 1),
            (first[0], first[1], "0", first[3]),
        ):
            with patch.object(S.WORLD, "sdk_rows", (bad,) + good[1:]):
                self.refused("dependency_changed", "Fixed SDK input changed", self.capture)
        extra = self.keep(S.WORLD.repository / (SUBJECT.SDK_SOURCE_PREFIX + "extra"))
        write(extra, b"x")
        self.refused(
            "inventory", "SDK supplier contains missing or extra source leaves", self.capture
        )

    def test_sdk_projection_composes_the_supplier(self):
        replacements = S.SDK_PROJECTION.replacements
        self.assertEqual(len(replacements), 101)
        base = dict(S.PROJECTION.replacements)
        expected = dict(base)
        for relative, _, _, _ in S.WORLD.sdk_rows:
            current = (
                base.get(relative)
                if relative in S.WORLD.projected_rows
                else (original(relative) if relative in S.WORLD.upstream_rows else b"")
            )
            expected[relative] = current + b"|sdk:supplier:" + relative.encode()
        self.assertEqual(dict(replacements), expected)
        self.assertEqual(
            [row.path for row in S.SDK_PROJECTION.sdk_originals], list(S.WORLD.upstream_rows)
        )
        self.assertEqual(S.SDK_PROJECTION.sdk_dependencies, self.capture())

    def compose(self, projection):
        return SUBJECT._compose_sdk_outputs(projection, S.WORLD.deadline)

    def test_composition_refusals(self):
        retained = "Retained SDK supplier inputs differ"
        for changes in (
            {"sdk_dependencies": list(S.SDK_PROJECTION.sdk_dependencies)},
            {"sdk_originals": list(S.SDK_PROJECTION.sdk_originals)},
            {"sdk_dependencies": S.SDK_PROJECTION.sdk_dependencies[:-1]},
        ):
            projection = dataclasses.replace(S.SDK_PROJECTION, **changes)
            self.refused("dependency_changed", retained, lambda: self.compose(projection))
        originals = S.SDK_PROJECTION.sdk_originals
        scope = "SDK original input scope differs"
        for rows in (originals[:-1], originals + originals[:1]):
            projection = dataclasses.replace(S.SDK_PROJECTION, sdk_originals=rows)
            self.refused("inventory", scope, lambda: self.compose(projection))
        stale = dataclasses.replace(originals[0], identity=())
        projection = dataclasses.replace(S.SDK_PROJECTION, sdk_originals=(stale,) + originals[1:])
        self.refused(
            "source_changed", "Retained SDK native input changed", lambda: self.compose(projection)
        )

    def test_new_and_preimage_rules(self):
        exists = "New SDK source already exists"
        path = self.keep(S.WORLD.upstream / S.WORLD.new_rows[0])
        write(path, b"x")
        self.refused("inventory", exists, lambda: self.compose(S.SDK_PROJECTION))
        path.unlink()
        path.symlink_to("absent")
        self.refused("inventory", exists, lambda: self.compose(S.SDK_PROJECTION))
        path.unlink()
        actual = SUBJECT._staged_expectations

        def with_rows(changes):
            def expectations(projection, deadline):
                rows = actual(projection, deadline)
                rows.update(changes)
                return rows

            return patch.object(SUBJECT, "_staged_expectations", expectations)

        with with_rows({S.WORLD.new_rows[0]: ("100644", "")}):
            self.refused("inventory", exists, lambda: self.compose(S.SDK_PROJECTION))
        genuine = "SDK preimage is not the genuine canonical source"
        target = S.WORLD.upstream_rows[0]
        digest = sha(original(target))
        for row in (("120000", digest), ("100644", "0" * 64)):
            with with_rows({target: row}):
                self.refused("preimage", genuine, lambda: self.compose(S.SDK_PROJECTION))

        def without(projection, deadline):
            rows = actual(projection, deadline)
            del rows[target]
            return rows

        with patch.object(SUBJECT, "_staged_expectations", without):
            self.refused("preimage", genuine, lambda: self.compose(S.SDK_PROJECTION))

    def test_original_bytes_must_match_the_preimage(self):
        target = S.WORLD.upstream_rows[0]
        first = S.SDK_PROJECTION.sdk_originals[0]
        projection = dataclasses.replace(
            S.SDK_PROJECTION,
            sdk_originals=(dataclasses.replace(first, data=b"other"),)
            + S.SDK_PROJECTION.sdk_originals[1:],
        )
        self.assertEqual(first.path, target)
        with patch.object(SUBJECT, "read_input", self.substitute(target, projection)):
            self.refused("preimage", "SDK original bytes differ", lambda: self.compose(projection))

    def substitute(self, target, projection):
        actual = SUBJECT.read_input

        def read(root, relative, limit, deadline):
            if relative == target:
                return projection.sdk_originals[0]
            return actual(root, relative, limit, deadline)

        return read

    def test_supplier_refusal_is_reported(self):
        def refuse(outputs, current, inputs):
            raise ValueError("no")

        with patch.object(S.WORLD, "compose", refuse):
            error = self.refused(
                "source_changed",
                "Fixed SDK source composition refused",
                lambda: self.compose(S.SDK_PROJECTION),
            )
        self.assertIsInstance(error.__cause__, ValueError)


class Expectations(Base):
    def test_canonical_rows(self):
        rows = SUBJECT._staged_expectations(S.PROJECTION)
        self.assertEqual(len(rows), 4533)
        self.assertNotIn("module", rows)
        self.assertEqual(rows[EXECUTABLE], ("100755", sha(b"#!/bin/sh\n")))
        self.assertEqual(rows[(SRC + "/link0")], ("120000", sha(b"target-0")))
        self.assertEqual(rows[LIFECYCLE][1], sha(dict(S.PROJECTION.replacements)[LIFECYCLE]))
        self.assertEqual(
            rows[(SRC + "/share/remap_runtime_vhd.hpp")],
            (
                "100644",
                sha(dict(S.PROJECTION.replacements)[(SRC + "/share/remap_runtime_vhd.hpp")]),
            ),
        )

    def test_replaced_rows_keep_their_git_mode(self):
        inventory = tuple(
            (path, "100755" if path == LIFECYCLE else mode, oid, digest)
            for path, mode, oid, digest in S.PROJECTION.inventory
        )
        rows = SUBJECT._staged_expectations(dataclasses.replace(S.PROJECTION, inventory=inventory))
        self.assertEqual(rows[LIFECYCLE][0], "100755")

    def test_canonical_refusals(self):
        def expect(changes, message):
            projection = dataclasses.replace(S.PROJECTION, **changes)
            self.refused("inventory", message, lambda: SUBJECT._staged_expectations(projection))

        filler = next(row for row in S.PROJECTION.inventory if row[0].startswith("filler/"))
        expect(
            {"inventory": tuple(r for r in S.PROJECTION.inventory if r != filler)},
            "Actual full staged source inventory differs",
        )
        ownership = "Actual official broker header ownership differs"
        header = BUILD_REL + "/remap-runtime/virtual-device/remap_runtime_vhd.hpp"
        expect(
            {"dependencies": tuple(r for r in S.PROJECTION.dependencies if r.path != header)},
            ownership,
        )
        expect(
            {
                "replacements": tuple(
                    (p, b"other" if p == (SRC + "/share/remap_runtime_vhd.hpp") else d)
                    for p, d in S.PROJECTION.replacements
                )
            },
            ownership,
        )

    def test_sdk_rows(self):
        rows = SUBJECT._staged_expectations(S.SDK_PROJECTION, S.WORLD.deadline)
        self.assertEqual(len(rows), 4561)
        new = S.WORLD.new_rows[0]
        self.assertEqual(rows[new], ("100644", sha(dict(S.SDK_PROJECTION.replacements)[new])))
        self.assertEqual(rows[LIFECYCLE][1], sha(dict(S.SDK_PROJECTION.replacements)[LIFECYCLE]))
        self.refused(
            "deadline",
            "The original absolute source deadline expired",
            lambda: SUBJECT._staged_expectations(S.SDK_PROJECTION),
        )
        fewer = dataclasses.replace(
            S.SDK_PROJECTION, replacements=S.SDK_PROJECTION.replacements[1:]
        )
        self.refused(
            "inventory",
            "SDK replacement scope differs",
            lambda: SUBJECT._staged_expectations(fewer, S.WORLD.deadline),
        )
        renamed = dataclasses.replace(
            S.SDK_PROJECTION,
            replacements=S.SDK_PROJECTION.replacements[:-1] + (("sdk/unknown", b"x"),),
        )
        self.refused(
            "inventory",
            "Complete genuine SDK source inventory differs",
            lambda: SUBJECT._staged_expectations(renamed, S.WORLD.deadline),
        )


class StagedPrimitives(Base):
    def test_link_observation(self):
        root = self.scratch()
        os.symlink("é-target", root / "l")
        row = SUBJECT._staged_link(root, "l", S.WORLD.deadline)
        self.assertEqual((row.path, row.data), ("l", "é-target".encode()))
        self.assertEqual(row.identity, SUBJECT.identity((root / "l").lstat()))
        with self.assertRaises(dataclasses.FrozenInstanceError):
            row.data = b""

    def test_link_refusals(self):
        root = self.scratch()
        os.symlink("t", root / "l")
        write(root / "d/file", b"x")
        os.symlink(root / "d", root / "alias")
        os.symlink("t", root / "d/l")

        def link(name):
            return lambda: SUBJECT._staged_link(root, name, S.WORLD.deadline)

        self.refused("unsafe_path", "Source link ancestor redirects", link("alias/l"))
        ordinary = "Actual source link is not singly linked and owned"
        self.refused("unsafe_path", ordinary, link("d/file"))
        with patch.object(SUBJECT.os, "getuid", return_value=os.getuid() + 1):
            self.refused("unsafe_path", ordinary, link("l"))
        os.link(root / "l", root / "l2", follow_symlinks=False)
        self.refused("unsafe_path", ordinary, link("l"))
        (root / "l2").unlink()
        self.refused("unsafe_path", "Actual staged source link is unavailable", link("absent"))
        changed = "Actual staged link changed during observation"
        with patch.object(SUBJECT.os, "readlink", side_effect=["a", "b"]):
            self.refused("source_changed", changed, link("l"))
        with patch.object(SUBJECT.os, "readlink", return_value="a" * 4097):
            self.refused("source_changed", changed, link("l"))
        with patch.object(SUBJECT.os, "readlink", return_value="a" * 4096):
            link("l")()
        actual = os.readlink

        def touch(path):
            os.utime(path, ns=(1, 1), follow_symlinks=False)
            return actual(path)

        with patch.object(SUBJECT.os, "readlink", touch):
            self.refused("source_changed", changed, link("l"))
        self.refused(
            "deadline",
            "The original absolute source deadline expired",
            lambda: SUBJECT._staged_link(root, "l", 1),
        )

    def test_inventory_walk(self):
        root = self.scratch()
        write(root / "a/b/c", b"x")
        write(root / "d", b"x")
        write(root / "build/x", b"x")
        (root / "empty").mkdir()
        os.symlink("a", root / "s")
        self.assertEqual(
            SUBJECT._staged_inventory(root, S.WORLD.deadline), {"a/b/c", "d", "build/x", "s"}
        )
        self.assertEqual(
            SUBJECT._staged_inventory(root, S.WORLD.deadline, {"build"}), {"a/b/c", "d", "s"}
        )
        with patch.object(SUBJECT.os, "getuid", return_value=os.getuid() + 1):
            self.refused(
                "unsafe_path",
                "Staged source belongs to another owner",
                lambda: SUBJECT._staged_inventory(root, S.WORLD.deadline),
            )
        self.refused(
            "unsafe_path",
            "Staged directory redirects",
            lambda: SUBJECT._staged_inventory(root / "s", S.WORLD.deadline),
        )
        self.refused(
            "unsafe_path",
            "Actual staged tree is unavailable",
            lambda: SUBJECT._staged_inventory(root / "absent", S.WORLD.deadline),
        )
        self.refused(
            "deadline",
            "The original absolute source deadline expired",
            lambda: SUBJECT._staged_inventory(root, 1),
        )


if __name__ == "__main__":
    unittest.main()

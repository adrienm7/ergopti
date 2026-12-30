# tools/build/remap-runtime/tests/build/remap_runtime_build_observe_mutation_test.py
"""Observed native products: every replaced input, tool or folder refuses.

Covers: Observation, Refusals, Tool.
"""

import os
import shutil
import unittest
from unittest.mock import patch

from remap_runtime_build_owned_mutation_support import BUILD, OwnedCase, put, sha
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent / "signing"))
from remap_runtime_build_signing_mutation_support import plist_for

LABELS = ("duktape", "core", "console", "cli")


class Case(OwnedCase):
    def setUp(self):
        super().setUp()
        self.source = self.base / "source"
        self.identifiers = BUILD._identifiers()
        for label, recipe, relative in BUILD.TARGETS:
            put(self.image(label), ("image of " + label).encode(), 0o755)
            if label in ("core", "console"):
                executable = relative.rsplit("/", 1)[1]
                put(self.plist(label), plist_for(self.identifiers[label], executable), 0o644)
        self.xcrun = self.base / "bin" / "xcrun"
        put(self.xcrun, b"#!/bin/sh\n", 0o755)
        self.found = str(self.xcrun)
        self.platform = "darwin"
        self.calls = []
        self.hooks = {}
        self.answers = {}
        self.asked = []

    def image(self, label):
        recipe, relative = next(row[1:] for row in BUILD.TARGETS if row[0] == label)
        return self.source / recipe / relative

    def plist(self, label):
        return self.image(label).parents[1] / "Info.plist"

    def lipo(self, name, command, cwd, owner, deadline):
        self.calls.append((name, command, cwd, owner, deadline))
        label = name.split("_")[0]
        put(owner / (name + ".stdout"), self.answers.get(label, b"x86_64 arm64\n"), 0o600)
        if label in self.hooks:
            self.hooks[label]()

    def which(self, name):
        self.asked.append(name)
        return self.found

    def observe(self, source=None, **options):
        with (
            patch.object(BUILD.sys, "platform", self.platform),
            patch.object(BUILD.shutil, "which", self.which),
            patch.object(BUILD, "_observed_run_phase", self.lipo),
        ):
            source = self.source if source is None else source
            return BUILD.observe_products(source, self.owner, **options)


class Observation(Case):
    def test_the_four_products_are_described_from_their_current_bytes(self):
        result = self.observe()
        expected = [
            {
                "target": label,
                "path": recipe + "/" + relative,
                "sha256": sha(("image of " + label).encode()),
                "bytes": len("image of " + label),
                "architectures": ["arm64", "x86_64"],
            }
            for label, recipe, relative in BUILD.TARGETS
        ]
        self.assertEqual(result, expected)

    def test_each_product_is_read_by_lipo_under_one_thirty_second_deadline(self):
        self.observe()
        self.assertEqual(self.asked, ["xcrun"])
        self.assertEqual(
            [call[0] for call in self.calls],
            [label + "_observed_architectures" for label in LABELS],
        )
        for (label, recipe, relative), call in zip(BUILD.TARGETS, self.calls):
            image = str(self.source / recipe / relative)
            self.assertEqual(call[1], [str(self.xcrun), "lipo", "-archs", image])
            self.assertEqual((call[2], call[3]), (self.owner, self.owner))
        deadlines = {call[4] for call in self.calls}
        self.assertEqual(len(deadlines), 1)
        self.near(deadlines.pop(), 30)

    def test_text_paths_are_accepted(self):
        self.assertEqual(len(self.observe(str(self.source))), 4)


class Refusals(Case):
    def test_only_darwin_has_lipo(self):
        for platform in ("linux", "win32"):
            self.platform = platform
            self.refused("tool_unavailable", self.observe, "Actual Darwin lipo is mandatory")
        self.assertEqual(self.calls, [])

    def test_the_source_root_is_a_canonical_folder(self):
        link = self.base / "link"
        link.symlink_to(self.source)
        relative = os.path.relpath(self.source)
        file = self.base / "file"
        put(file, b"x", 0o644)
        for source in (link, relative, file):
            with self.subTest(source=str(source)):
                self.refused(
                    "source_identity",
                    lambda: self.observe(source),
                    "Product source root is not current and canonical",
                )
        self.assertEqual(self.calls, [])

    def test_more_output_than_an_architecture_list_is_not_read(self):
        self.answers["duktape"] = b"arm64 x86_64" + b" " * 1012 + b"\n"
        self.refused("unsafe_path", self.observe)

    def test_a_product_with_one_architecture_is_refused(self):
        self.answers["cli"] = b"arm64\n"
        self.refused("product_architecture", self.observe)

    def test_a_product_rewritten_while_lipo_reads_it_is_refused(self):
        self.hooks["duktape"] = lambda: self.image("duktape").write_bytes(b"other")
        self.refused("source_identity", self.observe)

    def test_an_earlier_product_changed_by_a_later_phase_is_refused(self):
        self.hooks["cli"] = lambda: self.image("duktape").write_bytes(b"other")
        self.refused("source_identity", self.observe)

    def test_an_app_plist_of_another_identity_is_refused(self):
        executable = self.image("console").name
        put(self.plist("console"), plist_for("org.example.other", executable), 0o644)
        self.refused("product_identity", self.observe)

    def test_a_plist_changed_after_it_was_validated_is_refused(self):
        self.hooks["cli"] = lambda: self.plist("core").write_bytes(b"other")
        self.refused("source_identity", self.observe)

    def test_a_plist_changed_during_its_validation_is_refused(self):
        real = BUILD.validate_plist

        def rewriting(data, target, **options):
            real(data, target, **options)
            self.plist(target).write_bytes(b"other")

        with patch.object(BUILD, "validate_plist", rewriting):
            self.refused("source_identity", self.observe)
        self.assertEqual(len(self.calls), 2)

    def test_the_repository_names_the_identity_provider(self):
        seen = []

        def identifiers(repository, deadline):
            seen.append((repository, deadline))
            return self.identifiers

        with patch.object(BUILD, "_identifiers", identifiers):
            self.observe(repository=self.base)
        self.assertEqual([row[0] for row in seen], [self.base] * 2)
        self.assertEqual(seen[0][1], self.calls[0][4])

    def test_a_source_root_replaced_during_observation_is_refused(self):
        def widen():
            self.source.chmod(0o711)

        self.hooks["duktape"] = widen
        self.refused(
            "source_identity",
            self.observe,
            "Actual source or tool changed across product observation",
        )


class Tool(Case):
    def test_a_missing_xcrun_is_named(self):
        self.found = None
        self.refused("tool_unavailable", self.observe, "Actual xcrun is unavailable")

    def test_a_redirected_or_relative_xcrun_is_refused(self):
        link = self.base / "xcrun"
        link.symlink_to(self.xcrun)
        for found in (str(link), os.path.relpath(self.xcrun)):
            with self.subTest(found=found):
                self.found = found
                self.refused("tool_unavailable", self.observe, "Actual xcrun is redirected")
        self.assertEqual(self.calls, [])

    def test_xcrun_changed_during_observation_is_refused(self):
        def rewrite():
            self.xcrun.write_bytes(b"#!/bin/sh\nexit 1\n")

        def redirect():
            copy = self.base / "copy"
            shutil.copy2(self.xcrun, copy)
            self.xcrun.unlink()
            self.xcrun.symlink_to(copy)

        for change in (rewrite, redirect):
            with self.subTest(change=change.__name__):
                self.setUp()
                self.hooks["duktape"] = change
                self.refused(
                    "source_identity",
                    self.observe,
                    "Actual source or tool changed across product observation",
                )


if __name__ == "__main__":
    unittest.main()

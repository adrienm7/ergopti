"""The written zip, its compiled inventory and the command line of the Windows bundle."""

import hashlib
import json
import os
import shutil
import subprocess
import unittest
import zipfile
from unittest import mock

from build_static_bundle_mutation_support import BUNDLE, RepoCase, entry, manifest, run_main
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))
from mutation_support import BUILD

NODE = shutil.which("node")
INVENTORY = "bundle_inventory.ahk"


def digest(data):
    return hashlib.sha256(data).hexdigest()


class Compactor(RepoCase):
    def test_nothing_to_compact_runs_nothing(self):
        with mock.patch.dict(os.environ, {"PATH": str(self.tmp)}):
            self.assertEqual(BUNDLE.compact_sources([]), {})

    @unittest.skipUnless(NODE, "the compactor runs on Node")
    def test_comments_leave_and_lines_stay(self):
        path = self.file("a.js", b"// gone\nx = 1; // gone too\n")
        compacted = BUNDLE.compact_sources([path])
        self.assertEqual(list(compacted), [path])
        self.assertNotIn(b"gone", compacted[path])
        self.assertEqual(compacted[path].count(b"\n"), 2)
        self.assertIn(b"x = 1;", compacted[path])

    @unittest.skipUnless(NODE, "the compactor runs on Node")
    def test_a_refused_source_stops_the_build_with_the_compactor_reason(self):
        path = self.file("a.unknown", b"x")
        with self.assertRaises(BUNDLE.BundleError) as raised:
            BUNDLE.compact_sources([path])
        self.assertIn("the compactor failed", str(raised.exception))
        self.assertIn("no compactor for this extension", str(raised.exception))

    def test_a_failure_with_unreadable_output_still_names_it(self):
        failed = subprocess.CompletedProcess([], 1, b"", b"bad \xff here")
        with (
            mock.patch.object(BUNDLE.subprocess, "run", return_value=failed),
            self.assertRaises(BUNDLE.BundleError) as raised,
        ):
            BUNDLE.compact_sources([self.tmp / "a"])
        self.assertIn("bad \ufffd here", str(raised.exception))


class Writing(RepoCase):
    def write(self, names, compacted=None, output=None):
        files = tuple((self.file(f"s/{i}", f"data{i}".encode()), n) for i, n in enumerate(names))
        output = output or self.tmp / "deep/er/out.zip"
        replaced = {files[i][0]: data for i, data in (compacted or {}).items()}
        BUNDLE.write_bundle(BUNDLE.Selection(files, {}), output, replaced)
        return output, output.with_name(INVENTORY)

    def test_the_zip_holds_exactly_the_files_with_compacted_bytes(self):
        output, inventory = self.write(["a/x", "a/y", "z"], compacted={1: b"short"})
        with zipfile.ZipFile(output) as archive:
            self.assertEqual(archive.namelist(), ["a/x", "a/y", "z"])
            self.assertEqual(archive.read("a/x"), b"data0")
            self.assertEqual(archive.read("a/y"), b"short")
            for info in archive.infolist():
                self.assertEqual(info.compress_type, zipfile.ZIP_DEFLATED)
        raw = inventory.read_bytes()
        self.assertTrue(raw.startswith(b"\xef\xbb\xbf; build/bundle_inventory.ahk\n"))
        self.assertNotIn(b"\r", raw)
        header, rows = raw.decode("utf-8-sig").split("    return [\n")
        for words in ("AUTO-GENERATED", "DO NOT EDIT", "_Bundle_CompiledAssetInventory() {"):
            self.assertIn(words, header)
        self.assertEqual(
            rows,
            f'        ["a/x", 5, "{digest(b"data0")}"],\n'
            f'        ["a/y", 5, "{digest(b"short")}"],\n'
            f'        ["z", 5, "{digest(b"data2")}"]\n'
            "    ]\n}\n",
        )

    def test_names_are_escaped_for_autohotkey(self):
        _, inventory = self.write(['a"b`c'])
        self.assertIn('["a`"b``c", 5,', inventory.read_text(encoding="utf-8-sig"))

    def test_a_folder_already_there_is_used(self):
        self.write(["a"])
        output, _ = self.write(["b"])
        with zipfile.ZipFile(output) as archive:
            self.assertEqual(archive.namelist(), ["b"])

    def test_an_empty_selection_is_refused(self):
        with self.assertRaises(BUNDLE.BundleError) as raised:
            BUNDLE.write_bundle(BUNDLE.Selection((), {}), self.tmp / "o.zip", {})
        self.assertIn("empty runtime inventory", str(raised.exception))


class CommandLine(RepoCase):
    def run_here(self, *arguments):
        return run_main("--repo-root", self.tmp, *arguments)

    def test_help_tells_what_each_option_does(self):
        status, out, _ = run_main("--help")
        text = " ".join(out.split())
        self.assertEqual(status, 0)
        for words in (
            f"Assemble the {BUNDLE.APP['exe']} static bundle.",
            f"Repository root (default: two levels above {BUILD}/).",
            f"Output zip path (default: <repo>/{BUNDLE.DEFAULT_OUTPUT_REL}).",
            "Print the resolved selection as JSON instead of writing the zip.",
        ):
            self.assertIn(words.replace(" ", ""), text.replace(" ", ""))

    def test_a_refused_manifest_writes_nothing(self):
        self.declare(manifest())
        output = self.tmp / "o.zip"
        status, out, err = self.run_here("--output", output)
        self.assertEqual((status, out), (1, ""))
        self.assertTrue(err.startswith("[bundle] ERROR: include source 'app'"), err)
        self.assertFalse(output.exists())

    def test_list_names_files_builders_exclusions_and_compacted_sources(self):
        for name in ("app/a.js", "app/built.dll", "app/x.test", "build.ps1"):
            self.file(name)
        self.declare(
            manifest(
                exclude=[{"name": "tests", "globs": ["**/*.test"], "why": "w"}],
                required=[
                    entry("app/a.js"),
                    entry("app/built.dll", built_by="build.ps1"),
                    entry("app/later.dll", built_by="build.ps1"),
                ],
                compact={"globs": ["**.js"], "why": "w"},
            )
        )
        status, out, err = self.run_here("--list")
        self.assertEqual((status, err), (0, ""))
        self.assertTrue(out.startswith('{\n "files": [\n  {'), out)
        self.assertTrue(out.endswith("}\n"), out)
        self.assertEqual(
            json.loads(out),
            {
                "files": [
                    {"source": "app/a.js", "arcname": "app/a.js"},
                    {
                        "source": "app/built.dll",
                        "arcname": "app/built.dll",
                        "built_by": "build.ps1",
                    },
                    {
                        "source": "app/later.dll",
                        "arcname": "app/later.dll",
                        "built_by": "build.ps1",
                    },
                ],
                "excluded": {"tests": 1},
                "compacted": ["app/a.js"],
            },
        )
        self.assertFalse((self.tmp / BUNDLE.DEFAULT_OUTPUT_REL).exists())

    def test_a_build_writes_the_default_archive_and_says_what_it_did(self):
        self.file("app/a.txt", os.urandom(200_000))
        self.file("app/x.test")
        self.declare(manifest(exclude=[{"name": "tests", "globs": ["**/*.test"], "why": "w"}]))
        status, out, err = self.run_here()
        output = self.tmp / BUNDLE.DEFAULT_OUTPUT_REL
        self.assertEqual((status, err), (0, ""))
        self.assertTrue(output.with_name(INVENTORY).is_file())
        self.assertEqual(
            out.splitlines(),
            [
                f"[bundle] Repo root  : {self.tmp}",
                f"[bundle] Output     : {output}",
                "[bundle] Excluded   :    1 file(s) by tests",
                "[bundle] Files      : 1 (0 without comments)",
                f"[bundle] Size       : {output.stat().st_size / 1024:.1f} KB",
            ],
        )

    def assert_failed_write(self):
        """A source no compactor knows fails the write after it was selected."""
        self.file("app/a.unknown")
        self.declare(manifest(compact={"globs": ["**.unknown"], "why": "w"}))
        output = self.tmp / "o.zip"
        status, _, err = self.run_here("--output", output)
        self.assertEqual(status, 1)
        self.assertIn(f"[bundle] ERROR: cannot write {output}: the compactor failed", err)
        self.assertFalse(output.exists())
        self.assertFalse(output.with_name(INVENTORY).exists())

    @unittest.skipUnless(NODE, "the compactor runs on Node")
    def test_a_failed_write_removes_the_stale_archive_and_inventory(self):
        self.file("o.zip", b"stale")
        self.file(INVENTORY, b"stale")
        self.assert_failed_write()

    @unittest.skipUnless(NODE, "the compactor runs on Node")
    def test_a_failed_first_write_reports_without_leftovers(self):
        self.assert_failed_write()


if __name__ == "__main__":
    unittest.main()

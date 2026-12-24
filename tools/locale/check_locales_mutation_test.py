#!/usr/bin/env python3
# tools/locale/check_locales_mutation_test.py

"""
==============================================================================
MODULE: Locale Consistency Checker Mutation Tests
DESCRIPTION:
Behavioural controls of the locale checker on constructed locale
directories: exact report, exit status and rewritten bytes.
==============================================================================
"""

from __future__ import annotations

import contextlib
import io
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import check_locales as owner  # noqa: E402

BOM = b"\xef\xbb\xbf"
HEADER = "Locale     Total   Missing   Extra   Untranslated"


class Fixture(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="check-locales-mutation-")
        self.addCleanup(temp.cleanup)
        self.dir = Path(temp.name)
        patcher = patch.object(owner, "LOCALES_DIR", self.dir)
        patcher.start()
        self.addCleanup(patcher.stop)

    def put(self, name, data, bom=False):
        path = self.dir / f"{name}.json"
        path.write_bytes((BOM if bom else b"") + json.dumps(data).encode("utf-8"))
        return path

    def run_main(self, *argv):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            status = owner.main(list(argv))
        return status, out.getvalue(), err.getvalue()


class JsonHelpers(Fixture):
    def test_the_unpatched_directory_is_the_shipped_i18n_locales(self):
        probe = subprocess.run(
            [sys.executable, "-c", "import check_locales as c; print(c.LOCALES_DIR / 'en.json')"],
            cwd=HERE,
            capture_output=True,
            text=True,
            check=True,
        )
        reference = Path(probe.stdout.strip())
        self.assertEqual(reference.parts[-5:], ("core", "i18n", "data", "locales", "en.json"))
        self.assertTrue(reference.is_file())

    def test_load_accepts_a_bom_and_refuses_a_non_object(self):
        path = self.put("fr", {"a": "é"}, bom=True)
        self.assertEqual(owner.load_locale(path), {"a": "é"})
        path = self.put("xx", ["a"])
        with self.assertRaisesRegex(ValueError, r"^xx\.json: top-level value must be an object$"):
            owner.load_locale(path)

    def test_dump_writes_sorted_tab_indented_utf8_with_lf_and_no_bom(self):
        path = self.dir / "out.json"
        owner.dump_locale(path, {"b": "é", "a": "1"})
        self.assertEqual(path.read_bytes(), '{\n\t"a": "1",\n\t"b": "é"\n}\n'.encode("utf-8"))

    def test_dump_asks_for_lf_on_every_host(self):
        seen = {}

        def opened(path, mode="r", **kwargs):
            seen.update(kwargs, mode=mode)
            return io.StringIO()

        with patch.object(Path, "open", opened):
            owner.dump_locale(self.dir / "out.json", {})
        self.assertEqual(seen, {"mode": "w", "encoding": "utf-8", "newline": "\n"})


class Comparison(unittest.TestCase):
    def test_missing_extra_and_untranslated_are_counted_separately(self):
        reference = {"d": "D", "a": "A", "c": "C", "b": "B", "e": "E"}
        locale = {"a": "A", "b": "B", "c": "traduit", "z": "Z", "y": "D"}
        self.assertEqual(owner.compare(reference, locale), (["d", "e"], ["y", "z"], 2))

    def test_fix_follows_the_reference_keys_and_keeps_translations(self):
        fixed = owner.fix_locale({"b": "B", "a": "A"}, {"a": "à", "z": "Z"})
        self.assertEqual(fixed, {"b": "B", "a": "à"})
        self.assertEqual(list(fixed), ["b", "a"])


class CommandLine(Fixture):
    def test_matching_locales_pass_and_the_reference_is_not_listed(self):
        self.put("en", {"a": "A", "b": "B"})
        self.put("fr", {"a": "A", "b": "Bé"})
        status, out, err = self.run_main()
        self.assertEqual(status, 0)
        self.assertEqual(err, "")
        self.assertEqual(
            out.splitlines(),
            [
                "Reference en.json: 2 keys",
                "",
                HEADER,
                "fr             2         0       0              1    OK",
                "",
                "All locales mirror en.json's key set.",
            ],
        )

    def test_a_missing_reference_is_a_distinct_status(self):
        self.put("fr", {})
        status, out, err = self.run_main()
        self.assertEqual(status, 2)
        self.assertEqual(out, "")
        self.assertEqual(
            err.strip(), f"ERROR: reference locale not found at {self.dir / 'en.json'}"
        )

    def test_divergences_list_five_of_each_and_count_the_rest(self):
        self.put("en", {f"k{index}": "v" for index in range(7)})
        self.put("fr", {f"x{index}": "v" for index in range(8)})
        status, out, _err = self.run_main()
        self.assertEqual(status, 1)
        self.assertEqual(
            out.splitlines()[3:],
            ["fr             8         7       8              0    FAIL"]
            + [f"  - missing: k{index}" for index in range(5)]
            + ["  - ... and 2 more missing"]
            + [f"  - extra:   x{index}" for index in range(5)]
            + [
                "  - ... and 3 more extra",
                "",
                "ERROR: locale key sets diverge from en.json. Run with --fix to auto-correct.",
            ],
        )

    def test_exactly_five_of_each_are_listed_without_a_remainder_line(self):
        self.put("en", {f"k{index}": "v" for index in range(5)})
        self.put("fr", {f"x{index}": "v" for index in range(5)})
        _status, out, _err = self.run_main()
        self.assertNotIn("more", out)

    def test_six_differences_name_one_remaining(self):
        self.put("en", {f"k{index}": "v" for index in range(6)})
        self.put("fr", {f"x{index}": "v" for index in range(6)})
        _status, out, _err = self.run_main()
        self.assertIn("  - ... and 1 more missing\n", out)
        self.assertIn("  - ... and 1 more extra\n", out)

    def test_only_missing_or_only_extra_keys_each_fail(self):
        self.put("en", {"a": "A", "b": "B"})
        for locale in ({"a": "A"}, {"a": "A", "b": "B", "c": "C"}):
            with self.subTest(locale=locale):
                self.put("fr", locale)
                status, out, _err = self.run_main()
                self.assertEqual(status, 1)
                self.assertIn("FAIL", out)

    def test_fix_rewrites_only_divergent_locales_and_succeeds(self):
        self.put("en", {"b": "B", "a": "A"})
        fine = self.put("de", {"a": "x", "b": "y"})
        untouched = fine.read_bytes()
        bad = self.put("fr", {"a": "à", "z": "Z", "y": "Y"})
        status, out, _err = self.run_main("--fix")
        self.assertEqual(status, 0)
        self.assertEqual(bad.read_bytes(), '{\n\t"a": "à",\n\t"b": "B"\n}\n'.encode("utf-8"))
        self.assertEqual(fine.read_bytes(), untouched)
        self.assertIn("  -> fr.json: rewrote (added 1, removed 2)\n", out)
        self.assertNotIn("de.json", out)
        self.assertTrue(out.endswith("\nLocales fixed. Re-run without --fix to verify.\n"))

    def test_fix_on_matching_locales_reports_nothing_to_fix(self):
        self.put("en", {"a": "A"})
        self.put("fr", {"a": "B"})
        status, out, _err = self.run_main("--fix")
        self.assertEqual(status, 0)
        self.assertTrue(out.endswith("\nAll locales mirror en.json's key set.\n"), out)

    def test_a_bom_fails_every_file_reference_included(self):
        self.put("en", {"a": "A"}, bom=True)
        fr = self.put("fr", {"a": "B"}, bom=True)
        before = fr.read_bytes()
        status, out, _err = self.run_main()
        self.assertEqual(status, 1)
        self.assertEqual(fr.read_bytes(), before)
        for name in ("en", "fr"):
            self.assertIn(f"  - BOM: {name}.json starts with a UTF-8 BOM (run --fix)\n", out)

    def test_fix_strips_the_bom(self):
        en = self.put("en", {"a": "A"}, bom=True)
        status, out, _err = self.run_main("--fix")
        self.assertEqual(status, 0)
        self.assertEqual(en.read_bytes(), b'{\n\t"a": "A"\n}\n')
        self.assertIn("  -> en.json: stripped UTF-8 BOM\n", out)
        self.assertNotIn("  - BOM:", out)

    def test_the_script_takes_its_arguments_and_exits_with_the_status_of_main(self):
        launch = (
            "import pathlib, runpy, sys\n"
            "sys.path.insert(0, sys.argv[1])\n"
            "import tools.lib.paths as paths\n"
            "locales = pathlib.Path(sys.argv[2])\n"
            "paths.shared = lambda *parts: locales\n"
            "script = sys.argv[3]\n"
            "sys.argv = [script, *sys.argv[4:]]\n"
            "runpy.run_path(script, run_name='__main__')\n"
        )

        def script(*arguments):
            return subprocess.run(
                [
                    sys.executable,
                    "-c",
                    launch,
                    str(HERE.parents[1]),
                    str(self.dir),
                    str(HERE / "check_locales.py"),
                    *arguments,
                ],
                capture_output=True,
                text=True,
                check=False,
            )

        first = script()
        self.assertEqual(first.returncode, 2, first.stderr)
        self.put("en", {"a": "A"}, bom=True)
        self.assertEqual(script().returncode, 1)
        self.assertEqual(script("--fix").returncode, 0)
        self.assertEqual((self.dir / "en.json").read_bytes(), b'{\n\t"a": "A"\n}\n')
        help_text = " ".join(script("--help").stdout.split())
        self.assertNotIn("XX", help_text)
        self.assertIn("Check (or fix) the key set of every locale against en.json.", help_text)
        self.assertIn("Rewrite each locale so its key set matches en.json exactly.", help_text)


if __name__ == "__main__":
    unittest.main()

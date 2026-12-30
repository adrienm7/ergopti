#!/usr/bin/env python3
# tools/locale/check_locales_cases_test.py

"""
==============================================================================
MODULE: Locale Consistency Checker Cases
DESCRIPTION:
What the parity check reports and what ``--fix`` rewrites, on made-up locale
files in a temporary folder. The shipped catalogue is only read, and only to
prove the checker looks at it.
==============================================================================
"""

from __future__ import annotations

import contextlib
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import check_locales as owner  # noqa: E402
from tools.lib._generated import repo_paths  # noqa: E402
from tools.lib import paths  # noqa: E402

# Where the checker, its path resolver and the catalogue stand in a checkout.
TOOL = HERE.relative_to(paths.REPO_ROOT)
LIB = TOOL.parent / "lib"
CATALOGUE = owner.LOCALES_DIR.relative_to(paths.SHARED_DIR)

BOM = b"\xef\xbb\xbf"
HEADER = "Locale     Total   Missing   Extra   Untranslated"
DIVERGED = "ERROR: locale key sets diverge from en.json. Run with --fix to auto-correct."
FIXED = "Locales fixed. Re-run without --fix to verify."
MIRRORED = "All locales mirror en.json's key set."


def row(code, total, missing, extra, same, status):
    return f"{code:<8}{total:>8}{missing:>10}{extra:>8}{same:>15}    {status}"


def summary(count, *body):
    return [f"Reference en.json: {count} keys", "", HEADER, *body]


class Sandbox(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="check-locales-")
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.dir = self.root / "locales"
        self.dir.mkdir()
        patcher = patch.object(owner, "LOCALES_DIR", self.dir)
        patcher.start()
        self.addCleanup(patcher.stop)

    def put(self, code, content, bom=False):
        path = self.dir / f"{code}.json"
        text = content if isinstance(content, str) else json.dumps(content, ensure_ascii=False)
        path.write_bytes((BOM if bom else b"") + text.encode("utf-8"))
        return path

    def run_main(self, *argv):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            status = owner.main(list(argv))
        return status, out.getvalue().splitlines(), err.getvalue()

    def snapshot(self):
        return {path.name: path.read_bytes() for path in sorted(self.dir.iterdir())}


class Report(Sandbox):
    def test_matching_locales_pass_and_count_values_still_in_english(self):
        self.put("en", {"a": "Yes", "b": "No", "c": "Maybe"})
        self.put("fr", {"a": "Oui", "b": "No", "c": "Maybe"})
        self.put("de", {"a": "Ja", "b": "Nein", "c": "Vielleicht"})
        before = self.snapshot()
        status, out, err = self.run_main()
        self.assertEqual((status, err), (0, ""))
        self.assertEqual(
            out,
            summary(3, row("de", 3, 0, 0, 0, "OK"), row("fr", 3, 0, 0, 2, "OK"), "", MIRRORED),
        )
        self.assertEqual(self.snapshot(), before)

    def test_a_missing_key_alone_and_an_extra_key_alone_each_fail(self):
        self.put("en", {"a": "A", "b": "B"})
        for label, locale, line, detail in (
            ("missing", {"a": "x"}, row("fr", 1, 1, 0, 0, "FAIL"), "  - missing: b"),
            (
                "extra",
                {"a": "x", "b": "y", "z": "w"},
                row("fr", 3, 0, 1, 0, "FAIL"),
                "  - extra:   z",
            ),
        ):
            with self.subTest(label=label):
                path = self.put("fr", locale)
                raw = path.read_bytes()
                status, out, _err = self.run_main()
                self.assertEqual(status, 1)
                self.assertEqual(out, summary(2, line, detail, "", DIVERGED))
                self.assertEqual(path.read_bytes(), raw)

    def test_a_failure_is_remembered_after_a_later_locale_passes(self):
        self.put("en", {"a": "A"})
        self.put("de", {})
        self.put("fr", {"a": "x"})
        status, out, _err = self.run_main()
        self.assertEqual((status, out[-1]), (1, DIVERGED))

    def test_five_keys_of_each_kind_are_listed_without_a_remainder(self):
        self.put("en", {f"m{index}": "v" for index in range(5)})
        self.put("fr", {f"x{index}": "v" for index in range(5)})
        _status, out, _err = self.run_main()
        self.assertEqual(
            out[4:-2],
            [f"  - missing: m{index}" for index in range(5)]
            + [f"  - extra:   x{index}" for index in range(5)],
        )

    def test_beyond_five_keys_the_remainder_is_counted_in_key_order(self):
        self.put("en", {f"m{index}": "v" for index in reversed(range(6))})
        self.put("fr", {f"x{index}": "v" for index in reversed(range(6))})
        _status, out, _err = self.run_main()
        self.assertEqual(
            out[4:-2],
            [f"  - missing: m{index}" for index in range(5)]
            + ["  - ... and 1 more missing"]
            + [f"  - extra:   x{index}" for index in range(5)]
            + ["  - ... and 1 more extra"],
        )

    def test_files_that_are_not_json_locales_are_ignored(self):
        self.put("en", {"a": "A"})
        (self.dir / "notes.txt").write_text("not a locale", encoding="utf-8")
        status, out, _err = self.run_main()
        self.assertEqual((status, out), (0, summary(1, "", MIRRORED)))

    def test_locales_are_listed_in_name_order(self):
        for code in ("en", "sv", "da", "nl", "ar", "fr", "de"):
            self.put(code, {})
        _status, out, _err = self.run_main()
        codes = [line.split()[0] for line in out[3:-2]]
        self.assertEqual(codes, ["ar", "da", "de", "fr", "nl", "sv"])


class Refusals(Sandbox):
    def test_a_missing_reference_is_refused_with_its_own_status(self):
        self.put("fr", {"a": "x"})
        status, out, err = self.run_main()
        self.assertEqual((status, out), (2, []))
        self.assertEqual(err, f"ERROR: reference locale not found at {self.dir / 'en.json'}\n")

    def test_a_locale_that_is_no_object_is_refused_by_name(self):
        self.put("en", {"a": "A"})
        self.put("fr", '["a"]')
        with self.assertRaises(ValueError) as caught:
            self.run_main("--fix")
        self.assertEqual(str(caught.exception), "fr.json: top-level value must be an object")

    def test_malformed_json_is_never_read_as_success(self):
        self.put("en", {"a": "A"})
        path = self.put("fr", '{"a": "x",,}')
        raw = path.read_bytes()
        with self.assertRaises(json.JSONDecodeError):
            self.run_main("--fix")
        self.assertEqual(path.read_bytes(), raw)


class ByteOrderMark(Sandbox):
    def test_a_mark_on_any_file_fails_the_check_and_changes_nothing(self):
        for code, marked in (("en", "en"), ("fr", "fr")):
            with self.subTest(marked=marked):
                self.put("en", {"a": "A"}, bom=marked == "en")
                self.put("fr", {"a": "x"}, bom=code == "fr")
                before = self.snapshot()
                status, out, _err = self.run_main()
                self.assertEqual(status, 1)
                self.assertEqual(
                    out[3], f"  - BOM: {marked}.json starts with a UTF-8 BOM (run --fix)"
                )
                self.assertEqual(out[4:], [row("fr", 1, 0, 0, 0, "OK"), "", DIVERGED])
                self.assertEqual(self.snapshot(), before)

    def test_fix_strips_the_mark_and_keeps_every_value(self):
        self.put("en", {"a": "A"}, bom=True)
        self.put("fr", {"a": "é"}, bom=True)
        status, out, _err = self.run_main("--fix")
        self.assertEqual(status, 0)
        self.assertEqual(
            out,
            summary(1)[:2]
            + [
                HEADER,
                "  -> en.json: stripped UTF-8 BOM",
                "  -> fr.json: stripped UTF-8 BOM",
                row("fr", 1, 0, 0, 0, "OK"),
                "",
                MIRRORED,
            ],
        )
        self.assertEqual(
            self.snapshot(),
            {
                "en.json": b'{\n\t"a": "A"\n}\n',
                "fr.json": '{\n\t"a": "é"\n}\n'.encode("utf-8"),
            },
        )


class Fix(Sandbox):
    def test_extra_keys_go_missing_keys_get_english_and_translations_stay(self):
        self.put("en", {"b": "Bee", "a": "Ay", "c": "Sea"})
        path = self.put("fr", {"c": "Mer", "old": "périmé"})
        untouched = self.put("de", '{"c":"See","b":"B","a":"A"}')
        raw = untouched.read_bytes()
        status, out, _err = self.run_main("--fix")
        self.assertEqual(status, 0)
        self.assertEqual(out[-4:], [row("fr", 2, 2, 1, 0, "FAIL"), out[-3], "", FIXED])
        self.assertEqual(out[-3], "  -> fr.json: rewrote (added 2, removed 1)")
        self.assertEqual(path.read_bytes(), b'{\n\t"a": "Ay",\n\t"b": "Bee",\n\t"c": "Mer"\n}\n')
        self.assertEqual(untouched.read_bytes(), raw)
        self.assertEqual(self.run_main()[0], 0)

    def test_a_fixed_locale_is_written_with_unix_line_ends_on_every_system(self):
        self.put("en", {"a": "A"})
        self.put("fr", {})
        opened = []
        native_open = Path.open

        def record(path, mode="r", *args, **kwargs):
            if "w" in mode:
                opened.append((path.name, kwargs.get("newline")))
            return native_open(path, mode, *args, **kwargs)

        with patch.object(Path, "open", record):
            self.run_main("--fix")
        self.assertEqual(opened, [("fr.json", "\n")])


class Comparison(unittest.TestCase):
    def test_compare_reports_sorted_differences_and_shared_values(self):
        reference = {"c": "3", "a": "1", "b": "2", "d": "4"}
        locale = {"z": "1", "y": "0", "b": "2", "d": "other"}
        self.assertEqual(owner.compare(reference, locale), (["a", "c"], ["y", "z"], 1))

    def test_fix_follows_the_reference_and_leaves_its_inputs_alone(self):
        reference, locale = {"b": "B", "a": "A"}, {"a": "", "x": "X"}
        fixed = owner.fix_locale(reference, locale)
        self.assertEqual(list(fixed.items()), [("b", "B"), ("a", "")])
        self.assertEqual((reference, locale), ({"b": "B", "a": "A"}, {"a": "", "x": "X"}))


class Script(unittest.TestCase):
    """The script itself, beside a stand-in path resolver in a temporary tree."""

    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="check-locales-script-")
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        self.root = root
        self.locales = root / "shared" / CATALOGUE
        for folder in (root / TOOL, root / LIB, self.locales):
            folder.mkdir(parents=True)
        self.script = root / TOOL / "check_locales.py"
        shutil.copyfile(HERE / "check_locales.py", self.script)
        # The generated reader finds the root by the manifest above it.
        reader = Path(repo_paths.__file__)
        (root / LIB / reader.parent.name).mkdir()
        shutil.copyfile(reader, root / LIB / reader.parent.name / reader.name)
        manifest = root / repo_paths.MANIFEST_REL
        manifest.parent.mkdir()
        manifest.write_text("{}", encoding="utf-8")
        (root / LIB / "paths.py").write_text(
            "from pathlib import Path\n"
            "def shared(*parts):\n"
            f"    return Path({str(root / 'shared')!r}).joinpath(*parts)\n",
            encoding="utf-8",
        )
        (self.locales / "en.json").write_text('{"a": "é"}', encoding="utf-8")

    def launch(self, *argv, **env):
        return subprocess.run(
            [sys.executable, "-X", "utf8=0", str(self.script), *argv],
            cwd=self.script.parent,
            env={**os.environ, "PYTHONIOENCODING": "utf-8", **env},
            capture_output=True,
            text=True,
            encoding="utf-8",
            check=False,
        )

    def test_the_exit_status_and_arguments_are_those_of_the_command_line(self):
        locale = self.locales / "fr.json"
        locale.write_text("{}", encoding="utf-8")
        self.assertEqual(self.launch().returncode, 1)
        self.assertEqual(self.launch("--fix").returncode, 0)
        self.assertEqual(self.launch().returncode, 0)

    def test_accented_values_survive_a_host_without_a_utf8_locale(self):
        locale = self.locales / "fr.json"
        locale.write_text("{}", encoding="utf-8")
        result = self.launch("--fix", LC_ALL="C", PYTHONCOERCECLOCALE="0")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(locale.read_bytes(), '{\n\t"a": "é"\n}\n'.encode("utf-8"))

    def test_a_foreign_tools_package_does_not_replace_the_repository_one(self):
        elsewhere = self.root / "elsewhere"
        (elsewhere / LIB).mkdir(parents=True)
        (elsewhere / LIB / "paths.py").write_text("raise SystemExit(7)\n", "utf-8")
        launch = "import runpy, sys; runpy.run_path(sys.argv[1])"
        result = subprocess.run(
            [sys.executable, "-c", launch, str(self.script)],
            cwd=elsewhere,
            capture_output=True,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_help_describes_the_check_and_the_fix(self):
        result = self.launch("--help", COLUMNS="200")
        self.assertEqual(result.returncode, 0, result.stderr)
        text = " ".join(result.stdout.split())
        self.assertIn("Check (or fix) the key set of every locale against en.json.", text)
        self.assertIn("Rewrite each locale so its key set matches en.json exactly.", text)
        self.assertNotIn("XX", text)


class ShippedCatalogue(unittest.TestCase):
    def test_the_checker_reads_the_catalogue_of_the_shared_tree(self):
        self.assertTrue((owner.LOCALES_DIR / "en.json").is_file())
        self.assertGreater(len(list(owner.LOCALES_DIR.glob("*.json"))), 20)


if __name__ == "__main__":
    unittest.main()

# tools/format_toml_hotstrings_mutation_test.py

"""
==============================================================================
MODULE: TOML Formatter Hotstring Mutation Tests
DESCRIPTION:
Behavioural controls of the formatter's hotstring mode: ordering, parsing,
conflict tags and its command line, on temporary files.
==============================================================================
"""

from __future__ import annotations

import contextlib
import io
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import format_toml as owner  # noqa: E402
import format_toml_mutation_test as base  # noqa: E402

DIRECTIVE = "# format_toml: preserve-rule-order"
TAGGER = base.at("tools.build", "generators/tag-hotstring-conflicts.cjs")
FORMATTER = base.at("tools", "format_toml.py")


class OrderDirective(unittest.TestCase):
    def test_the_directive_counts_only_in_the_comment_preamble(self):
        self.assertTrue(owner._hs_preserves_rule_order(f"# a\n\n  {DIRECTIVE}  \n[[s]]\n"))
        self.assertFalse(owner._hs_preserves_rule_order(f"[[s]]\n{DIRECTIVE}\n"))
        self.assertFalse(owner._hs_preserves_rule_order("# a\n\n"))
        self.assertFalse(owner._hs_preserves_rule_order(""))

    def test_ordered_files_keep_order_and_normalise_layout(self):
        source = (
            f"{DIRECTIVE}\n\n[meta]  \nk = 1\n"
            '[[ b ]]\n# note  \n  "z"   =   { output = "1" }\n\n'
            '[[a]]\n"é" = { output = "2" }     # why\n'
            "[[b]]\n\n\n"
        )
        expected = [
            DIRECTIVE,
            "",
            "[meta]",
            "k = 1",
            "[[b]]",
            "# note",
            '"z" = { output = "1" }',
            "",
            "[[a]]",
            '"é" = { output = "2" } # why',
            "[[b]]",
        ]
        self.assertEqual(owner._hs_parse_ordered(source), expected)
        self.assertEqual(owner._hs_rebuild(owner._hs_parse(source)), "\n".join(expected) + "\n")

    def test_ordered_refusals_name_the_cause_and_line(self):
        for source, message in (
            ("a = ", r"^Invalid ordered hotstring TOML: "),
            ('[["a]b"]]\n', r"^Unsupported ordered hotstring array header at line 1$"),
            ('[[s]]\n[[t]] # c\n', r"^Unsupported ordered hotstring array header at line 2$"),
            ("[[s]]\nbare = 1\n", r"^Unsupported ordered hotstring record at line 2$"),
        ):  # fmt: skip
            with self.subTest(source=source):
                with self.assertRaisesRegex(ValueError, message):
                    owner._hs_parse_ordered(source)

    def test_a_change_of_decoded_values_is_refused(self):
        with self.assertRaisesRegex(
            ValueError, r"^Ordered hotstring formatting would change TOML values$"
        ):
            owner._hs_parse_ordered('m = """a  \nb"""\n')

    def test_without_tomllib_the_refusal_states_the_requirement(self):
        with patch.dict(sys.modules, {"tomllib": None}):
            with self.assertRaisesRegex(
                ValueError, r"^Ordered hotstrings require Python 3\.11\+ for syntax admission$"
            ):
                owner._hs_parse_ordered("")


class LineEnds(unittest.TestCase):
    """TOML ends a line on a line feed only; Python's splitlines() also cuts elsewhere."""

    MARKS = ("\u2028", "\u2029", "\x85")

    def test_an_ordered_file_keeps_the_marks_it_holds(self):
        for mark in self.MARKS:
            with self.subTest(repr(mark)):
                source = (
                    f'{DIRECTIVE}\n# a{mark}b\nk = "a{mark}b"\n[[s]]\n'
                    f'"x{mark}y" = {{ output = "a{mark}b" }}\n'
                )
                self.assertEqual(owner._hs_rebuild(owner._hs_parse(source)), source)

    def test_a_sorted_file_keeps_the_marks_it_holds(self):
        for mark in self.MARKS:
            with self.subTest(repr(mark)):
                parsed = owner._hs_parse(
                    f'k = "a{mark}b"\n[[s]]\n# c{mark}d\n"x{mark}y" = {{ output = "{mark}b" }}\n'
                )
                self.assertEqual(
                    parsed,
                    {
                        "meta_lines": [f'k = "a{mark}b"'],
                        "sections": {"s": [(f"x{mark}y", f'{{ output = "{mark}b" }}')]},
                        "comments": {("s", f"x{mark}y"): [f"# c{mark}d"]},
                    },
                )

    def test_a_mark_in_a_comment_never_opens_the_file_early(self):
        for mark in self.MARKS:
            with self.subTest(repr(mark)):
                self.assertTrue(owner._hs_preserves_rule_order(f"# a{mark}b\n{DIRECTIVE}\n"))


class SortKey(unittest.TestCase):
    def test_accents_and_ligatures_sort_with_their_base_letters(self):
        words = ["z", "é", "f", "E", "e", "œuf", "ofx", "of", "æ", "ad", "af"]
        self.assertEqual(
            sorted(words, key=owner._locale_sort_key),
            ["ad", "æ", "af", "E", "e", "é", "f", "œuf", "of", "ofx", "z"],
        )
        self.assertEqual(owner._locale_sort_key("É"), ("e", "é"))


class Parsing(unittest.TestCase):
    def test_meta_sections_and_comments_are_attached_where_they_belong(self):
        source = (
            "# title  \nk = 1\n\n# ====\n# ====\n\n"
            "[[a]]\n# above y\n\n# ====\n  # also y\n"
            '"y" = {o=1}\n# trailing a\n'
            "[[b]]\n# above x\n"
            '"x" = {o=2}  # beside x\n'
            "[[a]]\n"
            '"w" = {o=3}\n# last\n'
        )
        self.assertEqual(
            owner._hs_parse(source),
            {
                "meta_lines": ["# title", "k = 1"],
                "sections": {"a": [("y", "{o=1}"), ("w", "{o=3}")], "b": [("x", "{o=2}")]},
                "comments": {
                    ("a", "y"): ["# above y", "# also y"],
                    ("b", None): ["# trailing a"],
                    ("b", "x"): ["# above x", "# beside x"],
                    ("a", None): ["# last"],
                },
            },
        )

    def test_an_unreadable_line_is_an_error_with_its_number(self):
        with self.assertRaisesRegex(ValueError, r"^Line 2 is no hotstring rule: nope$"):
            owner._hs_parse("[[a]]\nnope  \n")

    def test_rebuilding_sorts_sections_and_rules_and_is_stable(self):
        parsed = {
            "meta_lines": ["k = 1", "", ""],
            "sections": {"z": [("b", "{2}"), ("a", "{1}")], "éa": []},
            "comments": {("z", None): ["# s"], ("z", "b"): ["# r"]},
        }
        expected = "\n".join(
            ["k = 1", "", "", "", "", ""]
            + base.banner("Éa")
            + ["", "[[éa]]", "", "", "", "", ""]
            + base.banner("Z")
            + ["", "# s", "[[z]]", '"a" = {1}', "# r", '"b" = {2}', ""]
        )
        self.assertEqual(owner._hs_rebuild(parsed), expected)
        self.assertEqual(owner._hs_rebuild(owner._hs_parse(expected)), expected)


class Conflicts(unittest.TestCase):
    def check(self, value):
        owner._hs_check_conflicts({"sections": {"s": [("t", value)]}})

    def test_only_a_last_sorted_unique_tag_is_accepted(self):
        self.check('{ output = "a" }')
        self.check('{ o = 1, conflicts = ["de", "fr"] }')
        self.check('{ o = 1, conflicts = ["de"] }')
        owner._hs_check_conflicts({"ordered_lines": []})
        for value in (
            '{ conflicts = ["de"], o = 1 }',
            '{ o = 1, conflicts = ["fr", "de"] }',
            '{ o = 1, conflicts = ["de", "de"] }',
        ):
            with self.subTest(value=value):
                with self.assertRaises(ValueError) as caught:
                    self.check(value)
                self.assertEqual(
                    str(caught.exception),
                    f'[[s]] "t": conflicts must be the last member, sorted (run node {TAGGER})',
                )

    def test_a_rule_without_the_tag_does_not_end_the_check(self):
        with self.assertRaises(ValueError):
            owner._hs_check_conflicts({"sections": {"s": [("a", "{}"), ("b", "{conflicts = []}")]}})


SORTED = "\n".join(["", "", "", "", ""] + base.banner("S") + ["", "[[s]]", '"a" = {1}', ""])


class SortFile(base.Temporary):
    def sort(self, path, check=False):
        out = io.StringIO()
        with patch.object(owner, "_REPO_ROOT", self.root), contextlib.redirect_stdout(out):
            changed = owner.sort_hotstring_file(path, check=check)
        return changed, out.getvalue()

    def test_an_unsorted_file_is_reported_then_rewritten_with_lf(self):
        path = self.put("d/f.toml", base.BOM + '[[s]]\n"a" = {1}\n')
        before = path.read_bytes()
        self.assertEqual(self.sort(path, check=True), (True, f"  FAIL  {Path('d/f.toml')}\n"))
        self.assertEqual(path.read_bytes(), before)
        seen = []
        native = Path.write_text

        def write_text(target, data, **kwargs):
            seen.append(kwargs)
            return native(target, data, **kwargs)

        with patch.object(Path, "write_text", write_text):
            self.assertEqual(self.sort(path), (True, f"  formatted  {Path('d/f.toml')}\n"))
        self.assertEqual(seen, [{"encoding": "utf-8", "newline": "\n"}])
        self.assertEqual(path.read_bytes(), SORTED.encode("utf-8"))
        with patch.object(Path, "write_text", side_effect=AssertionError("rewritten")):
            self.assertEqual(self.sort(path), (False, f"  ok         {Path('d/f.toml')}\n"))
        self.assertEqual(self.sort(path, check=True), (False, f"  ok    {Path('d/f.toml')}\n"))

    def test_a_relative_path_is_printed_as_given(self):
        self.put("f.toml", SORTED)
        with contextlib.chdir(self.root):
            self.assertEqual(self.sort(Path("f.toml")), (False, "  ok         f.toml\n"))

    def test_the_default_is_to_write(self):
        path = self.put("f.toml", '[[s]]\n"a" = {1}\n')
        with patch.object(owner, "_REPO_ROOT", self.root):
            with contextlib.redirect_stdout(io.StringIO()):
                owner.sort_hotstring_file(path)
        self.assertEqual(path.read_bytes(), SORTED.encode("utf-8"))

    def test_a_bad_conflict_tag_is_refused_before_writing(self):
        path = self.put("f.toml", '[[s]]\n"a" = {conflicts = ["de"], o = 1}\n')
        before = path.read_bytes()
        with self.assertRaises(ValueError):
            self.sort(path)
        self.assertEqual(path.read_bytes(), before)


class HotstringCommand(SortFile):
    def command(self, *argv):
        with patch.object(owner, "_REPO_ROOT", self.root):
            return self.run_cli("--hotstrings", *argv)

    def test_check_fails_with_advice_and_writing_succeeds(self):
        bad = self.put("bad.toml", '[[s]]\n"a" = {1}\n')
        good = self.put("good.toml", SORTED)
        status, out = self.command(str(bad), "--check", str(good))
        self.assertEqual(status, 1)
        self.assertEqual(
            out,
            "  FAIL  bad.toml\n  ok    good.toml\n\n"
            "Some hotstring files are not sorted/formatted.\n"
            f"Run: python3 {FORMATTER} --hotstrings --all\n",
        )
        self.assertEqual(self.command(str(bad)), (None, "  formatted  bad.toml\n"))
        self.assertEqual(self.command(str(good), "--check"), (None, "  ok    good.toml\n"))

    def test_all_takes_the_discovered_files(self):
        path = self.put("x.toml", SORTED)
        with patch.object(owner, "hotstring_files", return_value=[path]):
            self.assertEqual(self.command("--all", "--check"), (None, "  ok    x.toml\n"))

    def test_no_target_or_a_missing_one_fails_before_any_write(self):
        self.assertEqual(self.command("--check"), (1, "Error: provide a file path or use --all\n"))
        bad = self.put("bad.toml", '[[s]]\n"a" = {1}\n')
        before = bad.read_bytes()
        absent = self.root / "no.toml"
        self.assertEqual(self.command(str(bad), str(absent)), (1, f"  missing  {absent}\n"))
        self.assertEqual(bad.read_bytes(), before)


if __name__ == "__main__":
    unittest.main()

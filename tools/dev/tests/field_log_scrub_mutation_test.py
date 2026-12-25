#!/usr/bin/env python3
# tools/dev/tests/field_log_scrub_mutation_test.py
"""Mutation-killing tests for field-log-scrub.py: one synthetic line per spelling."""

from __future__ import annotations

import contextlib
import io
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from script_loading_mutation_test import DEV, load_script, run_script

SCRIPT = DEV / "field-report/field-log-scrub.py"
MODULE = load_script(SCRIPT, "field_log_scrub_m")

OUTPUTS = {"abc": {"public text"}}
W = "<text withheld>"


class BundledTests(unittest.TestCase):
    def test_triggers_and_outputs_are_folded(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            (folder / "sub").mkdir()
            (folder / "a.toml").write_text(
                '[[s]]\n"ABC" = { output = "One" }\n"noout" = { is_word = true }\n'
                '"num" = { output = 3 }\n"str" = "x"\n'
                '[[_meta]]\n"hidden" = { output = "h" }\n[table]\n"t" = { output = "t" }\n',
                encoding="utf-8",
            )
            (folder / "sub" / "b.toml").write_text(
                '[[s]]\n"abc" = { output = "TWO" }\n', encoding="utf-8"
            )
            self.assertEqual(MODULE.bundled_outputs(folder), {"abc": {"one", "two"}})


class RecordTests(unittest.TestCase):
    def check(self, line, expected, withheld=True):
        self.assertEqual(MODULE.scrub_record(line, OUTPUTS), (expected, withheld))

    def test_expansions(self) -> None:
        self.check("x Auto-expand: 'AbC' → 'Public Text'.", "x Auto-expand: 'AbC' → <bundled>.")
        self.check("Terminator-expand: 'abc' → 'mine'.", "Terminator-expand: 'abc' → <personal>.")
        self.check(
            "Auto-expand: 'zz' → 'public text'.", "Auto-expand: <personal trigger> → <personal>."
        )

    def test_fired_triggers(self) -> None:
        self.check(
            "a KL_LogHotstring: trigger='ABC' cat=x", "a KL_LogHotstring: trigger='ABC' cat=x"
        )
        self.check(
            "Fire-log drain failed for trigger 'secret': boom",
            "Fire-log drain failed for trigger <personal trigger>: boom",
        )

    def test_prompts_and_chunks(self) -> None:
        self.check("STREAM_PROMPT (3 chars) m -> abc", f"STREAM_PROMPT (3 chars) m -> {W}")
        self.check("t PROMPT (12 chars) -> abc", f"t PROMPT (12 chars) -> {W}")
        self.check("t STREAM chunk (3 bytes): 'abc'", f"t STREAM chunk (3 bytes): {W}")

    def test_every_withheld_spelling(self) -> None:
        cases = [
            ("p KEEP: keystroke 'a' ignored x", f"p KEEP: keystroke {W} ignored x"),
            ("DISMISS: keystroke 'a' typed x", f"DISMISS: keystroke {W} typed x"),
            ("OnChar error for char 'a': boom", f"OnChar error for char {W}: boom"),
            ("UIA wrap error for char 'a': boom", f"UIA wrap error for char {W}: boom"),
            (
                "DBG calling TooltipShow: 2 item(s), first='abc'.",
                f"DBG calling TooltipShow: 2 item(s), first={W}.",
            ),
            ("Raw (5c): hello", f"Raw (5c): {W}"),
            ("Opening the selected path 'x'… now", f"Opening the selected path {W}… now"),
            (
                "Handed the selected url 'x' to the shell. ok",
                f"Handed the selected url {W} to the shell. ok",
            ),
            ("Registry navigation to 'x' did not work", f"Registry navigation to {W} did not work"),
            ("inject(): bc=3 text='a'b", f"inject(): bc=3 text={W}"),
            ("Cannot deliver 'x' before y", f"Cannot deliver {W} before y"),
            ("Cannot deliver 'x' — why", f"Cannot deliver {W} — why"),
            ("selection window opened — typing 'x'.", f"selection window opened — typing {W}."),
            ("model said «abc", f"model said {W}"),
        ]
        for line, expected in cases:
            with self.subTest(line=line):
                self.check(line, expected)
                self.check("pre " + line, "pre " + expected)

    def test_other_lines_are_kept(self) -> None:
        self.check("Boot complete.", "Boot complete.", False)


class ScrubTests(unittest.TestCase):
    def test_continuations_of_a_withheld_body_are_dropped(self) -> None:
        lines = [
            "kept",
            "continuation of nothing",
            "2026-01-01 10:00:00 «body",
            "more body",
            "  still body",
            "2026-01-01 10:00:01 next",
            "its continuation",
            "«again",
            "gone",
            "===== banner",
        ]
        self.assertEqual(
            list(MODULE.scrub(lines, {})),
            [
                "kept",
                "continuation of nothing",
                f"2026-01-01 10:00:00 {W}",
                "2026-01-01 10:00:01 next",
                "its continuation",
                W,
                "===== banner",
            ],
        )

    def test_the_record_start(self) -> None:
        self.assertTrue(MODULE.RECORD_START.match("2026-01-02 03:04:05:006 x"))
        self.assertIsNone(MODULE.RECORD_START.match("x 2026-01-02 03:04:05"))
        self.assertIsNone(MODULE.RECORD_START.match("====x"))


class MainTests(unittest.TestCase):
    def run_main(self, data):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "b").mkdir()
            (root / "b" / "a.toml").write_text('[[s]]\n"abc" = { output = "o" }\n')
            (root / "in.log").write_bytes(data)
            argv = ["t", str(root / "in.log"), str(root / "out.log"), str(root / "b")]
            with mock.patch("sys.argv", argv):
                self.assertEqual(MODULE.main(), 0)
            return (root / "out.log").read_bytes()

    def test_bom_crlf_and_bad_bytes(self) -> None:
        data = (
            b"\xef\xbb\xbfAuto-expand: 'abc' \xe2\x86\x92 'o'.\r\n"
            b"2026-01-01 10:00:00 bad \xff\r\nlastX"
        )
        self.assertEqual(
            self.run_main(data),
            "Auto-expand: 'abc' → <bundled>.\n2026-01-01 10:00:00 bad \ufffd\nlastX\n".encode(),
        )

    def test_lf_is_forced_on_a_crlf_platform(self) -> None:
        real = Path.open

        def windows(path, mode="r", *args, **kwargs):
            if mode == "w" and kwargs.get("newline") is None:
                kwargs["newline"] = "\r\n"
            return real(path, mode, *args, **kwargs)

        with mock.patch.object(Path, "open", windows):
            out = self.run_main(b"a\nb\n")
        self.assertEqual(out, b"a\nb\n")

    def test_help(self) -> None:
        out = io.StringIO()
        with mock.patch("sys.argv", ["t", "-h"]), contextlib.redirect_stdout(out):
            with self.assertRaises(SystemExit):
                MODULE.main()
        text = " ".join(out.getvalue().split())
        self.assertIn(f"{MODULE.__doc__.splitlines()[0]} positional", text)
        self.assertIn("source the log to copy target", text)
        self.assertIn("target where the scrubbed copy goes bundled", text)
        self.assertIn("bundled the bundled hotstrings folder options:", text)

    def test_run_as_a_script_it_exits_with_the_status_of_main(self) -> None:
        self.assertEqual(run_script(SCRIPT)[0], 2)


if __name__ == "__main__":
    unittest.main()

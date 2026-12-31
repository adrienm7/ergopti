#!/usr/bin/env python3
# tools/dev/tests/scrub_release_notes_mutation_test.py
"""Mutation-killing tests for scrub-release-notes.py with `gh` faked at subprocess.run."""

from __future__ import annotations

import contextlib
import io
import json
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from script_loading_mutation_test import DEV, ROOT, imports_alone, load_script, rel, run_script

SCRIPT = DEV / "scrub-release-notes.py"
MODULE = load_script(SCRIPT, "scrub_release_notes_m")

LINE = "Claude-Session: https://claude.ai/code/session_01ABC"


class ScrubTests(unittest.TestCase):
    def test_a_first_line_attribution_leaves_nothing_behind(self) -> None:
        self.assertEqual(MODULE.scrub(LINE + "\nnext"), "next")

    def test_only_a_blank_previous_line_is_dropped(self) -> None:
        self.assertEqual(MODULE.scrub("text\n" + LINE), "text")

    def test_only_one_blank_line_goes(self) -> None:
        self.assertEqual(MODULE.scrub("a\n\n\n" + LINE), "a\n")

    def test_it_finds_its_own_imports(self) -> None:
        self.assertEqual(imports_alone(SCRIPT), (0, ""))

    def test_paths_point_into_the_checkout(self) -> None:
        self.assertEqual(MODULE.ROOT, ROOT)
        self.assertIn(str(ROOT / rel("tools.build", "release")), MODULE.sys.path)
        self.assertEqual(MODULE.BACKUP, ROOT / "build" / "release-notes-backup")
        self.assertEqual(MODULE.REPO, "adrienm7/ergopti")


class FakeRun:
    def __init__(self, stdout="", code=0, stderr=""):
        self.calls = []
        self.result = subprocess.CompletedProcess([], code, stdout, stderr)

    def __call__(self, command, **options):
        self.calls.append((command, options))
        return self.result


class GhTests(unittest.TestCase):
    def test_a_call_without_payload_sends_no_input(self) -> None:
        fake = FakeRun(stdout="out")
        with mock.patch.object(MODULE.subprocess, "run", fake):
            self.assertEqual(MODULE.gh("a", "b"), "out")
        self.assertEqual(
            fake.calls,
            [
                (
                    ["gh", "api", "a", "b"],
                    {"input": None, "capture_output": True, "text": True, "check": False},
                )
            ],
        )

    def test_a_payload_is_sent_as_json_on_stdin(self) -> None:
        fake = FakeRun()
        with mock.patch.object(MODULE.subprocess, "run", fake):
            MODULE.gh("x", payload={"body": "b"})
        command, options = fake.calls[0]
        self.assertEqual(command, ["gh", "api", "x", "--input", "-"])
        self.assertEqual(json.loads(options["input"]), {"body": "b"})

    def test_an_empty_payload_is_still_a_payload(self) -> None:
        fake = FakeRun()
        with mock.patch.object(MODULE.subprocess, "run", fake):
            MODULE.gh(payload={})
        self.assertEqual(fake.calls[0][1]["input"], "{}")

    def test_a_failure_stops_with_the_command_and_its_error(self) -> None:
        with mock.patch.object(MODULE.subprocess, "run", FakeRun(code=1, stderr=" boom \n")):
            with self.assertRaises(SystemExit) as caught:
                MODULE.gh("a", "b")
        self.assertEqual(str(caught.exception), "gh api a b failed: boom")


class MainTests(unittest.TestCase):
    PAGES = [
        [{"tag_name": "v1", "id": 11, "body": "keep"}, {"tag_name": "v2", "id": 12, "body": None}],
        [{"tag_name": "v3", "id": 13, "body": "a\n" + LINE}],
        [{"tag_name": "v4", "id": 14, "body": "b\n" + LINE}],
    ]

    def run_main(self, argv):
        calls = []

        def gh(*args, payload=None):
            calls.append((args, payload))
            return json.dumps(self.PAGES)

        with tempfile.TemporaryDirectory() as temporary:
            backup = Path(temporary) / "deep" / "backup"
            out = io.StringIO()
            with (
                mock.patch.object(MODULE, "gh", gh),
                mock.patch.object(MODULE, "BACKUP", backup),
                mock.patch.object(MODULE.sys, "argv", argv),
                contextlib.redirect_stdout(out),
            ):
                self.assertEqual(MODULE.main(), 0)
            saved = {p.name: p.read_text() for p in backup.glob("*")} if backup.exists() else {}
        return calls, out.getvalue(), saved

    def test_a_dry_run_lists_and_edits_nothing(self) -> None:
        calls, out, saved = self.run_main(["tool"])
        self.assertEqual(
            calls, [(("--paginate", "--slurp", "repos/adrienm7/ergopti/releases"), None)]
        )
        size = len("a\n" + LINE)
        self.assertEqual(
            out,
            f"v3: {size} -> 1 characters\nv4: {size} -> 1 characters\n"
            "2 release(s) would be edited (run with --apply).\n",
        )
        self.assertEqual(saved, {})

    def test_the_program_name_is_not_an_option(self) -> None:
        calls, _, saved = self.run_main(["--apply"])
        self.assertEqual(len(calls), 1)
        self.assertEqual(saved, {})

    def test_apply_saves_each_original_then_patches_it(self) -> None:
        calls, out, saved = self.run_main(["tool", "--apply"])
        self.assertEqual(saved, {"v3.md": "a\n" + LINE, "v4.md": "b\n" + LINE})
        self.assertEqual(
            calls[1:],
            [
                (("--method", "PATCH", "repos/adrienm7/ergopti/releases/13"), {"body": "a"}),
                (("--method", "PATCH", "repos/adrienm7/ergopti/releases/14"), {"body": "b"}),
            ],
        )
        self.assertTrue(out.endswith("2 release(s) edited.\n"))

    def test_apply_twice_keeps_an_existing_backup_folder(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            backup = Path(temporary)
            with (
                mock.patch.object(MODULE, "gh", lambda *a, **k: json.dumps(self.PAGES)),
                mock.patch.object(MODULE, "BACKUP", backup),
                mock.patch.object(MODULE.sys, "argv", ["t", "--apply"]),
                contextlib.redirect_stdout(io.StringIO()),
            ):
                self.assertEqual(MODULE.main(), 0)
            self.assertEqual((backup / "v3.md").read_bytes(), ("a\n" + LINE).encode("utf-8"))

    def test_run_as_a_script_it_exits_with_the_status_of_main(self) -> None:
        listing = subprocess.CompletedProcess([], 0, "[[]]", "")
        with mock.patch("subprocess.run", return_value=listing):
            code, out, _ = run_script(SCRIPT)
        self.assertEqual(code, 0)
        self.assertEqual(out, "0 release(s) would be edited (run with --apply).\n")


if __name__ == "__main__":
    unittest.main()

#!/usr/bin/env python3
# tools/dev/tests/field_report_redact_folder_mutation_test.py
"""Folder rewriting, the staged-lines gate and the entry of field-report-redact.py."""

from __future__ import annotations

import contextlib
import io
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from script_loading_mutation_test import DEV, load_script, rel, run_script

SCRIPT = DEV / "field-report/field-report-redact.py"
MODULE = load_script(SCRIPT, "field_report_redact_folder_m")


def ident(**values):
    empty = {key: set() for key in ("homes", "logins", "domains", "hosts", "names")}
    return dict(empty, **{k: set(v) for k, v in values.items()})


PAIRS = MODULE.replacements(ident(logins=["zed"], homes=["/zq"]))


class FolderTests(unittest.TestCase):
    def test_rewrite_withhold_and_verify(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            (folder / "sub").mkdir()
            (folder / "sub" / "a.txt").write_bytes(b"by zed\r\n")
            (folder / "clean.txt").write_bytes(b"ok\n")
            (folder / "sub" / "zed.txt").write_bytes(b"ok")
            (folder / "leak.bin").write_bytes(b"\xff zed")
            (folder / "safe.bin").write_bytes(b"\xff abc zed2")
            (folder / "r.txt").write_bytes(b"zed")
            before = (folder / "clean.txt").stat().st_mtime_ns
            with contextlib.redirect_stderr(io.StringIO()) as err:
                self.assertEqual(MODULE.redact_folder(folder, PAIRS), [])
            self.assertEqual((folder / "sub" / "a.txt").read_bytes(), b"by <user>\r\n")
            self.assertEqual((folder / "clean.txt").stat().st_mtime_ns, before)
            self.assertEqual((folder / "safe.bin").read_bytes(), b"\xff abc zed2")
            self.assertFalse((folder / "leak.bin").exists())
            self.assertFalse((folder / "sub" / "zed.txt").exists())
            self.assertEqual(
                err.getvalue(),
                "[field-report-redact] withheld leak.bin: a binary file naming the user.\n"
                "[field-report-redact] withheld sub/zed.txt: its name holds an identity.\n",
            )

    def test_what_is_left_after_rewriting_is_reported(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            (folder / "a.txt").write_text("x <user>@corp.example")
            (folder / "b.txt").write_text("fine")
            self.assertEqual(
                MODULE.redact_folder(folder, PAIRS), [("a.txt", "<user>@corp.example")]
            )


class DiffTests(unittest.TestCase):
    def test_diff_paths(self) -> None:
        self.assertEqual(MODULE._diff_path("b/a/x y\t"), "a/x y")
        self.assertEqual(MODULE._diff_path("/dev/null"), "/dev/null")
        self.assertEqual(MODULE._diff_path("b/fileX"), "fileX")
        self.assertEqual(MODULE._diff_path('"b/caf\\303\\251"'), "café")
        self.assertEqual(MODULE._diff_path('"'), '"')
        self.assertEqual(MODULE._diff_path('"open'), '"open')
        self.assertEqual(MODULE._diff_path('shut"'), 'shut"')
        self.assertEqual(MODULE._diff_path('""'), "")
        self.assertEqual(MODULE._diff_path('"b/\\377"'), "\ufffd")

    def test_a_home_in_a_pdf_counts_only_as_a_path(self) -> None:
        def ignored(path, placeholder, line):
            start = line.index("/zq")
            match = mock.Mock(end=lambda: start + 3)
            return MODULE._is_pdf_name(path, placeholder, line, match)

        self.assertIs(ignored("a.PDF", "~", "<< /zq 1"), True)
        self.assertIs(ignored("a.pdf", "~", "/zq"), True)
        self.assertIs(ignored("a.pdf", "~", "/zqX"), True)
        self.assertIs(ignored("a.pdf", "~", "/zq/x"), False)
        self.assertIs(ignored("a.pdf", "~", "/zq\\x"), False)
        self.assertIs(ignored("a.pdf", "<user>", "/zq 1"), False)
        self.assertIs(ignored("a.txt", "~", "/zq 1"), False)

    def test_only_added_lines_of_a_file_are_read(self) -> None:
        diff = (
            "+zed before any header\n"
            "--- a/f\n+++ b/f\n@@ -1 +1 @@\n-zed removed\n context zed\n+by zed at /zq/x\n"
            "+++ b/d.pdf\n+/zq 1\n+/zq/real\n"
        ).encode() + b"+\xff\n"
        with mock.patch.object(MODULE.subprocess, "run") as run:
            run.return_value = subprocess.CompletedProcess([], 0, diff)
            found = MODULE.staged_leaks(PAIRS)
        self.assertEqual(found, [("f", "/zq"), ("f", "zed"), ("d.pdf", "/zq")])
        run.assert_called_once_with(
            [
                "git",
                "diff",
                "--cached",
                "-C",
                "--no-color",
                "--unified=0",
                "--no-ext-diff",
                "--text",
            ],
            capture_output=True,
            check=True,
        )


class MainTests(unittest.TestCase):
    IDENTITY = ident(
        logins=["zed", "zed@corp.example", "ACME\\zed"], names=["Zed Quux"], hosts=["box7"]
    )

    def run_main(self, *arguments, staged=()):
        out, err = io.StringIO(), io.StringIO()
        with (
            mock.patch.object(MODULE, "identity", return_value=self.IDENTITY),
            mock.patch.object(MODULE, "staged_leaks", return_value=list(staged)) as gate,
            mock.patch("sys.argv", ["t", *arguments]),
            contextlib.redirect_stderr(err),
            contextlib.redirect_stdout(out),
        ):
            status = MODULE.main()
        return status, err.getvalue(), gate

    def test_the_gate_uses_only_strong_tokens(self) -> None:
        status, err, gate = self.run_main("--staged")
        self.assertEqual((status, err), (0, ""))
        patterns = " ".join(p.pattern for p, _ in gate.call_args.args[0])
        self.assertIn("box7", patterns)
        self.assertIn("corp", patterns)
        self.assertIn("ACME", patterns)
        self.assertNotIn("Quux", patterns)
        self.assertEqual(len(gate.call_args.args[0]), 3)

    def test_the_gate_refuses(self) -> None:
        status, err, _ = self.run_main("--staged", staged=[("f", "box7")])
        self.assertEqual(status, 1)
        self.assertEqual(
            err,
            "[identity-gate] f: adds 'box7', which names this machine or its user.\n"
            f"[identity-gate] Remove or redact it ({rel('tools', 'dev', 'field-report', SCRIPT.name)})"
            " before committing.\n",
        )

    def test_a_folder(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            (Path(temporary) / "a").write_text("Zed Quux on box7")
            self.assertEqual(self.run_main(temporary)[:2], (0, ""))
            self.assertEqual((Path(temporary) / "a").read_text(), "<name> on <host>")
            (Path(temporary) / "b").write_text("<user>@x.example")
            self.assertEqual(
                self.run_main(temporary)[:2],
                (1, "[field-report-redact] b still holds '<user>@x.example'.\n"),
            )
        status, err, _ = self.run_main("/nonexistent-report")
        self.assertEqual(
            (status, err), (2, "[field-report-redact] /nonexistent-report is not a folder.\n")
        )

    def test_one_target_is_required_and_described(self) -> None:
        for arguments in ([], ["x", "--staged"]):
            with self.assertRaises(SystemExit) as caught:
                self.run_main(*arguments)
            self.assertEqual(caught.exception.code, 2)
        code, out, _ = run_script(SCRIPT, "-h")
        text = " ".join(out.split())
        self.assertEqual(code, 0)
        self.assertIn(f"{MODULE.__doc__.splitlines()[0]} positional", text)
        self.assertIn("folder the report folder to redact options:", text)
        self.assertTrue(text.endswith("--staged check the lines the index adds"))


if __name__ == "__main__":
    unittest.main()

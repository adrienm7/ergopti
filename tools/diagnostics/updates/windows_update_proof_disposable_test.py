#!/usr/bin/env python3
# tools/diagnostics/updates/windows_update_proof_disposable_test.py
"""A whole Windows run, on a fresh machine and on one declared disposable.

reg, certutil, the local GitHub and the published application are fakes.
"""

import sys
import contextlib
import io
import json
import runpy
import time
import unittest
from pathlib import Path
from unittest import mock

import windows_update_proof as proof
import windows_update_proof_mutation_test as windows
import windows_update_proof_run_mutation_test as runs

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib" / "_generated"))
from repo_paths import repo_root  # noqa: E402  (generated projection)

# The names older releases shipped, from the manifest of names.
FORMER = json.loads(
    (repo_root(Path(__file__).parent) / "manifest" / "products.json").read_text(encoding="utf-8")
)["products"]["app"]["former"][0]


class Stream(io.StringIO):
    """Keeps what had been printed at each flush, as a CI log would receive it."""

    def __init__(self):
        super().__init__()
        self.sent = []

    def flush(self):
        self.sent.append(self.getvalue())


class Running(runs.Running):
    """Every run of the sibling suite, on a machine that was not declared disposable."""

    def test_a_disposable_machine_forgets_its_earlier_starts_then_runs(self):
        root = runs.folder(self)
        application = root / "built.exe"
        application.write_bytes(b"built")
        deleted = []

        def prepare(work, archives):
            (work / "chosen.json").write_text("[]")

        with (
            mock.patch.object(proof, "registry_keys", return_value=["KEY"]),
            mock.patch.object(proof, "command", side_effect=lambda *a: deleted.append(a)),
            mock.patch.object(proof, "prepare_github", side_effect=prepare),
            mock.patch.object(proof, "trust", return_value=lambda: None),
            mock.patch.object(proof, "serve"),
            mock.patch.object(proof, "stop"),
            mock.patch.object(
                proof, "update", return_value={"timely": True, "crash": None, "verdict": []}
            ),
            mock.patch.object(proof, "judge", return_value=[]),
        ):
            self.assertEqual(proof.run(application, root / "out", True), 0)
        # Before the run, then after the one application it started.
        self.assertEqual(deleted, [("reg", "delete", "KEY", "/f")] * 2)

    def test_each_line_of_the_report_is_sent_as_it_is_printed(self):
        root = runs.folder(self)
        application = root / "built.exe"
        application.write_bytes(b"built")

        def prepare(work, archives):
            entries = [{"tag": tag, "archive": "A.exe"} for tag in ("bad", "good")]
            (work / "chosen.json").write_text(json.dumps(entries))

        def update(archive, offered, home, hurried):
            (home / "profile").mkdir(parents=True)
            (home / "profile/x.log").write_text("the last line\n")
            return {"timely": True, "crash": None, "verdict": ["why"] if home.name == "bad" else []}

        output = Stream()
        with (
            mock.patch.object(proof, "registry_keys", return_value=[]),
            mock.patch.object(proof, "prepare_github", side_effect=prepare),
            mock.patch.object(proof, "trust", return_value=lambda: None),
            mock.patch.object(proof, "serve"),
            mock.patch.object(proof, "update", side_effect=update),
            mock.patch.object(proof, "stop"),
            mock.patch.object(proof, "judge", side_effect=lambda o: o["verdict"]),
            contextlib.redirect_stdout(output),
        ):
            self.assertEqual(proof.run(application, root / "out", False), 1)
        for line in (
            "bad (A.exe)",
            '  {"timely": true, "crash": null, "verdict": ["why"]}',
            "  FAIL why",
            "the last line",
            "  ok   updated and restarted",
        ):
            with self.subTest(line):
                self.assertTrue(any(sent.endswith(line + "\n") for sent in output.sent))


class Clicked(unittest.TestCase):
    def test_the_window_and_the_click_are_reported_as_they_happen(self):
        output = Stream()
        with (
            mock.patch.object(proof, "running", return_value={7: Path("a")}),
            mock.patch.object(time, "sleep"),
            contextlib.redirect_stdout(output),
        ):
            self.assertTrue(proof.accept_update(windows.Window(), Path("f"), 60, 5))
        for line in ("  window « label 4 »", "  click « label 40 »"):
            self.assertTrue(any(sent.endswith(line + "\n") for sent in output.sent), line)


class Report(Running):
    def test_the_log_of_a_refusal_is_the_profile_s_alone(self):
        root = runs.folder(self)
        application = root / "built.exe"
        application.write_bytes(b"built")

        def prepare(work, archives):
            (work / "chosen.json").write_text('[{"tag": "v1", "archive": "A.exe"}]')

        def update(archive, offered, home, hurried):
            (home / "profile").mkdir(parents=True)
            (home / "profile/x.log").write_text("the profile's line\n")
            (home / "application").mkdir()
            (home / "application/other.log").write_text("a line beside the program\n")
            return {"timely": True, "crash": None, "verdict": ["why"]}

        output = io.StringIO()
        with (
            mock.patch.object(proof, "registry_keys", return_value=[]),
            mock.patch.object(proof, "prepare_github", side_effect=prepare),
            mock.patch.object(proof, "trust", return_value=lambda: None),
            mock.patch.object(proof, "serve"),
            mock.patch.object(proof, "update", side_effect=update),
            mock.patch.object(proof, "stop"),
            mock.patch.object(proof, "judge", side_effect=lambda o: o["verdict"]),
            contextlib.redirect_stdout(output),
        ):
            self.assertEqual(proof.run(application, root / "out", False), 1)
        self.assertIn("the profile's line", output.getvalue())
        self.assertNotIn("a line beside the program", output.getvalue())

    def test_the_usage_names_the_missing_step_and_what_disposable_deletes(self):
        for argv, expected in (([], "step"), (["run", "--help"], "thrown away")):
            output = io.StringIO()
            with (
                mock.patch("sys.argv", ["x", *argv]),
                contextlib.redirect_stderr(output),
                contextlib.redirect_stdout(output),
                self.assertRaises(SystemExit),
            ):
                proof.main()
            self.assertIn(expected, output.getvalue())


class Former(unittest.TestCase):
    def test_both_published_names_are_windows_programs(self):
        self.assertEqual(proof.FORMER_EXE, f"{FORMER['file_stem']}.exe")
        self.assertEqual(proof.ARCHIVES, (proof.CURRENT_EXE, f"{FORMER['file_stem']}.exe"))


class Unasked(runs.Updating):
    """The sibling suite's updates, and one whose window never opens."""

    def test_nothing_is_awaited_after_a_window_that_did_not_open(self):
        observed, state = self.simulate(opens=False)
        self.assertEqual(state.waits, [180, 180])
        self.assertFalse(observed["replaced"])


class Script(unittest.TestCase):
    def test_the_script_runs_its_command_line(self):
        output = io.StringIO()
        with (
            mock.patch("sys.argv", ["x", "--help"]),
            contextlib.redirect_stdout(output),
            self.assertRaises(SystemExit) as ended,
        ):
            runpy.run_path(proof.__file__, run_name="__main__")
        self.assertEqual(ended.exception.code, 0)
        self.assertIn("Update published Windows applications", output.getvalue())


if __name__ == "__main__":
    unittest.main()

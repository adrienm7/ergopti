#!/usr/bin/env python3
# tools/diagnostics/macos/number-row/tests/generate_number_row_source_composition_mutation_test.py
"""Check what generate_number_row_source_composition.py admits, writes and restores.

Git, the digests of the pinned sources and the pinned receiver are fakes: the
real pins name reviewed images, so controlled images stand in for them here.
"""

import contextlib
import hashlib
import io
import json
import os
import runpy
import sys
import tempfile
import unittest
from pathlib import Path
from types import ModuleType, SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import generate_number_row_source_composition as subject

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))

from repo_paths import rel

POSITIVE_NAME = "keyboard_geometry_xctest_receipt"
DIAGNOSTICS = rel("tools", "diagnostics")
CORE = f"{DIAGNOSTICS}/macos/number-row/number_row_native_causal.py"
PINS = {
    CORE: "e398701fb2867f20773ad7183f11dd991b845e4a8d9fc9ed44da06695f90d1ab",
    f"{DIAGNOSTICS}/macos/number-row/{POSITIVE_NAME}.py": "9cef4f9256f3604ac07d710d77c95424718012f23c6a8b472f9e5936253ac094",
    f"{DIAGNOSTICS}/macos/number-row/tests/test_number_row_native_causal.py": "d774dae9973d8b069fa919097e8593e3b6e1e82a625ac142e20a9a35db90452d",
    f"{DIAGNOSTICS}/macos/xctest/tis_evidence_transport.cjs": "f62344840267ab207370df974cc344fce83cbe3b758f2a25c986837a41d04269",
}
HEAD = "a" * 40
RECEIVER = b"""import keyboard_geometry_xctest_receipt as positive

def create_composition(repo, head, recipe, approval, digest):
    return {"b": [str(repo), head, str(recipe), str(approval), digest], "a": positive.MARK,
            "files": [__file__, positive.__file__]}
"""


class Generating(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name).resolve()
        self.repo = self.root / "repo"
        self.output = self.root / "composition.json"
        self.images = {path: f"# {path}\n".encode() for path in PINS}
        self.images[CORE] = RECEIVER
        self.images[f"{DIAGNOSTICS}/macos/number-row/{POSITIVE_NAME}.py"] = b"MARK = 'admitted'\n"
        for path, data in self.images.items():
            (self.repo / path).parent.mkdir(parents=True, exist_ok=True)
            (self.repo / path).write_bytes(data)
        self.committed = dict(self.images)
        self.head = HEAD
        previous = os.getcwd()
        os.chdir(self.repo)
        self.addCleanup(os.chdir, previous)

    def run_main(self, **changes):
        options = {
            "recipe": "recipe.json",
            "approval": "approval.json",
            "receiver": CORE,
            "output": str(self.output),
            "head": HEAD,
            "approval-sha256": "d" * 64,
            **changes,
        }
        argv = ["x"] + [w for k, v in options.items() if v is not None for w in (f"--{k}", v)]
        pinned = {data: PINS[path] for path, data in self.images.items()}
        real = hashlib.sha256

        def sha256(data):
            if data in pinned:
                return SimpleNamespace(hexdigest=lambda: pinned[data])
            return real(data)

        def git(command, **options):
            if command[1] == "rev-parse":
                self.assertEqual(command, ["git", "rev-parse", "HEAD"])
                return self.head + "\n"
            self.assertEqual(command[:2], ["git", "show"])
            commit, path = command[2].split(":")
            self.assertEqual(commit, HEAD)
            return self.committed[path]

        output = io.StringIO()
        with (
            mock.patch.object(subject, "hashlib", SimpleNamespace(sha256=sha256)),
            mock.patch.object(subject.subprocess, "check_output", side_effect=git),
            mock.patch.object(sys, "argv", argv),
            contextlib.redirect_stdout(output),
            contextlib.redirect_stderr(io.StringIO()),
        ):
            subject.main()
        return output.getvalue()

    def refused(self, message, **changes):
        with self.assertRaises(ValueError) as caught:
            self.run_main(**changes)
        self.assertEqual(str(caught.exception), message)

    def test_the_admitted_receiver_writes_a_sorted_composition_and_its_digest(self):
        before = sys.modules.get(POSITIVE_NAME)
        report = json.loads(self.run_main())
        data = self.output.read_bytes()
        self.assertEqual(
            report,
            {
                "composition_sha256": hashlib.sha256(data).hexdigest(),
                "actual_commit": HEAD,
                "native_execution": "UNRUN",
            },
        )
        composition = {
            "a": "admitted",
            "b": [str(self.repo), HEAD, "recipe.json", "approval.json", "d" * 64],
            "files": [
                str(self.repo / CORE),
                str(self.repo / f"{DIAGNOSTICS}/macos/number-row/{POSITIVE_NAME}.py"),
            ],
        }
        self.assertEqual(data.decode(), json.dumps(composition, indent=2, sort_keys=True) + "\n")
        self.assertIs(sys.modules.get(POSITIVE_NAME), before)

    def test_a_previously_loaded_positive_module_is_restored(self):
        previous = ModuleType(POSITIVE_NAME)
        with mock.patch.dict(sys.modules, {POSITIVE_NAME: previous}):
            self.run_main()
            self.assertIs(sys.modules[POSITIVE_NAME], previous)

    def test_an_absent_positive_module_stays_absent_even_when_the_receiver_fails(self):
        self.images[CORE] = self.committed[CORE] = b"raise RuntimeError('broken')\n"
        (self.repo / CORE).write_bytes(self.images[CORE])
        with mock.patch.dict(sys.modules):
            sys.modules.pop(POSITIVE_NAME, None)
            with self.assertRaises(RuntimeError):
                self.run_main()
            self.assertNotIn(POSITIVE_NAME, sys.modules)

    def test_only_the_dedicated_receiver_path_is_accepted(self):
        self.refused("exact dedicated receiver path required", receiver="other.py")

    def test_another_commit_is_refused(self):
        self.head = "b" * 40
        self.refused("actual source commit refused")

    def test_each_pinned_source_must_be_the_reviewed_committed_regular_file(self):
        message = "reviewed composition control source drift refused"
        for path in PINS:
            with self.subTest(path=path):
                original = (self.repo / path).read_bytes()
                (self.repo / path).write_bytes(original + b" ")
                self.committed[path] = original + b" "
                self.refused(message)
                (self.repo / path).write_bytes(original)
                self.committed[path] = original + b" "
                self.refused(message)
                self.committed[path] = original
                (self.repo / path).unlink()
                (self.root / "elsewhere").write_bytes(original)
                (self.repo / path).symlink_to(self.root / "elsewhere")
                self.refused(message)
                (self.repo / path).unlink()
                (self.repo / path).write_bytes(original)
        self.assertFalse(self.output.exists())

    def test_the_output_must_be_new_outside_the_repository_in_an_existing_folder(self):
        outside = "new outside composition output required"
        self.output.write_text("old")
        self.refused(outside)
        self.assertEqual(self.output.read_text(), "old")
        self.refused(outside, output=str(self.repo / "inside.json"))
        (self.root / "dangling").symlink_to(self.root / "nowhere")
        self.refused(outside, output=str(self.root / "dangling"))
        self.refused("existing owned output parent required", output=str(self.root / "no/x.json"))

    def test_every_option_is_required(self):
        for name in ("recipe", "approval", "receiver", "output", "head", "approval-sha256"):
            with self.subTest(name), self.assertRaises(SystemExit) as caught:
                self.run_main(**{name: None})
            self.assertEqual(caught.exception.code, 2)

    def test_the_script_entry_point_runs_main(self):
        with (
            mock.patch.object(sys, "argv", ["x"]),
            contextlib.redirect_stderr(io.StringIO()),
            self.assertRaises(SystemExit) as caught,
        ):
            runpy.run_path(subject.__file__, run_name="__main__")
        self.assertEqual(caught.exception.code, 2)


if __name__ == "__main__":
    unittest.main()

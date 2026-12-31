#!/usr/bin/env python3
# tools/diagnostics/macos/number-row/tests/number_row_source_gate_git_mutation_test.py
"""Run the number-row preparer and composition generator over a real Git repository.

Only the digests of the pinned images are controlled: the real pins name
reviewed sources, so small images stand in for them. Swift is never executed.
"""

import contextlib
import hashlib
import io
import json
import os
import runpy
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))

from repo_paths import rel  # noqa: E402  (the generated projection)

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
PREPARER = str(Path(__file__).parents[1] / "prepare_number_row_native_causal.py")
GENERATOR = str(Path(__file__).parents[1] / "generate_number_row_source_composition.py")
DIAGNOSTICS = rel("tools", "diagnostics")
FIXTURES = f"{DIAGNOSTICS}/fixtures/number-row-native-causal"
RECIPE = f"{FIXTURES}/projection-manifest.original-c15.json.raw"
RECEIVER = f"{DIAGNOSTICS}/macos/number-row/number_row_native_causal.py"
POSITIVE = f"{DIAGNOSTICS}/macos/number-row/keyboard_geometry_xctest_receipt.py"
TRANSPORT = f"{DIAGNOSTICS}/macos/xctest/tis_evidence_transport.cjs"
PINS = {
    RECIPE: "958beba3ccee7309ec6158b0ba25905d78b10b4d10e5d323c38f4a6e9ab3fb63",
    RECEIVER: "d5deb27c398fd1cf7b207a4d32ac9deb7d1e09266caedae7471f27093180fbd1",
    POSITIVE: "9cef4f9256f3604ac07d710d77c95424718012f23c6a8b472f9e5936253ac094",
    TRANSPORT: "3a42ce490161c63efcabd75154bceec8c2c1f26ec7900a66692b41ab0c8d2fc8",
    f"{DIAGNOSTICS}/macos/number-row/tests/test_number_row_native_causal.py": "845ae0b7e095dc99493e2e5e7f83412e9e71235aac1b23a17ff1a396211b727a",
    f"{FIXTURES}/fixture-manifest.json.raw": "37f29867dfe6a92b26f9b79c6e94dd8bd44c335424488477cd2d9c15edde4c61",
}
NEEDLE = b"Data(bytes: currentBytes, count: CFDataGetLength(currentData)) == originalBytes"
PRODUCER = "pkg/deep/nested/Producer.swift"
MODULE = b"""import builtins

def materialize_composed_projection(*arguments):
    builtins._gate_names.append(__name__)

def create_composition(*arguments):
    return {"name": __name__}
"""


def git(*arguments):
    identity = ("-c", "user.name=fixture", "-c", "user.email=fixture@invalid")
    return subprocess.check_output(["git", *identity, *arguments], text=True).strip()


class Repository(unittest.TestCase):
    """A committed repository holding every pinned image and 99 package inputs."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name).resolve()
        self.repo = self.root / "repo"
        self.repo.mkdir()
        previous = os.getcwd()
        os.chdir(self.repo)
        self.addCleanup(os.chdir, previous)
        environment = mock.patch.dict(os.environ)
        environment.start()
        self.addCleanup(environment.stop)
        for name in [name for name in os.environ if name.startswith("GIT_")]:
            del os.environ[name]
        self.images = {path: f"# {path}\n".encode() for path in PINS}
        self.images[RECEIVER] = MODULE
        sources = {f"pkg/File{i}.swift": f"file {i}\n".encode() for i in range(98)}
        sources[PRODUCER] = b"if " + NEEDLE + b" {}"
        git("init", "-q")
        self.write(sources)
        git("add", "-A")
        rows = [
            {
                "path": path,
                "git_blob": git("hash-object", path),
                "sha256": hashlib.sha256(data).hexdigest(),
            }
            for path, data in sources.items()
        ]
        recipe = {
            "original_head": "c" * 40,
            "permitted_omission": {"path": PRODUCER},
            "paths": rows,
        }
        self.images[RECIPE] = json.dumps(recipe).encode()
        self.write(self.images)
        git("add", "-A")
        git("commit", "-q", "-m", "fixture")
        self.head = git("rev-parse", "HEAD")

    def write(self, files):
        for path, data in files.items():
            (self.repo / path).parent.mkdir(parents=True, exist_ok=True)
            (self.repo / path).write_bytes(data)

    @contextlib.contextmanager
    def pinned(self, argv, pins=PINS):
        digests = {data: pins[path] for path, data in self.images.items()}
        real = hashlib.sha256

        def sha256(data=b""):
            if data in digests:
                return SimpleNamespace(hexdigest=lambda: digests[data])
            return real(data)

        with (
            mock.patch.object(hashlib, "sha256", sha256),
            mock.patch.object(sys, "argv", ["script", *argv]),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            yield

    def composition_arguments(self):
        return [
            "--composition", self.head, RECIPE, "projection", "evidence", RECEIVER,
            PINS[RECEIVER], "composition", "d" * 64, "approval", "e" * 64,
        ]  # fmt: skip


class Preparer(Repository):
    def prepare(self, argv, **options):
        with self.pinned(argv, **options), self.assertRaises(SystemExit) as caught:
            runpy.run_path(PREPARER, run_name="__main__")
        return caught.exception.code

    def test_the_projection_reads_real_commits_and_blobs(self):
        projection, evidence = self.root / "projection", self.root / "evidence"
        projection.mkdir()
        evidence.mkdir()
        argv = [self.head, RECIPE, str(projection), str(evidence), RECEIVER]
        with self.pinned(argv):
            runpy.run_path(PREPARER, run_name="__main__")
        self.assertEqual((projection / PRODUCER).read_bytes(), b"if true {}")

    def test_the_composition_form_names_the_reviewed_module(self):
        import builtins

        builtins._gate_names = []
        self.addCleanup(vars(builtins).pop, "_gate_names", None)
        self.assertEqual(self.prepare(self.composition_arguments()), 0)
        self.assertEqual(builtins._gate_names, ["reviewed_number_row_composition"])

    def test_a_committed_control_with_another_digest_is_still_refused(self):
        other = {**PINS, TRANSPORT: "0" * 64}
        self.assertEqual(
            self.prepare(self.composition_arguments(), pins=other),
            "reviewed composition control source drift refused",
        )


class Generator(Repository):
    def test_the_composition_is_generated_under_the_reviewed_module_name(self):
        output = self.root / "composition.json"
        argv = [
            "--recipe", "recipe.json", "--approval", "approval.json", "--receiver", RECEIVER,
            "--output", str(output), "--head", self.head, "--approval-sha256", "d" * 64,
        ]  # fmt: skip
        with self.pinned(argv):
            runpy.run_path(GENERATOR, run_name="__main__")
        self.assertEqual(
            json.loads(output.read_text()), {"name": "reviewed_number_row_composition"}
        )


if __name__ == "__main__":
    unittest.main()

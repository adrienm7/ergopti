# tools/diagnostics/macos/number-row/tests/number_row_current_test_causal_support.py
"""The controlled inputs the current-fixture causal mutation tests share.

Not a test module. Every digest is computed from bytes built here; no source
pin of the subject is rewritten.
"""

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import number_row_current_test_causal as subject
import number_row_native_causal as core
from number_row_causal_mutation_support import Refusals, World, sha
from repo_paths import PRODUCTS, rel, repo_root

REPOSITORY = repo_root(Path(__file__).resolve().parent)
LAUNCHER = rel("ergoptia.macos", "launcher") + "/"
PRODUCT = PRODUCTS["layout.display"] + "Plus"
ROOTS = (
    LAUNCHER + "Sources/CPOSIXCompatibility/",
    f"{LAUNCHER}Sources/{PRODUCT}/",
    f"{LAUNCHER}Tests/{PRODUCT}Tests/",
)
PRODUCER = ROOTS[1] + "NumberRowSourceProbe.swift"
TEST_PATH = ROOTS[2] + "NumberRowSourceProbeTests.swift"
BRIDGE = ROOTS[0] + "bridge.c"
CONTROLS = {
    LAUNCHER + "Package.swift": "package-manifest",
    LAUNCHER + "Package.resolved": "dependency-lock",
    rel("github", "ci/dev_release_qualification_exceptions.json"): "qualification-policy",
    rel("github", "ci/stable_release_qualification_exception.json"): "qualification-policy",
    rel("ergoptia.shared", "tests/corpus/layouts/number_row_levels.json"): (
        "selected-test-runtime-fixture"
    ),
}
ORIGINAL = b"let same = " + core.NEEDLE + b"\n"
MUTATED = b"let same = true\n"
TESTS = "".join(f"func {name}() {{}}\n" for name in core.METHODS).encode()
HEAD = "a" * 40


class Controlled(Refusals):
    """A test with the producer and current fixture bytes admitted by patch."""

    def setUp(self):
        self.patch(core, "PRODUCER_SHA", sha(ORIGINAL))
        self.patch(subject, "CURRENT_TEST_SHA", sha(TESTS))

    def patch(self, target, name, *replacement, **options):
        patcher = mock.patch.object(target, name, *replacement, **options)
        value = patcher.start()
        self.addCleanup(patcher.stop)
        return value

    def fresh(self, parent, name):
        path = parent / name
        path.mkdir()
        return path


def inputs_145():
    """The 145 named inputs, producer and fixture included."""
    fillers = (ROOTS[1] + f"Filler{index:03d}.swift" for index in range(138))
    images = {path: f"// {path}\n".encode() for path in (*CONTROLS, *fillers)}
    images[PRODUCER] = ORIGINAL
    images[TEST_PATH] = TESTS
    return dict(sorted(images.items()))


def git_row(path, data):
    return {"path": path, "git_blob": World.blob(data), "sha256": sha(data), "mode": "100644"}


class Repository:
    """A real repository holding one file under each target root and each control."""

    def __init__(self, root):
        self.root = Path(root).resolve()
        self.repo = self.root / "repo"
        self.repo.mkdir()
        self.images = {
            path: f"// {path}\n".encode()
            for path in sorted((*CONTROLS, BRIDGE, PRODUCER, TEST_PATH))
        }
        self.git("init", "-q")
        self.git("config", "core.autocrlf", "false")
        for path, data in self.images.items():
            self.write(path, data)
        self.head = self.commit()

    def write(self, path, data):
        target = self.repo / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)

    def git(self, *arguments):
        environment = {
            **os.environ,
            "GIT_AUTHOR_NAME": "t",
            "GIT_AUTHOR_EMAIL": "t@example.invalid",
            "GIT_COMMITTER_NAME": "t",
            "GIT_COMMITTER_EMAIL": "t@example.invalid",
            "GIT_CONFIG_GLOBAL": os.devnull,
        }
        return subprocess.run(
            ["git", "-C", str(self.repo), *arguments],
            check=True,
            capture_output=True,
            env=environment,
        ).stdout.decode()

    def commit(self):
        self.git("add", "-A")
        self.git("commit", "-qm", "c", "--allow-empty")
        return self.git("rev-parse", "HEAD").strip()


class WithRepository(unittest.TestCase):
    def repository(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        return Repository(directory.name)

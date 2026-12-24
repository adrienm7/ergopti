# tools/diagnostics/number_row_causal_mutation_support.py
"""The controlled repository and assertions the NumberRow causal mutation tests share.

Not a test module. Git runs for real in a temporary repository whose images are
pinned by patched digests.
"""

import hashlib
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lib" / "_generated"))

import number_row_native_causal as core
from repo_paths import PRODUCTS, rel

FIXTURES = Path(__file__).resolve().parent / "fixtures/number-row-native-causal"
TESTS_SOURCE = (FIXTURES / "NumberRowSourceProbeTests.original.swift.raw").read_bytes()
ORIGINAL = (FIXTURES / "NumberRowSourceProbe.original.swift.raw").read_bytes()
CHANGED = (FIXTURES / "NumberRowSourceProbe.counterfactual.swift.raw").read_bytes()
TARGET = "testActualFrozenProbeRefusesChangedFinalBytesOnSamePrivateDataObject"
NEEDLE = b"Data(bytes: currentBytes, count: CFDataGetLength(currentData)) == originalBytes"
CLASS = "NumberRowSourceProbeTests"
SEVEN = sorted(core.METHODS[:6] + (TARGET,))
LAUNCHER = rel("ergoptia.macos", "launcher") + "/"
XCTEST = PRODUCTS["layout.display"] + "PlusTests"
SOURCES = f"{LAUNCHER}Sources/{PRODUCTS['layout.display']}Plus/"
TESTS = f"{LAUNCHER}Tests/{XCTEST}/"
PRODUCER = SOURCES + "NumberRowSourceProbe.swift"
TEST_PATH = TESTS + "NumberRowSourceProbeTests.swift"
AUXILIARY = TESTS + "ManagedHTTPWireTests.swift"
REMAP = (SOURCES + "RemapLeaseWorker.swift", TESTS + "RemapLeaseWorkerTests.swift")


def sha(data):
    return hashlib.sha256(data).hexdigest()


class Refusals(unittest.TestCase):
    def refused(self, message, function, *arguments, **options):
        with self.assertRaises(ValueError) as caught:
            function(*arguments, **options)
        self.assertEqual(str(caught.exception), message)

    def folder(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        return Path(directory.name).resolve()


def controlled_tests():
    return "".join(f"func {name}() {{}}\n" for name in core.METHODS).encode()


class World:
    """Ninety-nine inputs, a historical commit and a published auxiliary change."""

    FILLERS = tuple(f"{SOURCES}Filler{i:02d}.swift" for i in range(99 - 5 - 4 - 2))
    CONTROL = (LAUNCHER + "Package.swift", LAUNCHER + "Package.resolved")

    def __init__(self, root, network=(), extra=()):
        self.root = Path(root).resolve()
        self.repo = self.root / "repo"
        self.repo.mkdir()
        self.network = tuple(network) or tuple(f"{SOURCES}Network{i}.swift" for i in range(4))
        paths = (
            PRODUCER,
            TEST_PATH,
            AUXILIARY,
            *REMAP,
            *self.network,
            *self.CONTROL,
            *self.FILLERS,
        )
        assert len(paths) == 99
        self.old = {path: f"// {path}\n".encode() for path in paths}
        self.old[PRODUCER] = b"let same = " + NEEDLE + b"\n"
        self.old[TEST_PATH] = controlled_tests()
        for path, data in self.old.items():
            self.write(path, data)
        self.git("init", "-q")
        self.original_head = self.commit()
        self.new = {p: f"// changed {p}\n".encode() for p in (AUXILIARY, *REMAP, *self.network)}
        for path, data in {**self.new, **dict(extra)}.items():
            self.write(path, data)
        self.published = self.commit()
        self.head = self.published
        self.recipe = {
            "original_head": self.original_head,
            "permitted_omission": {"path": PRODUCER},
            "original_test_source_unchanged": TEST_PATH,
            "paths": [self.row(path, self.old[path]) for path in paths],
        }
        self.recipe_path = self.put("recipe.json", self.recipe)

    @staticmethod
    def blob(data):
        return hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()

    def row(self, path, data):
        return {"path": path, "git_blob": self.blob(data), "sha256": sha(data)}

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

    def put(self, name, value):
        path = self.root / name
        path.write_bytes(json.dumps(value).encode())
        return path

    def record(self, path, **changes):
        data = self.new[path]
        return {
            "schema": 1,
            "role": "independently-reviewed-committed-source-input",
            "path": path,
            "original_git_blob": self.blob(self.old[path]),
            "original_sha256": sha(self.old[path]),
            "published_source_commit": self.published,
            "git_blob": self.blob(data),
            "sha256": sha(data),
            "source_review_sha256": "9" * 64,
            **changes,
        }

    def envelope(self, paths):
        return {
            "schema": 1,
            "role": "independently-reviewed-committed-source-inputs",
            "approvals": [self.record(path) for path in paths],
        }

    def patches(self):
        return mock.patch.multiple(
            core,
            MANIFEST_SHA=sha(self.recipe_path.read_bytes()),
            PRODUCER_SHA=sha(self.old[PRODUCER]),
            TEST_SHA=sha(self.old[TEST_PATH]),
        )

    def fresh(self, name):
        path = self.root / name
        path.mkdir()
        return path


class WithWorld(Refusals):
    def setUp(self):
        self.world = World(self.folder())
        patch = self.world.patches()
        patch.start()
        self.addCleanup(patch.stop)

    def approval(self, value):
        path = self.world.put(f"approval-{len(os.listdir(self.world.root))}.json", value)
        return path, sha(path.read_bytes())

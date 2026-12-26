# tools/build/remap-runtime/artifact/tests/remap_runtime_artifact_mutation_support.py
"""Shared fixtures of the mutation tests: edges of the unsigned snapshot custody: every refusal code, limit and recheck."""

import importlib.util
import os
from pathlib import Path
import sys
import tempfile
import time
import unittest
from unittest.mock import patch


sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))


from repo_paths import PRODUCTS, repo_root  # noqa: E402


REPOSITORY = repo_root(Path(__file__).resolve().parent)


SLUG = PRODUCTS["app.slug"]


APP = PRODUCTS["app.file_stem"]


# First folder of the upstream tree, not of this repository.
SRC = "src"


SPEC = importlib.util.spec_from_file_location(
    "remap_runtime_artifact_mutation_subject",
    Path(__file__).resolve().parents[1] / "remap_runtime_artifact.py",
)


SUBJECT = importlib.util.module_from_spec(SPEC)


sys.modules[SPEC.name] = SUBJECT


SPEC.loader.exec_module(SUBJECT)


SOURCES = {
    "core": ((SRC + "/apps/CoreService/build/Release/") + APP + "-Remap-Core.app"),
    "console": ((SRC + "/apps/ConsoleUserServer/build/Release/") + APP + "-Remap-Console.app"),
    "cli": ((SRC + "/bin/cli/build/Release/") + SLUG + "_remap_cli"),
}


PRIMARY = {
    "core": ("Contents/MacOS/" + APP + "-Remap-Core"),
    "console": ("Contents/MacOS/" + APP + "-Remap-Console"),
    "cli": ".",
}


ROOT_NAME = ".unsigned-runtime-preparation"


def write(path, data, mode):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    path.chmod(mode)


class Base(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.owner = Path(temporary.name).resolve()
        self.owner.chmod(0o700)
        self.stage = self.owner / "stage"
        for target in ("core", "console"):
            product = self.stage / SOURCES[target]
            write(product / PRIMARY[target], target.encode() + b" image\n", 0o755)
            write(product / "Contents/Info.plist", b"plist\n", 0o644)
        write(self.stage / SOURCES["cli"], b"cli image\n", 0o755)
        for path in self.stage.rglob("*"):
            if path.is_dir():
                path.chmod(0o755)
        self.stage.chmod(0o755)
        self.deadline = time.monotonic() + 120
        self.core = self.stage / SOURCES["core"]

    def capture(self, target="core", **kwargs):
        return SUBJECT.capture_shipping(target, self.stage, self.deadline, **kwargs)

    def snapshots(self):
        return tuple(self.capture(target) for target in ("core", "console", "cli"))

    def stamp(self):
        return SUBJECT.capture_owner(self.owner, self.deadline)

    def prepare(self, snapshots=None):
        return SUBJECT.prepare_unsigned(
            self.stamp(), snapshots or self.snapshots(), self.deadline, SUBJECT._OneUse()
        )

    def refused(self, code, operation):
        with self.assertRaises(SUBJECT.ArtifactRefusal) as caught:
            operation()
        self.assertEqual((caught.exception.code, str(caught.exception)), (code, code))
        return caught.exception


class PrepareFixture(Base):
    def root(self):
        return self.owner / ROOT_NAME

    def live(self, operation):
        guard = SUBJECT._OneUse()
        with SUBJECT._unsigned_handoff_scope(
            self.stamp(), self.snapshots(), self.deadline, guard
        ) as live:
            return operation(live, guard)

    def fail_close_of(self, predicate):
        actual_open, actual_close = os.open, os.close
        chosen = set()

        def record(path, flags, *rest, **kwargs):
            descriptor = actual_open(path, flags, *rest, **kwargs)
            chosen.discard(descriptor)
            if predicate(str(path), flags):
                chosen.add(descriptor)
            return descriptor

        def close(descriptor):
            actual_close(descriptor)
            if descriptor in chosen:
                chosen.discard(descriptor)
                raise OSError("unacknowledged")

        with patch.object(SUBJECT.os, "open", side_effect=record):
            with patch.object(SUBJECT.os, "close", side_effect=close):
                self.refused("consumer_failed", self.prepare)

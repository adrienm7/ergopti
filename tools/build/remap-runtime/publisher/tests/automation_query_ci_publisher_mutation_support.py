"""Fakes and fixtures shared by the mutation tests of automation_query_ci_publisher."""

import contextlib
import hashlib
import importlib.util
import io
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tests"))
from mutation_support import BUILD, DIAGNOSTICS, FORMER_STEM, HERE, rel

TOOL = HERE / "remap-runtime/publisher/automation_query_ci_publisher.py"


SPEC = importlib.util.spec_from_file_location("publisher_mutation", TOOL)


P = importlib.util.module_from_spec(SPEC)


SPEC.loader.exec_module(P)


SHA = "b" * 40


LAUNCHER = f"{rel('ergoptia.macos')}/launcher/"


OBSERVER = f"{DIAGNOSTICS}/program_actions/run_signed_query_probe.py"


SELF = f"{BUILD}/remap-runtime/publisher/automation_query_ci_publisher.py"


BUILDER = f"{BUILD}/macos/build_macos_app.sh"


NATIVE = [
    "Package.swift",
    "Package.resolved",
    "Sources/Main.swift",
    "Sources/Owned.c",
    "Sources/Owned.h",
]


CENSUS = "native_input_census_mismatch"


def sha(data):
    return hashlib.sha256(data).hexdigest()


class Base(unittest.TestCase):
    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.tmp = Path(owner.name).resolve()
        self.root = self.tmp / "root"
        self.paths = [LAUNCHER + name for name in NATIVE] + [OBSERVER, "other/data.txt"]
        self.tracked = {}
        for name in self.paths[:-2] + ["other/data.txt", SELF, BUILDER]:
            self.put(name, ("content of " + name).encode())
        self.put(OBSERVER, f"def source_paths(root, sha):\n    return {self.paths!r}\n".encode())
        self.head = SHA
        self.gits = []
        self.env = {
            "GITHUB_SHA": SHA,
            "GITHUB_RUN_ID": "77",
            "GITHUB_RUN_ATTEMPT": "1",
            "GITHUB_ACTIONS": "true",
        }
        patcher = mock.patch.dict(os.environ, self.env)
        patcher.start()
        self.addCleanup(patcher.stop)
        patcher = mock.patch.object(P, "git", self.git)
        patcher.start()
        self.addCleanup(patcher.stop)

    def put(self, name, data):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        self.tracked[name] = data

    def git(self, root, *arguments):
        self.gits.append(arguments)
        if arguments == ("rev-parse", "HEAD"):
            return (self.head + "\n").encode()
        verb, spec = arguments
        revision, name = spec.split(":", 1)
        assert (verb, revision) == ("show", SHA)
        return self.tracked[name]

    def refused(self, reason, call, *arguments, **options):
        with self.assertRaises(P.Refused) as caught:
            call(*arguments, **options)
        self.assertEqual(str(caught.exception), reason)


class Product(Base):
    def setUp(self):
        super().setUp()
        self.directory = self.tmp / "private"
        self.swift = self.tmp / "swift"
        self.swift.write_bytes(b"compiler")
        self.architectures = b"x86_64 arm64\n"
        self.outputs, self.runs, self.after = [], [], None
        self.bin_path = None
        for target, value in (("platform", "darwin"), ("version_info", (3, 13, 0))):
            patcher = mock.patch.object(P.sys, target, value)
            patcher.start()
            self.addCleanup(patcher.stop)

        def check_output(argv, **options):
            self.outputs.append((argv, options))
            if argv[0] == "/usr/bin/xcrun":
                return f"{self.swift}\n".encode()
            return self.architectures

        patcher = mock.patch.object(P.subprocess, "check_output", check_output)
        patcher.start()
        self.addCleanup(patcher.stop)

    def runner(self, root, arguments, output, *limit):
        self.runs.append((arguments, output, limit))
        product = self.directory / "package/.build/release"
        if arguments[-1] == "--show-bin-path":
            output.write(self.bin_path or f"{product}\n".encode())
            return
        product.mkdir(parents=True)
        (product / FORMER_STEM).write_bytes(b"binary")
        if self.after:
            self.after()

    def compile(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            P.compile_product(self.root, self.directory, self.runner)
        return out.getvalue()

    def state_packet(self):
        return json.loads((self.directory / "automation-query-publisher.json").read_text())

# tools/test/python-network/native_wire.py
"""A scripted stand-in for the signed native worker, for the tests beside it.

The worker is a real child process: it keeps its arguments and its request,
writes the frames the test chose and ends as told. Everything the receiver
owns (pipes, deadlines, retirement) is thus exercised on real descriptors.
"""

import importlib.util
import json
import os
import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools/lib"))

from paths import repo  # noqa: E402

WORKER = """#!/bin/sh
cd "$(dirname "$0")" || exit 70
printf '%s\\n' "$@" > arguments
cat > request
cat errors >&2
cat answer
if [ -e waits ]; then exec sleep 60; fi
exit "$(cat status)"
"""


def load(name, path):
    """Loads a source by its path, as the drivers do."""
    specification = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(specification)
    sys.modules[name] = module
    specification.loader.exec_module(module)
    return module


def adapter(name):
    """Loads one macOS network adapter."""
    return load("tested_" + name, repo("ergoptia.macos", "core/network/adapters", name + ".py"))


def frame(tag, value=b""):
    """One frame of the worker's binary protocol; a JSON value or raw bytes."""
    payload = tag + (value if isinstance(value, bytes) else json.dumps(value).encode())
    return struct.pack(">I", len(payload)) + payload


def head(status=200, *headers):
    """The frame announcing a response."""
    return frame(b"H", {"version": 1, "status": status, "headers": [list(h) for h in headers]})


def terminal(reason="complete", **more):
    """The frame ending an exchange."""
    return frame(b"C", dict(version=1, success=reason == "complete", reason=reason, **more))


class WireTestCase(unittest.TestCase):
    """The scripted worker of one test, and the check that nothing is left."""

    def start_worker(self, engine):
        """Makes ``engine`` run the scripted worker instead of the signed one."""
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.folder = Path(owner.name)
        worker = self.folder / "worker"
        worker.write_text(WORKER, encoding="utf-8")
        worker.chmod(0o700)
        self.engine = engine
        self.children = []
        children = self.children

        class Recorded(subprocess.Popen):
            def __init__(self, *arguments, **options):
                children.append(self)
                super().__init__(*arguments, **options)

        self.resolved = self.replace(engine, "_resolve_worker", return_value=str(worker))
        self.replace(engine.subprocess, "Popen", Recorded)
        self.replace(engine, "_ROLE_POPEN", Recorded)
        self.addCleanup(self.no_child_is_left)
        self.script()

    def replace(self, owner, name, *new, **options):
        patcher = mock.patch.object(owner, name, *new, **options)
        self.addCleanup(patcher.stop)
        return patcher.start()

    def script(self, *frames, status=0, errors="", waits=False):
        """What the next worker answers."""
        (self.folder / "answer").write_bytes(b"".join(frames))
        (self.folder / "status").write_text(str(status), encoding="ascii")
        (self.folder / "errors").write_text(errors, encoding="ascii")
        flag = self.folder / "waits"
        if waits:
            flag.touch()
        elif flag.exists():
            flag.unlink()

    def received(self):
        """The arguments and the request bytes of the last worker."""
        arguments = (self.folder / "arguments").read_text(encoding="utf-8").splitlines()
        return arguments, (self.folder / "request").read_bytes()

    def no_child_is_left(self):
        for child in self.children:
            self.assertIsNotNone(getattr(child, "returncode", None), "a worker is still running")
            self.assertTrue(child.stdin.closed and child.stdout.closed)

    def refused(self, reason, action, *arguments, **options):
        """Requires the closed failure ``reason``; returns the exception."""
        with self.assertRaises(self.engine.NativeHTTPError) as caught:
            action(*arguments, **options)
        self.assertEqual(caught.exception.reason, reason)
        return caught.exception


def descriptors():
    """How many files this process has open."""
    return len(os.listdir("/dev/fd"))

# packages/services/ai/tests/macos/unit/python/bootstrap_http/managed_bootstrap_tree.py

"""A private product tree that hosts the macOS bootstrap modules under test.

Both modules find their shared data by their own location, so the tests copy the
source, at its product path, next to small fixture owners: the policy numbers,
the proxy policy, the declared hosts and the native engine are all of this file.
Nothing here opens a connection or reads the real HOME.
"""

import importlib.util
import io
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
from types import SimpleNamespace
from unittest import mock

ENGINE_SOURCE = Path(__file__).resolve().parents[5] / "src" / "macos" / "engine"
NATIVE_NAME = "_ergopti_native_http"

REDIRECT_POLICY = {
    "status_min": 300,
    "status_max": 399,
    "max_hops": 2,
    "max_url_bytes": 64,
}
RETRY_POLICY = {
    "schema_version": 1,
    "max_failures_without_progress": 3,
    "max_attempts": 5,
    "first_delay_ms": 2000,
    "max_delay_ms": 6000,
    "http_statuses": [429, 503],
    "refused_reasons": ["certificate", "integrity"],
}

# The route is direct for the "direct." hosts, unless the policy was handed a
# name it asked to exclude or lost the rest of the caller's environment.
PROXY_POLICY = """
class ProxyPolicy:
    system_lookup_environment_exclusions = ("FIXTURE_EXCLUDED", "FIXTURE_ABSENT")

    def route(self, url, environment):
        kept = environment.get("FIXTURE_KEPT") == "yes"
        if kept and "FIXTURE_EXCLUDED" not in environment and "//direct." in url:
            return "direct", None
        return "native", None
"""
IDENTIFIERS = 'HOSTS = {"github": "forge.example", "other": "other.example"}\n'

# The engine answers through a list the test owns, so a second load is visible.
NATIVE_ENGINE = """
FAILURE_STAGES = {"native_pac_download": ("unavailable",)}
CALLS = []
ANSWERS = []


def open_request(*args, **kwargs):
    CALLS.append((args, kwargs))
    answer = ANSWERS.pop(0)
    if isinstance(answer, BaseException):
        raise answer
    return answer
"""


class Clock:
    """A monotonic clock that moves only when a test moves it."""

    def __init__(self, now=100.0):
        self.now = now
        self.waits = []

    def monotonic(self):
        return self.now

    def wait(self, seconds):
        self.waits.append(seconds)
        self.now += seconds


class FlushedStream(io.StringIO):
    """A text stream that remembers what a reader of the pipe has received."""

    def __init__(self):
        super().__init__()
        self.flushed = ""

    def flush(self):
        super().flush()
        self.flushed = self.getvalue()


class Response:
    """One native answer; a chunk may be a callable that raises or moves the clock."""

    def __init__(self, status=200, chunks=(), headers=(), **extra):
        self.status = status
        self.headers = list(headers)
        self.chunks = list(chunks)
        self.reads = []
        self.closed = 0
        for name, value in extra.items():
            setattr(self, name, value)

    def read(self, *maximum):
        self.reads.append(maximum)
        if not self.chunks:
            return b""
        chunk = self.chunks.pop(0)
        return chunk() if callable(chunk) else chunk

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.closed += 1


def broken(failure):
    """A chunk that raises instead of bringing bytes."""

    def raise_failure():
        raise failure

    return raise_failure


class Requests:
    """A request port that serves its answers in order and records each call."""

    def __init__(self, *answers):
        self.answers = list(answers)
        self.urls = []
        self.options = []

    def __call__(self, url, **options):
        self.urls.append(url)
        self.options.append(options)
        if not self.answers:
            raise AssertionError("unexpected request: " + url)
        answer = self.answers.pop(0)
        if isinstance(answer, BaseException):
            raise answer
        return answer


class ProductTree:
    """The copied modules and their fixture owners, in one temporary folder."""

    def __init__(self):
        self._directory = tempfile.TemporaryDirectory(prefix="bootstrap-mutation-")
        self.root = Path(self._directory.name).resolve()
        self.driver = self.root / "macos"
        self.shared = self.root / "common"
        self.engine = self.driver / "ai/engine"
        shutil.copytree(
            ENGINE_SOURCE / "bootstrap",
            self.engine / "bootstrap",
            ignore=shutil.ignore_patterns("__pycache__"),
        )
        shutil.copy(ENGINE_SOURCE / "managed_bootstrap_http.py", self.engine)
        self.write("core/network/data/http/redirect_policy.json", {"buffered_get": REDIRECT_POLICY})
        self.write("core/network/data/download_retry.json", RETRY_POLICY)
        self.write("core/network/adapters/python_network_proxy_policy.py", PROXY_POLICY)
        self.write("core/text/_generated/identifiers.py", IDENTIFIERS)
        self.write_file(self.driver / "core/network/adapters/native_http.py", NATIVE_ENGINE)

    def write(self, relative, content):
        """Write one shared owner; a mapping or list is stored as JSON."""
        text = content if isinstance(content, str) else json.dumps(content)
        return self.write_file(self.shared / relative, text)

    @staticmethod
    def write_file(path, text):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        return path

    def load(self, relative="managed_bootstrap_http.py"):
        """A fresh module, so no download state passes from one test to another."""
        specification = importlib.util.spec_from_file_location(
            "bootstrap_mutation_subject", self.engine / relative
        )
        module = importlib.util.module_from_spec(specification)
        specification.loader.exec_module(module)
        return module

    def close(self):
        self._directory.cleanup()


def isolate(case, *, tree=True):
    """Give the test its tree and streams, and restore every process global after it."""
    if tree:
        case.tree = ProductTree()
        case.addCleanup(case.tree.close)
    environment = {
        name: value for name, value in os.environ.items() if not name.startswith("FIXTURE_")
    }
    for patcher in (
        mock.patch.dict(os.environ, environment | {"FIXTURE_KEPT": "yes"}, clear=True),
        mock.patch.dict(sys.modules),
        mock.patch.object(sys, "path", list(sys.path)),
        mock.patch.object(sys, "dont_write_bytecode", True),
    ):
        patcher.start()
        case.addCleanup(patcher.stop)
    sys.modules.pop(NATIVE_NAME, None)
    case.stdout = FlushedStream()
    case.stderr = FlushedStream()
    for name, stream in (("stdout", case.stdout), ("stderr", case.stderr)):
        patcher = mock.patch.object(sys, name, stream)
        patcher.start()
        case.addCleanup(patcher.stop)


def use_clock(case, module, now=100.0):
    """Put the module on a clock the test moves."""
    case.clock = Clock(now)
    patcher = mock.patch.object(
        module, "time", SimpleNamespace(monotonic=case.clock.monotonic, sleep=case.clock.wait)
    )
    patcher.start()
    case.addCleanup(patcher.stop)
    return case.clock

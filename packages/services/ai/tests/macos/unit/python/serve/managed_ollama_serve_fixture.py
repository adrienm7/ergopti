# packages/services/ai/tests/macos/unit/python/serve/managed_ollama_serve_fixture.py

"""Load the serve owner in a private bundle and stand in for its native peers.

The owner finds its siblings by their place in the installed tree, so the
package's own files are copied into a temporary bundle of that shape. Only the
native boundary is replaced: the runtime verification, the clock of the owner,
the suspended image guardian and the two API helper processes. The alias, the
private files, the sealing and the admission are the shipped code.
"""

import atexit
import contextlib
import hashlib
import hmac
import importlib.util
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

ROOT = next(
    folder
    for folder in Path(__file__).resolve().parents
    if (folder / "manifest/paths.json").is_file()
)


def load(name, path):
    specification = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(specification)
    specification.loader.exec_module(module)
    return module


sys.path.insert(0, str(ROOT))
from tools.lib._generated import repo_paths as PATHS  # noqa: E402

PACKAGE = ROOT / PATHS.rel("packages", "services/ai/src")
SERVE_SOURCE = PACKAGE / "macos/engine/ollama/managed_ollama_serve.py"
NONCE = "0123456789abcdef0123456789abcdef"
NOW = 1000.0
DESCRIPTORS = "/proc/self/fd"
PROOF_HEADER = "X-Ergopti-Native-Proof"
CHALLENGE_HEADER = "X-Ergopti-Native-Challenge"


def build_bundle():
    """Copy the owner and its siblings into the tree the application installs."""
    contents = Path(tempfile.mkdtemp()).resolve() / "Native.app/Contents"
    atexit.register(shutil.rmtree, contents.parents[1], True)
    driver = contents / "Resources" / PATHS.rel("ergoptia.macos")
    shared = contents / "Resources" / PATHS.rel("ergoptia.shared")
    copies = [
        (PACKAGE / "macos/adapters", driver / "ai/adapters", "*.py"),
        (PACKAGE / "macos/engine", driver / "ai/engine", "*.py"),
        (PACKAGE / "macos/engine/ollama", driver / "ai/engine/ollama", "*.py"),
        (PACKAGE / "common/adapters/python", shared / "ai/adapters/python", "*.py"),
        (ROOT / PATHS.rel("ai", "data"), shared / "ai/data", "managed_*.json"),
    ]
    for origin, target, pattern in (
        (PATHS.rel("ergoptia.macos"), driver, "*.py"),
        (PATHS.rel("ergoptia.shared"), shared, "*.py"),
        (PATHS.rel("ergoptia.shared"), shared, "*.json"),
    ):
        folder = "data" if pattern == "*.json" else "adapters"
        relative = "core/network/" + folder
        copies.append((ROOT / origin / relative, target / relative, pattern))
    for origin, target, pattern in copies:
        target.mkdir(parents=True, exist_ok=True)
        for file in origin.glob(pattern):
            shutil.copy2(file, target / file.name)
    launcher = contents / "MacOS" / PATHS.PRODUCTS["app.file_stem"]
    launcher.parent.mkdir()
    launcher.write_text("never executed\n", encoding="utf-8")
    launcher.chmod(0o755)
    serve = driver / "ai/engine/ollama" / SERVE_SOURCE.name
    shutil.copy2(SERVE_SOURCE, serve)
    return SimpleNamespace(launcher=launcher, serve=serve, shared=shared)


BUNDLE = build_bundle()
subject = load("serve_under_test", BUNDLE.serve)


def fingerprinted(name):
    """The runtime contract's own spelling of a source, which its catalogue repeats."""
    contract = json.loads(
        (ROOT / PATHS.rel("ai", "data/managed_ollama_runtime.json")).read_text("utf-8")
    )
    return next(path for path in contract["source_fingerprint_paths"] if path.endswith("/" + name))


class Clock:
    """The owner's monotonic clock, moved by hand."""

    def __init__(self):
        self.now = NOW

    def monotonic(self):
        return self.now


class PeerlessImage(subject.OWNER.SuspendedImageOwner):
    """The shipped image owner whose guardian answers without a process."""

    relay_answer = None

    def start(self):
        self.recheck_source()
        self.listener = {
            "pid": 4242,
            "uid": os.geteuid(),
            "start_seconds": "123",
            "start_microseconds": "456",
            "device": self.request["device"],
            "inode": self.request["inode"],
        }
        self.relay = self.relay_answer
        self.image_ready = True
        self.session.release_key(self)
        self.bootstrap.release_key(self)
        self.active = True

    def wait_listener_bound(self):
        self.listener_bound = True


class FakeResponse:
    """An API helper's response: one body, then its terminal frame."""

    def __init__(self, listener, body=b"", headers=()):
        self.status, self.listener, self.headers = 200, listener, headers
        self._chunks = [body, b""]
        self._closed = False
        self.close_calls = 0

    def read(self):
        return self._chunks.pop(0)

    def close(self):
        self.close_calls += 1
        self._closed = True

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.close()


def admission_response(owner, headers):
    """The daemon's authenticated answer to one admission request."""
    session = owner.session.data
    body = json.dumps(
        {
            "version": 1,
            "capability": "ERGOPTI_OLLAMA_NATIVE_HTTP_V1",
            "pid": owner.operation.listener["pid"],
            "lease_id": hashlib.sha256(session["token"].encode()).hexdigest(),
            **{
                name: session[name]
                for name in (
                    "source_commit",
                    "asset_sha256",
                    "binary_sha256",
                    "device",
                    "inode",
                    "port",
                )
            },
        }
    ).encode()
    signed = b"ERGOPTI_NATIVE_RESPONSE_V1\n" + dict(headers)[CHALLENGE_HEADER].encode() + b"\n"
    proof = hmac.new(session["token"].encode(), signed + body, hashlib.sha256).hexdigest()
    return FakeResponse(dict(owner.operation.listener), body, [(PROOF_HEADER, proof)])


@contextlib.contextmanager
def descriptor_zero(descriptor):
    """Put a descriptor on standard input, which the owner names by number."""
    try:
        saved = os.dup(0)
    except OSError:
        saved = None
    os.dup2(descriptor, 0)
    try:
        yield
    finally:
        if saved is None:
            os.close(0)
        else:
            os.dup2(saved, 0)
            os.close(saved)


def held_descriptors():
    """The descriptors of this process and what each is open on, where the system lists them."""
    held = set()
    if os.path.isdir(DESCRIPTORS):
        for name in os.listdir(DESCRIPTORS):
            # The one the listing itself used is closed by now
            with contextlib.suppress(FileNotFoundError):
                held.add((name, os.readlink(os.path.join(DESCRIPTORS, name))))
    return held


class ServeCase(unittest.TestCase):
    """A private home holding one admitted runtime, and a hand-moved clock."""

    def setUp(self):
        # Registered first, so asked last. What a test leaves open is closed by the
        # collector during a later test, at a moment that depends on the Python: one
        # that compares its descriptors was red under 3.12 and green under 3.13.
        self.addCleanup(self.assert_nothing_left_open, held_descriptors())
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.home = Path(temporary.name).resolve()
        self.target = self.home / "support/ollama-native-http"
        self.target.mkdir(parents=True)
        self.target.chmod(0o755)
        self.target.parent.chmod(0o700)
        self.binary = self.target / "ollama"
        # More than two read blocks, each different
        self.payload = b"".join(bytes([value]) * 65536 for value in (1, 2)) + b"tail"
        self.binary.write_bytes(self.payload)
        self.binary.chmod(0o755)
        self.asset = {
            "source_commit": "ab" * 20,
            "sha256": "cd" * 32,
            "binary_sha256": hashlib.sha256(self.payload).hexdigest(),
            "capability": "ERGOPTI_OLLAMA_NATIVE_HTTP_V1",
            "native_http_capability": 1,
        }
        policy = BUNDLE.shared / "ai/data/managed_ollama_bootstrap.json"
        self.catalogue = {
            "repository_source_sha256": {
                fingerprinted(policy.name): hashlib.sha256(policy.read_bytes()).hexdigest()
            }
        }
        self.contract = {"contract": "fixture"}
        self.verified = []
        self.binary_path = self.binary
        self.clock = Clock()
        self.install(patch.object(subject, "time", self.clock))
        self.install(patch.object(subject.RUNTIME, "inputs", side_effect=self.inputs))
        self.install(patch.object(subject.RUNTIME, "native_verify", side_effect=self.verify))
        self.install(patch.object(subject.RUNTIME, "owned_directory", return_value=self.target))
        self.install(patch.object(subject.OWNER, "SuspendedImageOwner", PeerlessImage))
        launcher = BUNDLE.launcher.stat()
        self.install(
            patch.dict(
                os.environ,
                {
                    "HOME": str(self.home),
                    "ERGOPTI_LAUNCHER_EXECUTABLE": str(BUNDLE.launcher),
                    "ERGOPTI_LAUNCHER_DEVICE": str(launcher.st_dev),
                    "ERGOPTI_LAUNCHER_INODE": str(launcher.st_ino),
                },
                clear=True,
            )
        )

    def install(self, control):
        value = control.start()
        self.addCleanup(control.stop)
        return value

    def inputs(self):
        return b"contract", json.dumps(self.catalogue).encode(), "host", self.contract, self.asset

    def verify(self, *arguments, **options):
        self.verified.append((arguments, options))
        return self.binary_path

    def owner(self, *, port=11434, timeout=5, idle=60, retirement=7, **options):
        owner = subject.ServeOwner(
            port, timeout, idle, retirement, register=lambda value: None, **options
        )
        self.addCleanup(self.release, owner)
        return owner

    def assert_nothing_left_open(self, before):
        self.assertEqual(sorted(held_descriptors() - before), [], "the test left these open")

    def release(self, owner):
        """Close what a test left open; its assertions are already made."""
        for name in ("authority", "bootstrap", "session", "alias"):
            held = getattr(owner, name)
            for attribute in ("_file_fd", "_directory_fd"):
                self.close(getattr(held, attribute, None))
            for descriptor in getattr(held, "_fds", {}).values():
                self.close(descriptor)
        self.close(owner.source_fd)
        if isinstance(owner.operation, PeerlessImage):
            owner.operation._close_selector()
            self.close(getattr(owner.operation._default_guardian, "_descriptor", None))

    @staticmethod
    def close(descriptor):
        if type(descriptor) is int:
            with contextlib.suppress(OSError):
                os.close(descriptor)

    def relay_options(self):
        return subject.RELAY.RelayOptions(
            str(self.home / "caches/refusal"), "registry.ollama.ai:443", 11, 12, 13, 14
        )

    @contextlib.contextmanager
    def refuses(self, reason, kind=None):
        """The fixed reason of a refusal, on the exact class that raised it."""
        with self.assertRaises(kind or subject.ServeRefusal) as caught:
            yield caught
        self.assertEqual(str(caught.exception), reason)


if __name__ == "__main__":
    sys.exit("fixture only: run the test_managed_ollama_serve_*_mutation.py files")

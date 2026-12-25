# packages/services/ai/tests/macos/unit/python/ollama_runtime/managed_ollama_runtime_sandbox.py
"""A private clone where the managed Ollama runtime owner runs on any host.

The owner resolves its shared inputs from its installed place, so the sandbox
lays its real source and its real Python collaborators out as the driver does,
beside a small contract, catalogue and archive of its own. Only the operating
system is modelled: the platform name, codesign, renameatx_np, the free space of
the volume and the native HTTP transport.
"""

import ctypes
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tarfile
import tempfile
from types import ModuleType, SimpleNamespace
import unittest
from unittest.mock import patch

REPOSITORY = next(
    folder
    for folder in Path(__file__).resolve().parents
    if (folder / "manifest/paths.json").is_file()
)
sys.path.insert(0, str(REPOSITORY))
from tools.lib._generated import repo_paths as PATHS  # noqa: E402

sys.path.remove(str(REPOSITORY))

SOURCE = REPOSITORY / PATHS.rel("ai.package", "src")
APPLICATION = Path(PATHS.rel("ergoptia.shared")).parent
OWNER = "macos/ai/engine/ollama/managed_ollama_runtime.py"
COPIES = {
    OWNER: SOURCE / "macos/engine/ollama/managed_ollama_runtime.py",
    "macos/ai/engine/managed_bootstrap_http.py": SOURCE / "macos/engine/managed_bootstrap_http.py",
    "_shared/ai/adapters/python/managed_ollama_runtime.py": SOURCE
    / "common/adapters/python/managed_ollama_runtime.py",
    "_shared/ai/adapters/python/managed_source_alias.py": SOURCE
    / "common/adapters/python/managed_source_alias.py",
} | {
    "_shared/core/network/" + name: REPOSITORY / APPLICATION / "_shared/core/network" / name
    for name in (
        "adapters/python_network_proxy_policy.py",
        "data/proxy_policy.json",
        "data/download_retry.json",
        "data/http/redirect_policy.json",
    )
}

RECEIPT_NAME = ".ergopti-managed-runtime.json"
FILENAME = "runtime.tgz"
RELEASE_URL = "https://downloads.invalid/v9/" + FILENAME
MARGIN = 1000
SOURCE_COMMIT = "c" * 40
CPU_TYPES = {"arm64": b"\x0c\x00\x00\x01", "amd64": b"\x07\x00\x00\x01"}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def native_binary(architecture="arm64", body=b"native program body"):
    """The bytes of a 64-bit Mach-O file, whose header is 32 bytes long."""
    return b"\xcf\xfa\xed\xfe" + CPU_TYPES[architecture] + bytes(24) + body


def archive_bytes(files):
    buffer = io.BytesIO()
    with tarfile.open(fileobj=buffer, mode="w:gz") as archive:
        for name, data in files.items():
            member = tarfile.TarInfo(name)
            member.size = len(data)
            member.mode = 0o755
            archive.addfile(member, io.BytesIO(data))
    return buffer.getvalue()


class Codesign:
    """Every signature check asked of the host, answered by the planned exits."""

    def __init__(self):
        self.exits = []
        self.children = []

    def __call__(self, arguments, **options):
        child = SimpleNamespace(
            arguments=arguments, options=options, timeouts=[], returncode=None, killed=False
        )
        planned = self.exits.pop(0) if self.exits else 0

        def wait(timeout=None):
            child.timeouts.append(timeout)
            if child.returncode is None:
                if isinstance(planned, BaseException):
                    raise planned
                child.returncode = planned
            return child.returncode

        def kill():
            child.killed = True
            child.returncode = -9

        child.wait, child.kill, child.poll = wait, kill, lambda: child.returncode
        self.children.append(child)
        return child

    @property
    def checked(self):
        return [child.arguments[-1] for child in self.children]


class SystemLibrary:
    """renameatx_np over the portable calls, with Darwin's two exclusive modes."""

    EXCHANGE, EXCLUSIVE = 2, 4

    def __init__(self):
        self.calls = []
        self.refused = set()
        library = self

        class Function:
            def __call__(self, *arguments):
                return library.rename(*arguments)

        self.renameatx_np = Function()

    def rename(self, _, source, __, destination, flags):
        self.calls.append((Path(os.fsdecode(source)), Path(os.fsdecode(destination)), flags))
        exists = os.path.lexists(destination)
        if len(self.calls) in self.refused or exists != (flags == self.EXCHANGE):
            return -1
        if exists:
            os.rename(destination, destination + b".exchange")
            os.rename(source, destination)
            os.rename(destination + b".exchange", source)
        else:
            os.rename(source, destination)
        return 0


class NativeHTTPError(Exception):
    def __init__(self, reason):
        self.reason = reason
        super().__init__("a message that names https://private.invalid/")


class NativeTransport:
    """The signed session's module, serving one body or one failure."""

    def __init__(self, body):
        self.body, self.status, self.failure = body, 200, None
        self.requests = []
        self.before_answer = lambda: None
        self.module = ModuleType("_ergopti_native_http")
        self.module.open_request = self.open_request
        self.module.NativeHTTPError = NativeHTTPError

    def open_request(self, url, **options):
        self.requests.append((url, options))
        self.before_answer()
        if self.failure is not None:
            raise self.failure
        return Answer(self.status, self.body)


class Answer(io.BytesIO):
    def __init__(self, status, body):
        super().__init__(body)
        self.status, self.headers = status, []

    def read(self, maximum=65535):
        return super().read(maximum)


class Sandbox:
    """One clone, one home and one modelled Mac, removed with the test."""

    def __init__(self, test, *, architecture="arm64", binary=None, files=None):
        temporary = tempfile.TemporaryDirectory(prefix="ergopti-managed-runtime-")
        test.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve(strict=True)
        self.clone = self.root / "clone"
        self.application = self.clone / APPLICATION
        for name, source in COPIES.items():
            destination = self.application / name
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source, destination)
        self.owner = self.application / OWNER
        self.data = self.application / "_shared/ai/data"
        self.data.mkdir(parents=True)
        self.timings = self.application / "_shared/core/timing/data/constants.toml"
        self.timings.parent.mkdir(parents=True)
        self.set_margin(MARGIN)
        self.home = self.root / "home"
        self.home.mkdir()
        self.support = self.home / "Library/Application Support" / PATHS.PRODUCTS["app.display"]
        self.target = self.support / "ollama-native-http"

        self.architecture = architecture
        self.host = "macos-" + architecture
        self.binary = native_binary(architecture) if binary is None else binary
        self.files = {
            "ollama": self.binary,
            "LICENSE.ollama": b"license text",
            "lib/runner.dylib": b"library code",
        }
        self.archive = archive_bytes(self.files if files is None else self.files | files)
        self.unpacked = sum(map(len, self.files.values()))
        self.write_metadata()

        self.codesign = Codesign()
        self.library = SystemLibrary()
        self.libraries_opened = []
        self.transport = NativeTransport(self.archive)
        self.free = 10**9
        self.volumes = []

        def open_library(*arguments, **options):
            self.libraries_opened.append((arguments, options))
            return self.library

        def statvfs(path):
            self.volumes.append(Path(path))
            return SimpleNamespace(f_bavail=self.free, f_frsize=1, f_bfree=0, f_bsize=0)

        for patcher in (
            patch.dict(sys.modules, {"_ergopti_native_http": self.transport.module}),
            patch.dict(os.environ, {"HOME": str(self.home), "PATH": os.defpath}, clear=True),
            patch.object(sys, "platform", "darwin"),
            patch.object(
                platform, "machine", lambda: {"amd64": "x86_64"}.get(architecture, "arm64")
            ),
            patch.object(subprocess, "Popen", self.codesign),
            patch.object(ctypes, "CDLL", open_library),
            patch.object(os, "statvfs", statvfs),
        ):
            patcher.start()
            test.addCleanup(patcher.stop)

    # ==================================
    # ======= Shared inputs ============
    # ==================================

    def set_margin(self, value):
        self.timings.write_text(
            "[limits]\nollama_install_free_space_margin_bytes = %s\n" % value, encoding="utf-8"
        )

    def write_metadata(self, *, url=RELEASE_URL, mode="planned-release", asset=None):
        """Write a contract and the catalogue of this sandbox's archive."""
        facts = {
            "version": "9.9.9",
            "source_commit": SOURCE_COMMIT,
            "capability": "NATIVE_V1",
            "native_http_capability": 1,
        }
        self.contract_bytes = json.dumps(
            facts
            | {
                "schema_version": 1,
                "binary_path": "ollama",
                "license_path": "LICENSE.ollama",
                "source_fingerprint_paths": ["one/source.go"],
                "assets": {
                    "macos-" + name: {"os": "macos", "architecture": name, "filename": FILENAME}
                    for name in CPU_TYPES
                },
            }
        ).encode()
        self.asset = (
            facts
            | {
                "os": "macos",
                "architecture": self.architecture,
                "filename": FILENAME,
                "url": url,
                "sha256": digest(self.archive),
                "bytes": len(self.archive),
                "unpacked_bytes": self.unpacked,
                "binary_sha256": digest(self.binary),
                "runtime_libraries_sha256": {
                    "lib/runner.dylib": digest(self.files["lib/runner.dylib"])
                },
                "provenance_sha256": "d" * 64,
            }
            | (asset or {})
        )
        self.catalogue_bytes = json.dumps(
            facts
            | {
                "schema_version": 1,
                "runtime_contract_sha256": digest(self.contract_bytes),
                "repository_commit": "e" * 40,
                "repository_source_sha256": {"one/source.go": "f" * 64},
                "publication": {"mode": mode},
                "assets": {self.host: self.asset},
            }
        ).encode()
        self.contract = json.loads(self.contract_bytes)
        (self.data / "managed_ollama_runtime.json").write_bytes(self.contract_bytes)
        (self.data / "managed_ollama_release.json").write_bytes(self.catalogue_bytes)

    def developer_archive(self):
        """Keep the archive where a developer clone's own build leaves it."""
        path = self.clone / "build/macos-dev-ollama" / FILENAME
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(self.archive)
        return path

    # ====================================
    # ======= Installed runtimes =========
    # ====================================

    def receipt(self, **changes):
        return {
            "schema_version": 1,
            "host": self.host,
            "runtime_contract_sha256": digest(self.contract_bytes),
            "catalogue_sha256": digest(self.catalogue_bytes),
            "asset_sha256": self.asset["sha256"],
            "binary_sha256": self.asset["binary_sha256"],
            "source_commit": SOURCE_COMMIT,
            "capability": "NATIVE_V1",
            "native_http_capability": 1,
        } | changes

    def place(self, root=None, *, receipt=None, files=None):
        """Lay an installed runtime out, with a receipt when one is given."""
        root = self.target if root is None else root
        for name, data in (self.files if files is None else files).items():
            path = root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        if receipt is not None:
            (root / RECEIPT_NAME).write_text(json.dumps(receipt), encoding="utf-8")
        return root

    def place_earlier(self, **changes):
        """An intact runtime that an earlier catalogue installed."""
        body = native_binary(self.architecture, b"an earlier program")
        receipt = self.receipt(catalogue_sha256="1" * 64, binary_sha256=digest(body)) | changes
        return self.place(receipt=receipt, files={"ollama": body, "lib/old.dylib": b"old"})

    # ==================================
    # ======= The owner itself =========
    # ==================================

    def load(self):
        """Execute the owner as a module, on a clock the test holds still."""
        specification = importlib.util.spec_from_file_location("sandboxed_runtime", self.owner)
        module = importlib.util.module_from_spec(specification)
        specification.loader.exec_module(module)
        self.clock = [100.0]
        module.time = SimpleNamespace(monotonic=lambda: self.clock[0])
        return module


def tree(root):
    """Every path under root with its content, to compare two moments."""
    return {
        path.relative_to(root).as_posix(): path.read_bytes() if path.is_file() else None
        for path in root.rglob("*")
    }


class RuntimeCase(unittest.TestCase):
    """A test that owns one sandbox and the module loaded in it."""

    def setUp(self):
        self.use(Sandbox(self))

    def use(self, sandbox):
        self.sandbox = sandbox
        self.runtime = sandbox.load()
        self.refusal = self.runtime.POLICY.RuntimeRefusal

    def refuse(self, reason, call, *arguments, **options):
        with self.assertRaises(self.refusal) as caught:
            call(*arguments, **options)
        self.assertEqual(caught.exception.args, (reason,))
        return caught.exception

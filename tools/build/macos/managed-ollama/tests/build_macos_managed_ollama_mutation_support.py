# tools/build/macos/managed-ollama/tests/build_macos_managed_ollama_mutation_support.py
"""Disposable repository, upstream tree and runtime archive for the producer's tests."""

import hashlib
import io
import json
import tarfile

from build_macos_managed_ollama_seams_mutation_support import UPSTREAM
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tests"))
from mutation_support import DIAGNOSTICS, HERE, ROOT, SHARED, TempCase, load

TOOL = HERE / "macos/managed-ollama/build-macos-managed-ollama.py"
BUILDER = load(TOOL, "managed_ollama_producer")
REAL_CONTRACT = json.loads((ROOT / BUILDER.RUNTIME_CONTRACT).read_text(encoding="utf-8"))
RELEASE_DATA = f"{SHARED}/ai/data/ollama_release.json"
OWNER_SOURCE = f"{DIAGNOSTICS}/macos/processes/macos_owned_process.py"
BRIDGE = f"{SHARED}/core/network/native/go/native_http"
SOURCES = [
    f"{BRIDGE}/transport.go",
    f"{BRIDGE}/admission_test.go",
    f"{SHARED}/core/network/data/proxy_policy.json",
    OWNER_SOURCE,
]


def sha(data):
    return hashlib.sha256(data).hexdigest()


def put(root, relative, content):
    path = root / relative
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(content.encode() if isinstance(content, str) else content)
    return path


def tar_of(path, files, mode="w:gz"):
    with tarfile.open(path, mode) as archive:
        for name, data in files.items():
            info = tarfile.TarInfo(name)
            info.size = len(data)
            info.mode = 0o755
            info.uid = info.gid = 501
            info.uname = info.gname = "someone"
            info.mtime = 1234
            archive.addfile(info, io.BytesIO(data))
    return path


class ProducerCase(TempCase):
    """A repository whose contract pins a synthetic upstream tree."""

    def setUp(self):
        super().setUp()
        self.repository = self.tmp / "repository"
        self.upstream = self.tmp / "upstream"
        for name, text in UPSTREAM.items():
            put(self.upstream, name, text)
        put(self.upstream, "LICENSE", "upstream licence\n")
        for relative in SOURCES:
            put(self.repository, relative, "content of " + relative)
        self.contract = dict(REAL_CONTRACT)
        self.contract["upstream_preimages"] = {
            name: sha(text.encode()) for name, text in UPSTREAM.items()
        }
        self.contract["request_hook_paths"] = list(UPSTREAM)
        self.contract["source_fingerprint_paths"] = list(SOURCES)
        self.write_contract()

    def write_contract(self):
        put(self.repository, BUILDER.RUNTIME_CONTRACT, json.dumps(self.contract))

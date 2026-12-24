"""Fakes and fixtures shared by the mutation tests of the managed Ollama catalogue."""

import gzip
import hashlib
import io
import json
import tarfile

from mutation_support import HERE, TempCase, load

TOOL = HERE / "stage-macos-managed-ollama-catalogue.py"
CAT = load(TOOL, "managed_catalogue")

CAPABILITY = "ERGOPTI_OLLAMA_NATIVE_HTTP_V1"
ARM = bytes.fromhex("cffaedfe0c000001000000000200000000000000000000000000000000000000")
BINARY = ARM + CAPABILITY.encode()
LICENSE = b"license\n"


def sha(data):
    return hashlib.sha256(data).hexdigest()


def contract():
    return {
        "schema_version": 1,
        "version": "1.2.3",
        "source_commit": "c" * 40,
        "go_version": "go1.2.3",
        "capability": CAPABILITY,
        "native_http_capability": 1,
        "deployment_target": "14.0",
        "cgo_cflags": "-c",
        "cgo_cxxflags": "-x",
        "official_asset_key": "mac",
        "binary_path": "ollama",
        "license_path": "LICENSE.ollama",
        "allowed_signing_modes": ["ad-hoc", "configured-certificate"],
        "upstream_preimages": {"server/a.go": "1" * 64},
        "request_hook_paths": ["server/a.go"],
        "source_fingerprint_paths": [CAT.PRODUCER, "bridge/b.go"],
        "native_http_go_test_policy": {
            "timeout_seconds": 1,
            "maximum_log_bytes": 1,
            "required_passes": ["TestA"],
        },
        "assets": {
            f"macos-{arch}": {
                "os": "darwin",
                "architecture": arch,
                "filename": f"{arch}.tgz",
                "cgo_ldflags": "-l",
            }
            for arch in ("arm64", "amd64")
        },
    }


def tgz(path, members):
    """Members are (name, data | None for a folder | (tar type, target), mode)."""
    path.unlink(missing_ok=True)
    with path.open("xb") as handle, gzip.GzipFile(fileobj=handle, mode="wb", mtime=0) as packed:
        with tarfile.open(fileobj=packed, mode="w") as stream:
            for name, data, mode in members:
                info = tarfile.TarInfo(name)
                info.mode = mode
                if data is None:
                    info.type = tarfile.DIRTYPE
                elif isinstance(data, tuple):
                    info.type, info.linkname = data
                else:
                    info.size = len(data)
                stream.addfile(info, io.BytesIO(data) if isinstance(data, bytes) else None)
    return path


class Case(TempCase):
    def put(self, name, data):
        path = self.tmp / name
        path.parent.mkdir(parents=True, exist_ok=True)
        if not isinstance(data, (bytes, str)):
            data = json.dumps(data)
        path.write_bytes(data.encode() if isinstance(data, str) else data)
        return path

    def refused(self, reason, call, *arguments, **options):
        with self.assertRaises(ValueError) as caught:
            call(*arguments, **options)
        self.assertEqual(str(caught.exception), reason)

"""A complete synthetic build world for the managed Ollama catalogue owner.

Every input the owner reads is built here in a private folder: a repository and
an upstream checkout under Git, inert Go, gofmt and Node command ports, the
official archive, both native archives and their receipts. Nothing is native
compilation, execution or signing evidence.
"""

import copy
import gzip
import hashlib
import io
import json
import os
import subprocess
import tarfile
from types import SimpleNamespace
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tests"))
from mutation_support import HERE, SHARED, TempCase, load, rel

TOOL = HERE / "macos/managed-ollama/stage-macos-managed-ollama-catalogue.py"
CATALOGUE = load(TOOL, "managed_catalogue_owner_under_test")

CAPABILITY = "ERGOPTI_OLLAMA_NATIVE_HTTP_V1"
VERSION = "9.8.7"
GO_VERSION = "go1.2.3"
PRODUCER = rel("tools.build", "macos/managed-ollama/build-macos-managed-ollama.py")
BRIDGE = "bridge/transport.go"
CONTRACT_PATH = rel("ai", "data/managed_ollama_runtime.json")
OFFICIAL_PATH = rel("ai", "data/ollama_release.json")
DEFAULTS_PATH = rel("updater", "data/defaults.json")
CHANNELS_PATH = rel("updater", "data/channels.json")
IDENTIFIERS_PATH = f"{SHARED}/core/text/data/identifiers.json"
CHANNEL_OWNER_PATH = rel("tools.build", "release/release-channel.cjs")
UPDATE_CHANNELS_PATH = rel("lab.ui", "update_channels.js")
HOSTS = ("arm64", "amd64")
CPU = {"arm64": bytes.fromhex("0c000001"), "amd64": bytes.fromhex("07000001")}
LICENSE = b"synthetic upstream license\n"
DYLIB = b"synthetic dynamic backend\n"
METAL = b"synthetic shader library\n"
PREIMAGES = {
    "server/images.go": b"package server\n",
    "transfer/deep/redirect.go": b"package deep\n",
    "go.mod": b"module fixture\n",
}
HOOK = "server/images.go"
CAPABILITY_GO = b"package capability\n"
FORMATTED = b"// formatted\n"
CAPABILITY_FILE = "ergopti_native_http_capability.go"

PRODUCER_SOURCE = f"""from pathlib import Path


def apply_hooks(candidate, repository):
    target = Path(candidate) / "{HOOK}"
    target.write_bytes(target.read_bytes() + b"// hooked\\n")
    (Path(candidate) / "{CAPABILITY_FILE}").write_bytes({CAPABILITY_GO!r})
"""
GO_SOURCE = f"""#!/bin/sh
[ "$*" = "env GOVERSION" ] || exit 3
echo {GO_VERSION}
"""
GOFMT_SOURCE = """#!/bin/sh
[ "$1" = "-w" ] || exit 3
shift
for file in "$@"; do printf '// formatted\\n' >> "$file"; done
"""


def sha(value):
    return hashlib.sha256(value).hexdigest()


def binary_for(architecture, *, magic=b"\xcf\xfa\xed\xfe", file_type=2, tail=b""):
    cpu = CPU[architecture]
    kind = file_type.to_bytes(4, "little")
    header = magic + cpu + bytes(4) + kind + bytes(16)
    return header + CAPABILITY.encode("ascii") + b"\0" + architecture.encode() + tail


def entry(name, data=b"", mode=0o644, kind=tarfile.REGTYPE, link=""):
    member = tarfile.TarInfo(name)
    member.type = kind
    member.mode = mode
    member.linkname = link
    member.size = len(data) if kind == tarfile.REGTYPE else 0
    return member, data


def directory(name, mode=0o755):
    return entry(name, mode=mode, kind=tarfile.DIRTYPE)


def write_archive(path, entries):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("wb") as destination:
        with gzip.GzipFile(fileobj=destination, filename="", mode="wb", mtime=0) as packed:
            with tarfile.open(fileobj=packed, mode="w") as stream:
                for member, data in entries:
                    stream.addfile(member, io.BytesIO(data) if member.isreg() else None)


def official_entries(binary=b"synthetic official cli\n"):
    return [
        directory("./"),
        entry("ollama", binary, 0o755),
        directory("lib"),
        entry("lib/backend.dylib", DYLIB),
        entry("lib/shaders.metallib", METAL),
        entry("lib/alias.dylib", kind=tarfile.SYMTYPE, mode=0o777, link="backend.dylib"),
    ]


def native_entries(binary, license_bytes=LICENSE):
    return official_entries(binary) + [entry("LICENSE.ollama", license_bytes)]


LIBRARIES = {
    "lib/backend.dylib": sha(DYLIB),
    "lib/shaders.metallib": sha(METAL),
    "lib/alias.dylib": sha(DYLIB),
}


def git(root, *arguments):
    environment = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    environment.update(GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1")
    identity = ["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid"]
    identity += ["-c", "commit.gpgsign=false"]
    return subprocess.run(
        ["git", "-C", str(root), *identity, *arguments],
        env=environment,
        check=True,
        capture_output=True,
        text=True,
    ).stdout.strip()


def commit(root, *init):
    if not (root / ".git").exists():
        git(root, "init", "-q", *init)
    git(root, "add", "-A")
    git(root, "commit", "-q", "--allow-empty", "-m", "fixture")
    return git(root, "rev-parse", "HEAD")


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    if isinstance(data, (dict, list)):
        data = json.dumps(data)
    path.write_bytes(data.encode() if isinstance(data, str) else data)
    return path


def script(path, body):
    write(path, body)
    path.chmod(0o755)
    return path


class World:
    """All the inputs of one catalogue generation, each editable by a test."""

    def __init__(self, root):
        self.root = root
        self.repository = root / "repository"
        self.source = root / "source"
        self.tools = root / "toolchain"
        self.output = root / "out" / "managed_ollama_release.json"
        for name, data in PREIMAGES.items():
            write(self.source / name, data)
        write(self.source / "LICENSE", LICENSE)
        self.source_commit = commit(self.source)
        self.go = script(self.tools / "go", GO_SOURCE)
        script(self.tools / "gofmt", GOFMT_SOURCE)
        self.node = script(
            self.tools / "node",
            '#!/bin/sh\ncase "$2" in *-dev*) echo dev;; *) echo main;; esac\n',
        )
        self.official = self.root / "official.tgz"
        write_archive(self.official, official_entries())
        self.contract = self.build_contract()
        self.release = {
            "schema_version": 1,
            "version": VERSION,
            "assets": {"universal": self.identity(self.official)},
        }
        write(self.repository / PRODUCER, PRODUCER_SOURCE)
        write(self.repository / BRIDGE, b"package bridge\n")
        write(self.repository / CHANNEL_OWNER_PATH, b"// port\n")
        write(self.repository / UPDATE_CHANNELS_PATH, b"// channels\n")
        write(self.repository / DEFAULTS_PATH, {"github": {"owner": "own", "repo": "repo"}})
        write(self.repository / CHANNELS_PATH, {"unreleased_build_channel": "dev"})
        write(self.repository / IDENTIFIERS_PATH, {"hosts": {"github": "example.invalid"}})
        self.save()

    def build_contract(self):
        assets = {
            f"macos-{host}": {
                "os": "darwin",
                "architecture": host,
                "filename": f"ollama-{host}.tgz",
                "cgo_ldflags": f"-l{host}",
            }
            for host in HOSTS
        }
        return {
            "schema_version": 1,
            "version": VERSION,
            "source_commit": self.source_commit,
            "go_version": GO_VERSION,
            "capability": CAPABILITY,
            "native_http_capability": 1,
            "deployment_target": "14.0",
            "cgo_cflags": "-O3",
            "cgo_cxxflags": "-O2",
            "official_asset_key": "universal",
            "binary_path": "ollama",
            "license_path": "LICENSE.ollama",
            "allowed_signing_modes": ["ad-hoc", "configured-certificate"],
            "upstream_preimages": {name: sha(data) for name, data in PREIMAGES.items()},
            "request_hook_paths": [HOOK],
            "source_fingerprint_paths": [PRODUCER, BRIDGE],
            "native_http_go_test_policy": {
                "timeout_seconds": 1,
                "maximum_log_bytes": 1,
                "required_passes": ["TestOne", "TestTwo with space"],
            },
            "assets": assets,
        }

    def identity(self, path):
        return {"sha256": sha(path.read_bytes()), "bytes": path.stat().st_size}

    def save(self):
        """Publishes the edited contract and official release as a new commit."""
        write(self.repository / CONTRACT_PATH, self.contract)
        write(self.repository / OFFICIAL_PATH, self.release)
        self.commit = commit(self.repository)

    def fingerprint(self):
        return {
            name: sha((self.repository / name).read_bytes())
            for name in self.contract["source_fingerprint_paths"]
        }

    def hooks(self):
        return {HOOK: sha(PREIMAGES[HOOK] + b"// hooked\n" + FORMATTED)}

    def capability_hash(self):
        return sha(CAPABILITY_GO + FORMATTED)

    def archive(self, host, entries=None):
        path = self.root / "native" / host / self.contract["assets"][f"macos-{host}"]["filename"]
        write_archive(path, entries or native_entries(binary_for(host)))
        return path

    def receipt(self, host, archive, binary=None):
        data = archive.read_bytes()
        return {
            "schema_version": 1,
            "capability": CAPABILITY,
            "version": VERSION,
            "source_commit": self.source_commit,
            "upstream_preimages": copy.deepcopy(self.contract["upstream_preimages"]),
            "request_hook_sha256": self.hooks(),
            "bridge_sha256": {"transport.go": self.fingerprint()[BRIDGE]},
            "go_version": GO_VERSION,
            "architecture": host,
            "cgo_enabled": True,
            "deployment_target": "14.0",
            "cgo_ldflags": f"-l{host}",
            "sdk_version": "15.0",
            "clang_version": "clang fixture",
            "official_archive_sha256": self.release["assets"]["universal"]["sha256"],
            "official_archive_bytes": self.release["assets"]["universal"]["bytes"],
            "runtime_libraries_sha256": dict(LIBRARIES),
            "binary_sha256": sha(binary or binary_for(host)),
            "native_dependencies": "fixture dependencies",
            "signing_mode": "ad-hoc",
            "filename": archive.name,
            "sha256": sha(data),
            "bytes": len(data),
            "runtime_contract_sha256": sha((self.repository / CONTRACT_PATH).read_bytes()),
            "repository_source_sha256": self.fingerprint(),
            "capability_source_sha256": self.capability_hash(),
            "repository_commit": self.commit,
            "platform": "darwin",
        }

    def pair(self, host, edit=None):
        archive = self.archive(host)
        receipt = self.receipt(host, archive)
        receipt.update(edit or {})
        return archive, write(archive.with_name(archive.name + ".provenance.json"), receipt)

    def options(self, hosts=HOSTS, **changes):
        pairs = [self.pair(host) for host in hosts]
        values = dict(
            repository=self.repository,
            source=self.source,
            official_archive=self.official,
            producer_receipt=[receipt for _, receipt in pairs],
            archive=[archive for archive, _ in pairs],
            go=self.go,
            node=str(self.node),
            release=False,
            release_tag="",
            release_version="",
            release_channel="dev",
            reused_arm64_commit="",
            output=self.output,
        )
        values.update(changes)
        return SimpleNamespace(**values)


class Case(TempCase):
    """A temporary case whose refusals are compared by their exact reason."""

    def refused(self, reason, call, *arguments, **keywords):
        with self.assertRaises(ValueError) as caught:
            call(*arguments, **keywords)
        self.assertEqual(str(caught.exception), reason)


class WorldCase(Case):
    def setUp(self):
        super().setUp()
        self.world = World(self.tmp)

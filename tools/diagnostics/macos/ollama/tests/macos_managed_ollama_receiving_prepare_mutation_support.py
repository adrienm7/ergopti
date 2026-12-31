#!/usr/bin/env python3
# tools/diagnostics/macos/ollama/tests/macos_managed_ollama_receiving_prepare_mutation_support.py
"""Drive the whole preparation of the managed receiver over fake native peers.

The repository, private work folder, launcher, framework and archive are real
temporary files. Module loading, the wire fixture, compilation, signing, the
asset server and the runtime install are fakes: no command or server starts.
"""

import sys
import io
import json
import os
import shutil
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_managed_ollama_receiving as owner
from macos_managed_ollama_receiving_mutation_support import Temporary

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import rel, repo_root  # noqa: E402  (generated projection)

# The names older releases shipped, from the manifest of names.
FORMER = json.loads(
    (repo_root(Path(__file__).parent) / "manifest" / "products.json").read_text(encoding="utf-8")
)["products"]["app"]["former"][0]

SOURCES = f"{rel('ergoptia.macos')}/launcher/Sources/"
HEADERS = tuple(
    SOURCES + "CPOSIXCompatibility/include/" + name + ".h"
    for name in (
        "CPOSIXCompatibility",
        "OwnedProgramCompatibility",
        "LoopbackListenerCompatibility",
        "OwnedImageAliasCompatibility",
        "OwnedSuspendedImageCompatibility",
        "OwnedListenerEventCompatibility",
        "OwnedRuntimeSignatureCompatibility",
        "OwnedInstalledConfiguration",
        "OwnedChildReapingCompatibility",
        "OwnedVHDReportSocketIdentity",
    )
)
SWIFT = tuple(
    # The Swift target folder still carries the former name.
    SOURCES + FORMER["file_stem"] + "/" + name + ".swift"
    for name in (
        "ManagedHTTPWorker",
        "ManagedPACSource",
        "ManagedCertificateAuthorities",
        "_generated/ManagedBootstrapPolicy.generated",
    )
) + (f"{rel('ergoptia.macos')}/tests/support/core/native_http_fixture_main.swift",)
QUALIFICATION = f"{rel('tools', 'diagnostics')}/macos/update/macos_qualified_outgoing_worker.py"
EXCLUDED = (
    "SYSTEM_PROXY_EXCLUDED",
    "no_proxy",
    "NO_PROXY",
    "OLLAMA_MODELS",
    "OLLAMA_HOST",
    "SSL_CERT_FILE",
    "SSL_CERT_DIR",
)
COMMANDS = (
    ["/usr/bin/xcrun", "swiftc", "-parse-as-library", "main.swift"],
    ["/usr/bin/codesign", "--force", "--sign", "-", "worker"],
    ["/usr/bin/codesign", "--verify", "--strict", "worker"],
    ["/usr/bin/other", "--flag"],
)


class Socket:
    """One scripted client connection of the in-memory asset peer."""

    def __init__(self, request):
        self.request, self.sent = request, []

    def makefile(self, *_, **__):
        return io.BytesIO(self.request)

    def sendall(self, data):
        self.sent.append(bytes(data))


class World(Temporary):
    def setUp(self):
        super().setUp()
        self.repository = self.root / "repository"
        for relative in (*HEADERS, *SWIFT, QUALIFICATION):
            self.put(self.repository / relative, relative.encode())
        self.archive = self.put(self.root / "runtime.tgz", bytes(65537))
        assets = {
            "macos-arm64": {"filename": "runtime.tgz"},
            "macos-amd64": {"filename": "intel.tgz"},
        }
        self.catalogue = self.put(
            self.root / "catalogue.json", json.dumps({"assets": assets}).encode()
        )
        self.put(self.root / "framework/Versions/A/Sparkle", b"sparkle")
        (self.root / "framework/Sparkle").symlink_to("Versions/A/Sparkle")
        self.work = self.root / "work"
        self.work.mkdir()
        self.phases, self.loads, self.commands, self.servers = {}, [], [], []
        self.machine = "arm64"

    def put(self, path, data):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        return path

    def note(self, event):
        self.phases[event] = self.value.prepare_phase

    def subject(self):
        self.value = self.receiver(
            root=self.repository,
            mac=self.root / "mac",
            work=self.work,
            source_hashes={},
            fixture=None,
            outgoing_context=None,
            options=SimpleNamespace(
                launcher=self.put(self.root / "launcher", b"launcher"),
                framework=self.root / "framework",
                archive=self.archive,
                catalogue=self.catalogue,
            ),
        )
        self.value.payload = self.payload
        copy = self.value.copy_source
        self.value.copy_source = lambda *a: self.note("copy_source") or copy(*a)
        return self.value

    def payload(self, app):
        self.note("payload " + app.name)
        (app / "Contents/Resources").mkdir(parents=True)
        return app / "payload"

    def wire(self, **options):
        self.note("wire")
        self.wire_options = options
        return SimpleNamespace(
            ports={"first": 4100},
            servers=[],
            started_servers=[],
            _command=self.command,
            anchor_environment=lambda: {"ANCHOR": "owned"},
        )

    def command(self, arguments, **options):
        self.commands.append((list(arguments), self.value.prepare_phase))
        return "output"

    def build(self, binary, inputs, arguments, execute, register):
        self.note("build")
        self.built = (binary, inputs, arguments)
        self.executed = [execute(command) for command in COMMANDS]
        binary.write_bytes(b"worker")
        context = SimpleNamespace(name="context")
        register(context)
        self.registered = self.value.outgoing_context
        return context

    def load(self, name, path):
        path = Path(path)
        self.loads.append((name, path))
        self.note(path.name)
        fakes = {
            "native_http_wire_fixture.py": SimpleNamespace(WireFixture=self.wire),
            "python_network_proxy_policy.py": SimpleNamespace(
                ProxyPolicy=lambda: SimpleNamespace(
                    system_lookup_environment_exclusions=("SYSTEM_PROXY_EXCLUDED",)
                )
            ),
            "managed_ollama_runtime.py": SimpleNamespace(install=self.install),
            "ollama_bootstrap_owner.py": SimpleNamespace(BootstrapPolicy=lambda *a: a),
        }
        return fakes.get(path.name, SimpleNamespace(source=path.name))

    def install(self, deadline, retries, **options):
        self.note("install")
        self.installed = (deadline, retries, options, dict(os.environ))
        return self.root / "store/ollama"

    def registry(self, fixture):
        self.note("registry")
        return "registry"

    def server(self, address, handler):
        self.note("server")
        value = SimpleNamespace(
            address=address,
            handler=handler,
            server_address=("127.0.0.1", 5005),
            serve_forever=object(),
            daemon_threads=False,
        )
        self.servers.append(value)
        return value

    def thread(self, target, daemon):
        return SimpleNamespace(start=lambda: setattr(self, "thread_started", (target, daemon)))

    def copytree(self, *arguments, **options):
        self.note("copytree")
        return self.real_copytree(*arguments, **options)

    def prepare(self):
        value = self.subject()
        self.real_copytree = shutil.copytree
        qualified = SimpleNamespace(
            OwnedOutgoingWorkerQualification=SimpleNamespace(build=self.build)
        )
        environment = dict.fromkeys(EXCLUDED, "inherited") | {"KEPT": "yes"}
        with (
            mock.patch.dict(os.environ, environment),
            mock.patch.object(owner, "load", self.load),
            mock.patch.object(owner, "QUALIFIED", qualified),
            mock.patch.object(owner, "Registry", self.registry),
            mock.patch.object(owner.shutil, "copytree", self.copytree),
            mock.patch.object(owner.socketserver, "ThreadingTCPServer", self.server),
            mock.patch.object(owner.threading, "Thread", self.thread),
            mock.patch.object(owner.time, "monotonic", lambda: 1000.0),
            mock.patch.object(owner.os, "uname", lambda: SimpleNamespace(machine=self.machine)),
        ):
            value.prepare()
        return value


if __name__ == "__main__":
    unittest.main()

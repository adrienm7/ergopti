#!/usr/bin/env python3
# tools/diagnostics/macos/ollama/tests/macos_managed_ollama_receiving_prepare_flow_mutation_test.py
"""Pin what preparation builds, signs, serves and installs, and each checkpoint."""

import hashlib
import json
import unittest
from unittest import mock
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "launch"))
import macos_app_dirs as app_dirs

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_managed_ollama_receiving as owner
from macos_managed_ollama_receiving_prepare_mutation_support import (
    HEADERS,
    QUALIFICATION,
    SWIFT,
    Socket,
    World,
)


class Preparation(World):
    def test_each_native_step_runs_under_its_own_checkpoint(self):
        value = self.prepare()
        app = app_dirs.FOLDER_NAME
        self.assertEqual(
            self.phases,
            {
                "native_http_wire_fixture.py": "peer_load",
                "wire": "peer_acquisition",
                "registry": "peer_registry",
                "payload OwnedOutgoingHTTP.app": "payload_copy",
                "payload OwnedListenerAPI.app": "payload_copy",
                "copy_source": "outgoing_sources",
                "build": "outgoing_qualification",
                "copytree": "listener_copy",
                "python_network_proxy_policy.py": "environment",
                "managed_ollama_runtime.py": "environment",
                "server": "asset_peer",
                "install": "runtime_install",
                "native_ollama_api.py": "api_load",
                "managed_ollama_pull.py": "api_load",
                "source_alias_owner.py": "api_load",
                "suspended_image_owner.py": "api_load",
                "ollama_bootstrap_owner.py": "api_load",
            },
        )
        phases = ["outgoing_compile", "outgoing_sign", "outgoing_verify", "outgoing_command"]
        self.assertEqual([phase for _, phase in self.commands[:4]], phases)
        self.assertEqual(self.executed, ["output"] * 4)
        api = str(value.api_app / "Contents/MacOS" / app)
        self.assertEqual(
            self.commands[4:],
            [
                (["/usr/bin/codesign", "--force", "--sign", "-", api], "listener_sign"),
                (["/usr/bin/codesign", "--verify", "--strict", api], "listener_verify"),
            ],
        )
        self.assertEqual(value.prepare_phase, "complete")

    def test_the_private_peers_and_modules_are_the_declared_ones(self):
        value = self.prepare()
        self.assertEqual(self.wire_options["native"], True)
        self.assertEqual(value.registry, "registry")
        self.assertEqual(value.http_app, self.work / "OwnedOutgoingHTTP.app")
        self.assertEqual(value.api_app, self.work / "OwnedListenerAPI.app")
        self.assertEqual(value.http_payload, value.http_app / "payload")
        self.assertEqual(value.api_payload, value.api_app / "payload")
        names = [name for name, _ in self.loads]
        self.assertTrue(all(names))
        self.assertEqual(len(set(names)), len(names))
        http, api = value.http_payload, value.api_payload
        self.assertEqual(
            [path for _, path in self.loads],
            [
                self.root / "mac/tests/support/core/native_http_wire_fixture.py",
                http / "common/core/network/adapters/python_network_proxy_policy.py",
                http / "macos/ai/engine/ollama/managed_ollama_runtime.py",
                api / "macos/core/network/adapters/native_ollama_api.py",
                api / "common/ai/adapters/python/managed_ollama_pull.py",
                http / "macos/ai/adapters/source_alias_owner.py",
                http / "macos/ai/adapters/suspended_image_owner.py",
                http / "macos/ai/adapters/ollama_bootstrap_owner.py",
            ],
        )
        self.assertEqual(
            value.bootstrap_policy[0], http / "common/ai/data/managed_ollama_bootstrap.json"
        )

    def test_the_qualified_worker_is_built_from_hash_bound_copies(self):
        value = self.prepare()
        binary, inputs, _ = self.built
        self.assertEqual(binary.parent, value.http_app / "Contents/MacOS")
        self.assertEqual(value.outgoing_context.name, "context")
        self.assertIs(self.registered, value.outgoing_context)
        compatibility = self.work / "CPOSIXCompatibility"
        module_map = compatibility / "module.modulemap"
        self.assertEqual(inputs[-1], (module_map, module_map, owner.digest(module_map)))
        self.assertEqual(
            [(source, frozen) for source, _, frozen in inputs[:-1]],
            [
                (self.repository / name, hashlib.sha256(name.encode()).hexdigest())
                for name in (*HEADERS, *SWIFT)
            ],
        )

    def test_the_listener_package_is_copied_with_its_links_and_private_home(self):
        value = self.prepare()
        binary = value.api_app / "Contents/MacOS" / app_dirs.FOLDER_NAME
        self.assertEqual(binary.read_bytes(), b"launcher")
        framework = value.api_app / "Contents/Frameworks/Sparkle.framework"
        self.assertTrue((framework / "Sparkle").is_symlink())
        self.assertEqual((framework / "Sparkle").read_bytes(), b"sparkle")
        self.assertEqual(value.home, self.work / "home")
        self.assertEqual(value.home.stat().st_mode & 0o777, 0o700)

    def test_children_see_no_inherited_proxy_or_model_settings(self):
        value = self.prepare()
        self.assertEqual(value.clean["HOME"], str(value.home))
        self.assertEqual(value.clean["KEPT"], "yes")
        self.assertEqual(value.clean["ANCHOR"], "owned")
        for name in (
            "SYSTEM_PROXY_EXCLUDED",
            "no_proxy",
            "NO_PROXY",
            "OLLAMA_MODELS",
            "OLLAMA_HOST",
            "SSL_CERT_FILE",
            "SSL_CERT_DIR",
        ):
            self.assertNotIn(name, value.clean)
            self.assertNotIn(name, self.installed[3])
        for environment, app in (
            (value.http_environment, value.http_app),
            (value.api_environment, value.api_app),
        ):
            binary = app / "Contents/MacOS" / app_dirs.FOLDER_NAME
            self.assertEqual(environment["ERGOPTI_LAUNCHER_EXECUTABLE"], str(binary))
        self.assertEqual(self.installed[3], value.http_environment)
        self.assertEqual(
            value.settings, value.http_app / "Contents/Resources/fixture-proxy-settings.json"
        )
        self.assertEqual(
            json.loads(value.settings.read_bytes()),
            {"HTTPSEnable": 1, "HTTPSProxy": "127.0.0.1", "HTTPSPort": 4100},
        )

    def test_the_runtime_is_installed_from_the_private_asset_peer(self):
        value = self.prepare()
        (server,) = self.servers
        self.assertEqual(server.address, ("127.0.0.1", 0))
        self.assertIs(server.daemon_threads, True)
        self.assertEqual(self.thread_started, (server.serve_forever, True))
        self.assertEqual(value.fixture.servers, [server])
        self.assertEqual(value.fixture.started_servers, [server])
        deadline, retries, options, _ = self.installed
        self.assertEqual((deadline, retries), (1600.0, 60))
        self.assertEqual(
            options,
            {
                "fixture_url": "http://127.0.0.1:5005/runtime.tgz",
                "connect_timeout": 30,
                "minimum_bytes_per_second": 1024,
            },
        )
        self.assertEqual(value.binary, self.root / "store/ollama")

    def test_the_receipt_binds_every_artifact(self):
        value = self.prepare()

        def sha(data):
            return hashlib.sha256(data).hexdigest()

        self.assertEqual(value.receipt["asset_sha256"], sha(bytes(65537)))
        self.assertEqual(value.receipt["catalogue_sha256"], sha(self.catalogue.read_bytes()))
        self.assertEqual(value.receipt["outgoing_worker_sha256"], sha(b"worker"))
        self.assertEqual(value.receipt["listener_worker_sha256"], sha(b"launcher"))
        self.assertIs(value.receipt["source_hashes"], value.source_hashes)
        self.assertEqual(value.source_hashes[QUALIFICATION], sha(QUALIFICATION.encode()))


class AssetPeer(World):
    def answer(self, request):
        self.prepare()
        connection = Socket(request)
        self.servers[0].handler(connection, ("127.0.0.1", 1), self.servers[0])
        return connection.sent

    def test_the_archive_is_served_once_in_bounded_chunks(self):
        request = b"GET /runtime.tgz HTTP/1.1\r\nHost: x\r\n\r\n"
        sent = self.answer(request * 2)
        head, chunks = sent[0], sent[1:]
        self.assertTrue(head.startswith(b"HTTP/1.0 200 "))
        self.assertIn(b"\r\nContent-Length: 65537\r\n", head)
        self.assertIn(b"\r\nConnection: close\r\n", head)
        self.assertEqual([len(chunk) for chunk in chunks], [65536, 1])

    def test_any_other_path_is_absent(self):
        sent = self.answer(b"GET /other.tgz HTTP/1.1\r\nHost: x\r\n\r\n")
        self.assertTrue(sent[0].startswith(b"HTTP/1.0 404 "))
        self.assertNotIn(bytes(16), b"".join(sent))


class Refusals(World):
    def test_a_second_preparation_is_refused_before_any_peer(self):
        for name in ("fixture", "outgoing_context"):
            value = self.subject()
            setattr(value, name, object())
            with self.subTest(owned=name), mock.patch.object(owner, "load", self.load):
                self.refuses("actual_receiver_duplicate_prepare", value.prepare)
            self.assertEqual(value.prepare_phase, "receiver_admission")
        self.assertEqual(self.loads, [])

    def test_the_archive_must_be_the_catalogue_asset_of_this_processor(self):
        self.machine = "x86_64"
        self.refuses("actual_archive_name", self.prepare)
        self.assertEqual(self.value.prepare_phase, "archive_admission")
        self.assertEqual(self.servers, [])


class MissingArchive(World):
    def test_a_missing_archive_stops_before_the_asset_peer(self):
        self.archive = self.root / "runtime.tgz"
        self.archive.unlink()
        with self.assertRaises(FileNotFoundError):
            self.prepare()
        self.assertEqual(self.servers, [])


class IntelHost(World):
    def test_an_intel_host_takes_the_amd64_asset(self):
        self.machine = "x86_64"
        self.archive = self.put(self.root / "intel.tgz", b"intel")
        self.assertEqual(self.prepare().prepare_phase, "complete")


if __name__ == "__main__":
    unittest.main()

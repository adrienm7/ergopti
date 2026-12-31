# tools/diagnostics/macos/ollama/tests/macos_managed_ollama_receiving_test.py
"""Actual portable TLS registry peers; no native daemon or PAC credit."""

import ast
import contextlib
import hashlib
import http.client
import importlib.util
import io
import ipaddress
import json
import os
import re
from pathlib import Path
import shutil
import signal
import ssl
import unittest
import tempfile
import tomllib
from types import SimpleNamespace
from unittest.mock import Mock, patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (the generated path projection)

# The owners under test refuse files their group can write, which an ordinary
# Ubuntu account creates by default (umask 002). A Mac account does not.
os.umask(0o022)

ROOT = Path(os.environ.get("ERGOPTI_RECEIVING_REPOSITORY", Path(__file__).resolve().parents[5]))


def load(name, path):
    specification = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(specification)
    specification.loader.exec_module(module)
    return module


RECEIVING = load(
    "registry_receiving", Path(__file__).parents[1] / "macos_managed_ollama_receiving.py"
)
WIRE = load(
    "registry_wire",
    ROOT / "apps/ergoptia/src/macos/tests/support/core/native_http_wire_fixture.py",
)
MODEL = load("registry_model", ROOT / "tools/diagnostics/macos/ollama/ollama_native_tiny_gguf.py")


class StandaloneCompilerControls(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        # The qualification refuses a source its group can write. A checkout made
        # under umask 002, the default of an ordinary Ubuntu account, holds only such
        # files, so the sources are copied with the rights a release Mac gives them.
        self.sources = Path(temporary.name).resolve() / "repository"
        macos = "apps/ergoptia/src/macos"
        for relative in (
            f"{macos}/launcher/Sources",
            f"{macos}/tests/support/core/native_http_fixture_main.swift",
        ):
            original, private = ROOT / relative, self.sources / relative
            private.parent.mkdir(parents=True, exist_ok=True)
            if original.is_dir():
                shutil.copytree(original, private, copy_function=shutil.copyfile)
            else:
                shutil.copyfile(original, private)
        self.subject = RECEIVING.Receiver.__new__(RECEIVING.Receiver)
        self.subject.root = self.sources
        self.subject.mac = self.sources / macos
        self.subject.work = Path(temporary.name) / "work"
        self.subject.work.mkdir()
        self.subject.source_hashes = {}
        self.subject.payload = Mock(return_value=self.subject.work / "payload")
        self.fixture = SimpleNamespace(_command=Mock())
        self.wire = SimpleNamespace(WireFixture=Mock(return_value=self.fixture))

    def test_exact_public_headers_and_system_framework_at_compiler_boundary(self):
        class CompilerBoundary(Exception):
            pass

        def inspect(arguments, *, timeout):
            self.assertEqual(timeout, 90)
            self.assertEqual(arguments[:3], ["/usr/bin/xcrun", "swiftc", "-parse-as-library"])
            self.assertIn("-I", arguments)
            module = Path(arguments[arguments.index("-I") + 1])
            self.assertEqual(module, self.subject.work / "CPOSIXCompatibility")
            self.assertEqual(module.stat().st_mode & 0o777, 0o700)
            self.assertEqual(
                (module / "module.modulemap").read_text(),
                "module CPOSIXCompatibility {\n"
                '  umbrella header "CPOSIXCompatibility.h"\n'
                "  export *\n}\n",
            )
            for name in [
                "CPOSIXCompatibility.h",
                "OwnedProgramCompatibility.h",
                "LoopbackListenerCompatibility.h",
                "OwnedImageAliasCompatibility.h",
                "OwnedSuspendedImageCompatibility.h",
                "OwnedListenerEventCompatibility.h",
                "OwnedRuntimeSignatureCompatibility.h",
                "OwnedInstalledConfiguration.h",
                "OwnedChildReapingCompatibility.h",
                "OwnedVHDReportSocketIdentity.h",
            ]:
                relative = (
                    "apps/ergoptia/src/macos/launcher/Sources/CPOSIXCompatibility/include/" + name
                )
                self.assertTrue((module / name).is_file(), name)
                original = (self.sources / relative).read_bytes()
                self.assertEqual((module / name).read_bytes(), original)
                self.assertEqual(
                    self.subject.source_hashes[relative],
                    hashlib.sha256(original).hexdigest(),
                )
            self.assertEqual(
                {path.name for path in module.glob("*.h")},
                {
                    "CPOSIXCompatibility.h",
                    "OwnedProgramCompatibility.h",
                    "LoopbackListenerCompatibility.h",
                    "OwnedImageAliasCompatibility.h",
                    "OwnedSuspendedImageCompatibility.h",
                    "OwnedListenerEventCompatibility.h",
                    "OwnedRuntimeSignatureCompatibility.h",
                    "OwnedInstalledConfiguration.h",
                    "OwnedChildReapingCompatibility.h",
                    "OwnedVHDReportSocketIdentity.h",
                },
            )
            self.assertIn(
                '#include "OwnedListenerEventCompatibility.h"',
                (module / "CPOSIXCompatibility.h").read_text(),
            )
            for header in module.glob("*.h"):
                for required in re.findall(
                    rb'^\s*#\s*include\s*"([^"\r\n]+)"', header.read_bytes(), re.MULTILINE
                ):
                    self.assertTrue((module / required.decode("ascii")).is_file())
            retained = {
                str(path): (descriptor, expected)
                for path, descriptor, _, expected in self.subject.outgoing_context._inputs
            }
            for name in (
                "CPOSIXCompatibility.h",
                "OwnedProgramCompatibility.h",
                "LoopbackListenerCompatibility.h",
                "OwnedImageAliasCompatibility.h",
                "OwnedSuspendedImageCompatibility.h",
                "OwnedListenerEventCompatibility.h",
                "OwnedRuntimeSignatureCompatibility.h",
                "OwnedInstalledConfiguration.h",
                "OwnedChildReapingCompatibility.h",
                "OwnedVHDReportSocketIdentity.h",
            ):
                original = (
                    self.sources
                    / "apps/ergoptia/src/macos/launcher/Sources/CPOSIXCompatibility/include"
                    / name
                )
                for path in (original, module / name):
                    self.assertIn(str(path), retained)
                    descriptor, expected = retained[str(path)]
                    self.assertEqual(expected, hashlib.sha256(path.read_bytes()).hexdigest())
                    self.assertEqual(os.fstat(descriptor).st_ino, path.stat().st_ino)
                    self.assertFalse(os.get_inheritable(descriptor))
                    self.assertEqual(
                        os.pread(descriptor, path.stat().st_size, 0), path.read_bytes()
                    )
            self.assertEqual(arguments[arguments.index("-framework") + 1], "SystemConfiguration")
            raise CompilerBoundary()

        self.fixture._command.side_effect = inspect
        with (
            patch.object(RECEIVING, "load", return_value=self.wire),
            patch.object(RECEIVING, "Registry"),
            self.assertRaises(CompilerBoundary),
        ):
            self.subject.prepare()
        self.fixture._command.assert_called_once()

    def test_bootstrap_dependencies_are_original_retained_compiler_inputs(self):
        class CompilerBoundary(Exception):
            pass

        def inspect(arguments, *, timeout):
            self.assertEqual(timeout, 90)
            context = self.subject.outgoing_context
            retained = {str(path): (fd, expected) for path, fd, _, expected in context._inputs}
            for name in (
                "ManagedCertificateAuthorities.swift",
                "_generated/ManagedBootstrapPolicy.generated.swift",
            ):
                relative = "apps/ergoptia/src/macos/launcher/Sources/ErgoptiPlus/" + name
                original = self.sources / relative
                copied = self.subject.work / Path(name).name
                expected = hashlib.sha256(original.read_bytes()).hexdigest()
                self.assertIn(str(copied), arguments)
                self.assertEqual(copied.read_bytes(), original.read_bytes())
                self.assertEqual(self.subject.source_hashes[relative], expected)
                for path in (original, copied):
                    descriptor, frozen = retained[str(path)]
                    self.assertEqual(frozen, expected)
                    self.assertEqual(os.fstat(descriptor).st_ino, path.stat().st_ino)
                    self.assertFalse(os.get_inheritable(descriptor))
                    self.assertEqual(
                        os.pread(descriptor, path.stat().st_size, 0), path.read_bytes()
                    )
            raise CompilerBoundary()

        self.fixture._command.side_effect = inspect
        with (
            patch.object(RECEIVING, "load", return_value=self.wire),
            patch.object(RECEIVING, "Registry"),
            self.assertRaises(CompilerBoundary),
        ):
            self.subject.prepare()
        self.fixture._command.assert_called_once()
        self.assertEqual(self.subject.outgoing_context._inputs, [])

    def test_changed_bootstrap_dependency_refuses_before_compiler(self):
        original_copy = self.subject.copy_source

        def mutate(relative, destination):
            original_copy(relative, destination)
            if relative.endswith("/ManagedCertificateAuthorities.swift"):
                destination.write_bytes(b"foreign certificate policy")

        def compiler_must_not_run(*arguments, **options):
            raise AssertionError("changed bootstrap dependency reached compiler")

        self.subject.copy_source = mutate
        self.fixture._command.side_effect = compiler_must_not_run
        with (
            patch.object(RECEIVING, "load", return_value=self.wire),
            patch.object(RECEIVING, "Registry"),
            self.assertRaisesRegex(RECEIVING.QUALIFIED.QualificationRefusal, "source"),
        ):
            self.subject.prepare()
        self.fixture._command.assert_not_called()
        self.assertEqual(self.subject.outgoing_context._inputs, [])

    def test_changed_public_header_copy_refuses_before_compiler(self):
        original_copy = self.subject.copy_source

        def mutate(relative, destination):
            original_copy(relative, destination)
            if relative.endswith("/CPOSIXCompatibility.h"):
                destination.write_bytes(b"foreign declarations")

        self.subject.copy_source = mutate
        with (
            patch.object(RECEIVING, "load", return_value=self.wire),
            patch.object(RECEIVING, "Registry"),
            self.assertRaisesRegex(RuntimeError, "compatibility_source_copy"),
        ):
            self.subject.prepare()
        self.fixture._command.assert_not_called()

    def test_original_compiler_exception_leaves_exact_prepare_checkpoint(self):
        class CompilerBoundary(Exception):
            pass

        primary = CompilerBoundary("private compiler text must not be projected")
        self.fixture._command.side_effect = primary
        with (
            patch.object(RECEIVING, "load", return_value=self.wire),
            patch.object(RECEIVING, "Registry"),
        ):
            with self.assertRaises(CompilerBoundary) as raised:
                self.subject.prepare()
        self.assertIs(raised.exception, primary)
        self.assertEqual(self.subject.prepare_phase, "outgoing_compile")
        self.fixture._command.assert_called_once()
        self.assertEqual(self.fixture._command.call_args.kwargs, {"timeout": 90})
        self.assertEqual(self.subject.outgoing_context._inputs, [])


class RetainedSourceControls(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.binary = self.root / "ollama"
        self.binary.write_bytes(b"independent source bytes; filesystem policy only")
        self.binary.chmod(0o755)
        observed = self.binary.stat()
        self.session = {
            "version": 1,
            "token": "a" * 64,
            "port": "11434",
            "source_commit": "b" * 40,
            "asset_sha256": "c" * 64,
            "binary_sha256": hashlib.sha256(self.binary.read_bytes()).hexdigest(),
            "device": str(observed.st_dev),
            "inode": str(observed.st_ino),
        }

    def test_actual_readonly_descriptor_and_hash_preserve_exec_offset(self):
        descriptor = RECEIVING.retained_source(self.binary, self.session)
        try:
            RECEIVING.check_retained_source(self.binary, descriptor, self.session)
            self.assertEqual(os.lseek(descriptor, 0, os.SEEK_CUR), 0)
            self.assertEqual(os.pread(descriptor, 11, 0), b"independent")
            with self.assertRaises(OSError):
                os.write(descriptor, b"changed")
        finally:
            os.close(descriptor)

    def test_pre_exec_changed_pathname_refuses_before_private_env_dispatch(self):
        groups = SimpleNamespace(acquire_owned=Mock())
        subject = RECEIVING.Receiver.__new__(RECEIVING.Receiver)
        subject.binary = self.binary
        subject.work = self.root
        subject.http_environment = {}
        subject.http_payload = self.root
        subject.options = SimpleNamespace(profile="pac-inline")
        subject.daemon = None
        subject.receipt = {}
        subject.fixture = SimpleNamespace(groups=groups, native_groups=object())
        session_path = self.root / "private-session.json"

        def create_session(deadline, port):
            session_path.write_text(json.dumps(self.session | {"port": str(port)}))
            self.binary.unlink()
            self.binary.write_bytes(b"foreign pathname replacement")
            self.binary.chmod(0o755)
            return session_path

        subject.runtime = SimpleNamespace(
            create_session=create_session,
            POLICY=load(
                "source_receiving_policy",
                ROOT / rel("ai", "adapters/python/managed_ollama_runtime.py"),
            ),
        )

        def make_empty_session(deadline, port):
            path = create_session(deadline, port)
            return SimpleNamespace(
                path=path,
                data=self.session | {"port": str(port)},
                retire=lambda: None,
            )

        subject.make_empty_session = make_empty_session
        original_descriptor = os.open(self.binary, os.O_RDONLY)
        try:
            with self.assertRaisesRegex(RuntimeError, "actual_retained_source_identity"):
                subject.start()
            groups.acquire_owned.assert_not_called()
            self.assertEqual(self.binary.read_bytes(), b"foreign pathname replacement")
        finally:
            subject.stop()
            os.close(original_descriptor)

    def test_held_descriptor_refuses_changed_path_and_changed_bytes(self):
        descriptor = RECEIVING.retained_source(self.binary, self.session)
        try:
            self.binary.write_bytes(b"changed in place")
            with self.assertRaisesRegex(RuntimeError, "actual_retained_source_bytes"):
                RECEIVING.check_retained_source(self.binary, descriptor, self.session)
            self.binary.unlink()
            self.binary.write_bytes(b"foreign replacement")
            self.binary.chmod(0o755)
            with self.assertRaisesRegex(RuntimeError, "actual_retained_source_identity"):
                RECEIVING.check_retained_source(self.binary, descriptor, self.session)
        finally:
            os.close(descriptor)

    def test_duplicate_start_cannot_overwrite_live_session_or_source_owner(self):
        subject = RECEIVING.Receiver.__new__(RECEIVING.Receiver)
        live = SimpleNamespace(physically_retired=False)
        subject.daemon = live
        subject.make_empty_session = Mock()
        old_session = SimpleNamespace(path=self.root / "existing-session")
        subject.session_owner = old_session
        descriptor = os.open(self.binary, os.O_RDONLY)
        subject.binary_descriptor = descriptor
        try:
            with self.assertRaisesRegex(RuntimeError, "actual_receiver_start_state"):
                subject.start()
            subject.make_empty_session.assert_not_called()
            self.assertIs(subject.session_owner, old_session)
            self.assertIs(subject.daemon, live)
            self.assertEqual(subject.binary_descriptor, descriptor)
            self.assertIsNotNone(os.fstat(descriptor))
        finally:
            os.close(descriptor)

    def test_real_source_close_sigint_keeps_debt_without_closing_reused_fd(self):
        subject = RECEIVING.Receiver.__new__(RECEIVING.Receiver)
        subject.daemon = None
        descriptor = os.open(self.binary, os.O_RDONLY)
        subject.binary_descriptor = descriptor
        actual_close = os.close
        reused = None

        def interrupted(value):
            nonlocal reused
            actual_close(value)
            reused = os.open(self.binary, os.O_RDONLY)
            self.assertEqual(reused, value)
            signal.raise_signal(signal.SIGINT)

        try:
            with patch.object(RECEIVING.os, "close", side_effect=interrupted):
                with self.assertRaisesRegex(RuntimeError, "actual_source_close_debt"):
                    subject.stop()
            self.assertIsNone(subject.binary_descriptor)
            self.assertIsInstance(subject._source_close_debt, KeyboardInterrupt)
            self.assertIsNotNone(os.fstat(reused))
            with self.assertRaisesRegex(RuntimeError, "actual_source_close_debt"):
                subject.stop()
            self.assertIsNotNone(os.fstat(reused))
        finally:
            if reused is not None:
                actual_close(reused)


class BoundAliasOwnerControls(unittest.TestCase):
    def setUp(self):
        self.api = SimpleNamespace(discover=Mock(), open_request=Mock())
        self.expected = {
            "pid": 123,
            "uid": os.geteuid(),
            "start_seconds": "100",
            "start_microseconds": "250",
            "device": "1",
            "inode": "9007199254740993",
        }
        self.proof = {"version": 1, "nonce": "a" * 32}
        self.ports = RECEIVING.BoundAliasPorts(self.api, self.proof, self.expected)

    def test_zero_byte_discovery_binds_exact_acquired_child_before_hmac(self):
        self.api.discover.return_value = dict(self.expected)
        observed = self.ports.discover("/owned/ollama", "1", "9007199254740993", 11434, 5, 60)
        self.assertEqual(observed, self.expected)
        self.api.discover.assert_called_once_with(
            "/owned/ollama",
            "1",
            "9007199254740993",
            11434,
            5,
            60,
            source_alias=self.proof,
        )
        self.api.open_request.assert_not_called()

    def test_foreign_daemon_with_same_catalogue_inode_refuses_before_secret_request(self):
        self.api.discover.return_value = self.expected | {"pid": 124}
        with self.assertRaisesRegex(RuntimeError, "actual_acquired_daemon_listener"):
            self.ports.discover("/owned/ollama", "1", "9007199254740993", 11434, 5, 60)
        self.api.open_request.assert_not_called()

    def test_private_api_request_cannot_replace_original_child_start_tuple(self):
        with self.assertRaisesRegex(RuntimeError, "actual_acquired_daemon_listener"):
            self.ports.open_request(
                "/owned/ollama",
                "1",
                "9007199254740993",
                11434,
                self.expected | {"start_seconds": "101"},
                "GET",
                "/admission",
                [],
                "",
                5,
                60,
            )
        self.api.open_request.assert_not_called()


class ActualPeerReceiving(unittest.TestCase):
    def setUp(self):
        # The same origin shape as the native receiver, so these peers prove
        # its PAC, redirect and TLS routing for an IP-literal registry.
        self.fixture = WIRE.WireFixture(native=False, origin_address=RECEIVING.REGISTRY_ADDRESS)
        self.addCleanup(self.fixture.close)
        self.registry = RECEIVING.Registry(self.fixture)
        self.model = MODEL.model_bytes()
        self.assertEqual(
            hashlib.sha256(self.model).hexdigest(),
            "a85aba87b0e9e724d0b499d12d4dcb9fd2ede378c96ffad75a70a919f2c00c0a",
        )
        self.model_digest = "sha256:" + hashlib.sha256(self.model).hexdigest()
        self.config = b'{"architecture":"llama"}'
        config_digest = "sha256:" + hashlib.sha256(self.config).hexdigest()
        self.manifest = json.dumps(
            {
                "schemaVersion": 2,
                "mediaType": "application/vnd.docker.distribution.manifest.v2+json",
                "config": {
                    "mediaType": "application/vnd.docker.container.image.v1+json",
                    "digest": config_digest,
                    "size": len(self.config),
                },
                "layers": [
                    {
                        "mediaType": "application/vnd.ollama.image.model",
                        "digest": self.model_digest,
                        "size": len(self.model),
                    }
                ],
            }
        ).encode()
        self.registry.set_model(
            self.manifest, {self.model_digest: self.model, config_digest: self.config}
        )
        self.context = ssl.create_default_context(cafile=str(self.fixture.ca))

    def connect(self):
        connection = http.client.HTTPSConnection(
            "127.0.0.1", self.fixture.origin_port, context=self.context, timeout=3
        )
        self.addCleanup(connection.close)
        return connection

    def test_actual_redirect_retains_literal_full_path_and_query_and_exact_manifest(self):
        connection = self.connect()
        path = "/v2/library/native-pulled/manifests/latest"
        connection.request("GET", path)
        response = connection.getresponse()
        self.assertEqual(response.status, 302)
        self.assertEqual(
            response.getheader("Location"),
            f"https://{self.fixture.host}:{self.fixture.origin_port}{path}?native=manifest",
        )
        self.assertEqual(response.read(), b"")
        connection.request("GET", path + "?native=manifest")
        response = connection.getresponse()
        self.assertEqual(response.status, 200)
        self.assertEqual(response.read(), self.manifest)

    def test_actual_head_range_size_digest_and_location_use_real_blob_bytes(self):
        connection = self.connect()
        path = "/v2/library/native-pulled/blobs/" + self.model_digest
        connection.request("HEAD", path)
        response = connection.getresponse()
        self.assertEqual(response.status, 200)
        self.assertEqual(response.getheader("Content-Length"), "51072")
        self.assertEqual(response.read(), b"")
        connection.request("GET", path + "?native=blob", headers={"Range": "bytes=2-17"})
        response = connection.getresponse()
        self.assertEqual(response.status, 206)
        self.assertEqual(response.getheader("Content-Range"), "bytes 2-17/51072")
        self.assertEqual(response.read(), self.model[2:18])

    def test_cancelled_actual_tls_body_reports_eof_and_zero_socket_debt(self):
        connection = self.connect()
        path = "/v2/library/native-cancel/blobs/" + self.registry.held_digest + "?native=blob"
        connection.request("GET", path, headers={"Range": "bytes=0-51071"})
        response = connection.getresponse()
        self.assertEqual(response.status, 206)
        self.assertEqual(len(response.read(1024)), 1024)
        response.close()
        connection.close()
        snapshot = self.fixture.stats()
        self.assertEqual(snapshot["active"], 0)
        self.assertIn({"event": "held_closed", "closed": True}, snapshot["records"])

    def test_pac_discriminates_initial_manifest_redirect_and_blob_full_urls(self):
        pac = self.registry.pac()
        base = f"https://{self.fixture.host}:{self.fixture.origin_port}"
        manifest = "/v2/library/native-pulled/manifests/latest"
        self.assertIn(
            "if (url == "
            + json.dumps(base + manifest)
            + ") return "
            + json.dumps(f"PROXY 127.0.0.1:{self.fixture.ports['first']}"),
            pac,
        )
        self.assertIn(
            "if (url == "
            + json.dumps(base + manifest + "?native=manifest")
            + ") return "
            + json.dumps(f"PROXY 127.0.0.1:{self.fixture.ports['second']}"),
            pac,
        )
        self.assertIn(
            f"PROXY 127.0.0.1:{self.fixture.ports['refused']}; PROXY 127.0.0.1:{self.fixture.ports['second']}",
            pac,
        )
        self.assertNotIn("FindProxyForURL(url, host) { return", pac)


class FatalFailureObservationControls(unittest.TestCase):
    def run_main(self, primary=None, cleanup=None, step="outgoing_compile"):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        output = Path(temporary.name)
        calls = []
        owner = SimpleNamespace(output=output, stage="prepare", prepare_phase=step, receipt={})

        def run():
            calls.append("run")
            if primary is not None:
                raise primary

        def close():
            calls.append("close")
            if cleanup is not None:
                raise cleanup

        owner.run, owner.close = run, close
        arguments = [
            "native-receiving",
            "--archive",
            "private-archive",
            "--catalogue",
            "private-catalogue",
            "--launcher",
            "private-launcher",
            "--framework",
            "private-framework",
            "--output",
            str(output),
            "--profile",
            "pac-inline",
        ]
        with (
            patch.object(RECEIVING.sys, "argv", arguments),
            patch.object(RECEIVING.sys, "platform", "darwin"),
        ):
            with patch.object(RECEIVING, "Receiver", return_value=owner) as constructor:
                status = RECEIVING.main()
        constructor.assert_called_once()
        self.assertEqual(calls, ["run", "close"])
        result = json.loads((output / "native-receiving.json").read_text())
        return status, result

    def test_primary_and_cleanup_failures_remain_independent_and_fatal(self):
        status, result = self.run_main(
            RuntimeError("actual_native_command"),
            RECEIVING.QUALIFIED.QualificationRefusal("cleanup"),
        )
        self.assertEqual(status, 1)
        self.assertIs(result["success"], False)
        self.assertEqual(result["reason"], "native_receiving_cleanup_failed")
        self.assertEqual(result["failed_stage"], "prepare")
        self.assertEqual(result["prepare_phase"], "outgoing_compile")
        self.assertEqual(
            result["primary_failure"], {"family": "receiver", "code": "actual_native_command"}
        )
        self.assertEqual(result["cleanup_failure"], {"family": "qualification", "code": "cleanup"})

    def test_primary_only_keeps_original_failure_reason(self):
        status, result = self.run_main(RuntimeError("compatibility_source_copy"))
        self.assertEqual(status, 1)
        self.assertIs(result["success"], False)
        self.assertEqual(result["reason"], "native_receiving_failed")
        self.assertEqual(
            result["primary_failure"], {"family": "receiver", "code": "compatibility_source_copy"}
        )
        self.assertNotIn("cleanup_failure", result)

    def test_failure_prints_only_the_closed_fields_to_the_job_log(self):
        stderr = io.StringIO()
        with contextlib.redirect_stderr(stderr):
            status, result = self.run_main(
                cleanup=PermissionError(13, "private-message", "/private/key-path")
            )
        self.assertEqual(status, 1)
        line = stderr.getvalue()
        self.assertTrue(line.startswith("native model receiving refused: "), line)
        printed = json.loads(line.split(": ", 1)[1])
        self.assertEqual(printed["reason"], result["reason"])
        self.assertEqual(printed["cleanup_failure"], {"family": "os", "code": "permission"})
        self.assertEqual(printed["profile"], "pac-inline")
        self.assertNotIn("private", line)

    def test_cleanup_only_reports_closed_os_code_without_private_filename(self):
        status, result = self.run_main(
            cleanup=PermissionError(13, "private-message", "/private/key-path")
        )
        self.assertEqual(status, 1)
        self.assertIs(result["success"], False)
        self.assertEqual(result["reason"], "native_receiving_cleanup_failed")
        self.assertNotIn("primary_failure", result)
        self.assertNotIn("prepare_phase", result)
        self.assertEqual(result["cleanup_failure"], {"family": "os", "code": "permission"})
        self.assertNotIn("private", json.dumps(result))

    def test_raw_messages_foreign_types_and_raw_stage_never_reach_receipt(self):
        class Foreign(RuntimeError):
            def __str__(self):
                raise AssertionError("foreign exception text was accessed")

        for primary, expected in [
            (Foreign("actual_native_command"), {"family": "unknown", "code": "unknown"}),
            (
                RECEIVING.subprocess.TimeoutExpired(["private-key", "secret"], 15),
                {"family": "command", "code": "deadline"},
            ),
            (
                RECEIVING.subprocess.CalledProcessError(
                    1, ["private-key", "secret"], output=b"private"
                ),
                {"family": "command", "code": "refused"},
            ),
            (
                RuntimeError("private-key /path?token=secret"),
                {"family": "receiver", "code": "unknown"},
            ),
            (
                RuntimeError("actual_native_command", "secret"),
                {"family": "receiver", "code": "unknown"},
            ),
            (
                RECEIVING.QUALIFIED.QualificationRefusal("private-key"),
                {"family": "qualification", "code": "unknown"},
            ),
        ]:
            with self.subTest(kind=type(primary).__name__):
                status, result = self.run_main(primary, step="/private/secret-stage")
                self.assertEqual(status, 1)
                observed = result["primary_failure"]
                self.assertEqual({key: observed[key] for key in expected}, expected)
                self.assertNotIn("exception_class", observed)
                self.assertEqual("lines" in observed, expected["family"] == "unknown")
                self.assertEqual(result["prepare_phase"], "unknown")
                self.assertNotIn("secret", json.dumps(result))
                self.assertNotIn("private", json.dumps(result))

    def test_an_unlisted_standard_failure_names_its_class_and_its_lines(self):
        # CI run 51293646805 ended the pull stage with a bare "unknown".
        failure = RECEIVING.http.client.BadStatusLine("private status line")
        status, result = self.run_main(failure)
        self.assertEqual(status, 1)
        observed = result["primary_failure"]
        self.assertEqual(observed["family"], "unknown")
        self.assertEqual(observed["exception_class"], "BadStatusLine")
        source = Path(RECEIVING.__file__).read_text(encoding="utf-8").splitlines()
        self.assertEqual([source[line - 1].strip() for line in observed["lines"]], ["owner.run()"])
        self.assertNotIn("private", json.dumps(result))

    def test_wrapped_qualification_and_cancellation_have_closed_facts(self):
        primary = RECEIVING.QUALIFIED.QualificationRefusal(
            "operation",
            primary=RuntimeError("actual_native_command"),
            cleanup=OSError(5, "private cleanup errno text"),
        )
        status, result = self.run_main(primary, KeyboardInterrupt("private-cancel-text"))
        self.assertEqual(status, 1)
        self.assertEqual(
            result["primary_failure"],
            {
                "family": "qualification",
                "code": "operation",
                "operation_primary": {"family": "receiver", "code": "actual_native_command"},
                "operation_cleanup": {"family": "os", "code": "unknown"},
            },
        )
        self.assertEqual(
            result["cleanup_failure"], {"family": "cancellation", "code": "interrupted"}
        )
        self.assertNotIn("private", json.dumps(result))

    def test_success_keeps_original_complete_verdict_and_no_failure_fields(self):
        status, result = self.run_main()
        self.assertEqual(status, 0)
        self.assertIs(result["success"], True)
        self.assertEqual(result["reason"], "complete")
        self.assertNotIn("primary_failure", result)
        self.assertNotIn("cleanup_failure", result)
        self.assertNotIn("prepare_phase", result)


class PayloadDependencyControls(unittest.TestCase):
    def test_the_payload_installer_reads_its_free_space_margin(self):
        # CI run 44983580030 refused prepare/runtime_install with os/missing:
        # the payload lacked the registry the installer reads before download.
        with tempfile.TemporaryDirectory(prefix="ergopti-ollama-payload-") as directory:
            root = Path(directory)
            subject = RECEIVING.Receiver.__new__(RECEIVING.Receiver)
            subject.root = ROOT
            subject.source_hashes = {}
            subject.receiving_catalogue = Mock(
                side_effect=lambda destination, _: destination.write_text("{}\n")
            )
            payload = subject.payload(root / "OwnedPayload.app")
            runtime = RECEIVING.load(
                "payload_margin_ollama_runtime",
                payload / "macos/ai/engine/ollama/managed_ollama_runtime.py",
            )
            registry = tomllib.loads(
                (ROOT / "apps/ergoptia/src/common/core/timing/data/constants.toml").read_text(
                    encoding="utf-8"
                )
            )
            self.assertEqual(
                runtime.free_space_margin(),
                registry["limits"]["ollama_install_free_space_margin_bytes"],
            )

    def test_original_redirect_policy_is_copied_and_hash_bound_before_bootstrap_download(self):
        with tempfile.TemporaryDirectory(prefix="ergopti-ollama-payload-") as directory:
            root = Path(directory)
            catalogue = root / "fixture-catalogue.json"
            catalogue.write_text('{"fixture":"payload-only-no-install"}\n', encoding="utf-8")
            subject = RECEIVING.Receiver.__new__(RECEIVING.Receiver)
            subject.root = ROOT
            subject.source_hashes = {}
            subject.options = SimpleNamespace(catalogue=catalogue)
            # This existing prerequisite checks only source copying, not release admission.
            subject.receiving_catalogue = Mock(
                side_effect=lambda destination, _: destination.write_bytes(catalogue.read_bytes())
            )
            payload = subject.payload(root / "OwnedPayload.app")
            relative = "apps/ergoptia/src/common/core/network/data/http/redirect_policy.json"
            original = ROOT / relative
            copied = payload / "common/core/network/data/http/redirect_policy.json"
            self.assertEqual(copied.read_bytes(), original.read_bytes())
            self.assertEqual(
                subject.source_hashes[relative], hashlib.sha256(original.read_bytes()).hexdigest()
            )
            runtime = RECEIVING.load(
                "payload_only_ollama_runtime",
                payload / "macos/ai/engine/ollama/managed_ollama_runtime.py",
            )
            self.assertEqual(runtime.BOOTSTRAP.REDIRECT_POLICY, copied)
            request = Mock(side_effect=AssertionError("payload prerequisite cannot reach network"))
            output = root / "must-not-be-created"
            # A deliberately invalid digest reaches the real policy read, then
            # refuses before file acquisition or any native request constructor.
            with self.assertRaises(runtime.BOOTSTRAP.BootstrapFailure) as refused:
                runtime.BOOTSTRAP.download(
                    "https://payload.invalid/input", output, "invalid", 1, 10, 1, request=request
                )
            self.assertEqual(refused.exception.reason, "integrity")
            request.assert_not_called()
            self.assertFalse(output.exists())


class TerminalFailureObservationControls(unittest.TestCase):
    """Exercise the real CLI catches and receipt writer with recording owners."""

    def receive(self, primary=None, cleanup=None):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory)
            owner = SimpleNamespace(
                class_failure_observation=True,
                stage="prepare",
                output=output,
                receipt={
                    "version": 1,
                    "profile": "pac-inline",
                    "success": False,
                    "private_children_retired": False,
                    "native_peers_retired": False,
                },
                run=Mock(side_effect=primary),
                close=Mock(side_effect=cleanup),
            )
            arguments = [
                "receiving",
                "--archive",
                "private-archive",
                "--catalogue",
                "private-catalogue",
                "--launcher",
                "private-launcher",
                "--framework",
                "private-framework",
                "--output",
                str(output),
                "--profile",
                "pac-inline",
            ]
            with (
                patch.object(RECEIVING.sys, "argv", arguments),
                patch.object(RECEIVING.sys, "platform", "darwin"),
                patch.object(RECEIVING, "Receiver", return_value=owner),
            ):
                status = RECEIVING.main()
            owner.run.assert_called_once_with()
            owner.close.assert_called_once_with()
            return status, (output / "native-receiving.json").read_text()

    def test_primary_and_cleanup_failure_retain_both_closed_facts(self):
        status, raw = self.receive(
            RuntimeError("actual_archive_name"), OSError("private-path/token")
        )
        value = json.loads(raw)
        self.assertEqual(status, 1)
        self.assertFalse(value["success"])
        self.assertEqual(value["reason"], "native_receiving_cleanup_failed")
        self.assertEqual(value["failed_stage"], "prepare")
        self.assertEqual(
            value["primary_failure"],
            {"exception_class": "RuntimeError", "code": "actual_archive_name"},
        )
        self.assertEqual(value["cleanup_failure"], {"exception_class": "OSError", "code": None})
        self.assertFalse(value["native_peers_retired"])
        self.assertNotIn("private-path", raw)
        self.assertNotIn("token", raw)

    def test_cleanup_only_failure_never_claims_success_or_primary_failure(self):
        class PrivateExceptionName(Exception):
            pass

        status, raw = self.receive(cleanup=PrivateExceptionName("https://private.invalid/secret"))
        value = json.loads(raw)
        self.assertEqual(status, 1)
        self.assertFalse(value["success"])
        self.assertEqual(value["reason"], "native_receiving_cleanup_failed")
        self.assertEqual(value["cleanup_failure"], {"exception_class": "unknown", "code": None})
        self.assertNotIn("primary_failure", value)
        self.assertNotIn("failed_stage", value)
        self.assertNotIn("private.invalid", raw)
        self.assertNotIn("PrivateExceptionName", raw)

    def test_success_and_primary_only_failure_preserve_original_outcomes(self):
        status, raw = self.receive()
        value = json.loads(raw)
        self.assertEqual(status, 0)
        self.assertTrue(value["success"])
        self.assertEqual(value["reason"], "complete")
        self.assertNotIn("primary_failure", value)
        self.assertNotIn("cleanup_failure", value)
        status, raw = self.receive(primary=FileNotFoundError("private-input-name"))
        value = json.loads(raw)
        self.assertEqual(status, 1)
        self.assertFalse(value["success"])
        self.assertEqual(value["reason"], "native_receiving_failed")
        self.assertEqual(
            value["primary_failure"], {"exception_class": "FileNotFoundError", "code": None}
        )
        self.assertNotIn("cleanup_failure", value)
        self.assertNotIn("private-input-name", raw)

    def test_prepare_phase_preserves_existing_runtime_and_cleanup_failure_facts(self):
        policy = RECEIVING.load(
            "milestone_actual_runtime_policy",
            ROOT / rel("ai", "adapters/python/managed_ollama_runtime.py"),
        )
        namespace = SimpleNamespace
        for phase in [*sorted(RECEIVING.PREPARE_PHASES), None, 4, "private-marker"]:
            with self.subTest(phase=phase):

                def observed_owner(**values):
                    return namespace(**values, prepare_phase=phase)

                with patch.dict(self.receive.__globals__, {"SimpleNamespace": observed_owner}):
                    status, raw = self.receive(
                        policy.RuntimeRefusal("unavailable"),
                        RuntimeError("actual_source_close_debt"),
                    )
                value = json.loads(raw)
                self.assertEqual(status, 1)
                self.assertFalse(value["success"])
                self.assertEqual(value["reason"], "native_receiving_cleanup_failed")
                self.assertEqual(
                    value["primary_failure"],
                    {"exception_class": "RuntimeRefusal", "code": "unavailable"},
                )
                self.assertEqual(
                    value["cleanup_failure"],
                    {"exception_class": "RuntimeError", "code": "actual_source_close_debt"},
                )
                self.assertEqual(
                    value["prepare_phase"],
                    phase
                    if type(phase) is str and phase in RECEIVING.PREPARE_PHASES
                    else "unknown",
                )
                self.assertNotIn("private-marker", raw)


class ReceivingCatalogueControls(unittest.TestCase):
    """Pure catalogue/install admission only; no native request or installer runs."""

    def catalogue(self):
        contract_bytes = (ROOT / rel("ai", "data/managed_ollama_runtime.json")).read_bytes()
        contract = json.loads(contract_bytes)
        binding = contract["assets"]["macos-arm64"]
        asset = {name: binding[name] for name in ("os", "architecture", "filename")}
        asset.update(
            url="https://github.com/adrienm7/ergopti/releases/download/v1.0.1/"
            + binding["filename"],
            sha256="a" * 64,
            binary_sha256="b" * 64,
            provenance_sha256="c" * 64,
            bytes=123,
            unpacked_bytes=369,
            runtime_libraries_sha256={"lib/fixture.dylib": "d" * 64},
        )
        for field in ("version", "source_commit", "capability", "native_http_capability"):
            asset[field] = contract[field]
        return {
            "schema_version": 1,
            **{
                field: contract[field]
                for field in ("version", "source_commit", "capability", "native_http_capability")
            },
            "runtime_contract_sha256": hashlib.sha256(contract_bytes).hexdigest(),
            "repository_commit": "e" * 40,
            "repository_source_sha256": {
                name: "f" * 64 for name in contract["source_fingerprint_paths"]
            },
            "publication": {
                "mode": "planned-release",
                "repository": "adrienm7/ergopti",
                "tag": "v1.0.1",
                "version": "1.0.1",
                "channel": "main",
            },
            "assets": {"macos-arm64": asset},
        }

    def test_planned_release_receiving_projects_only_private_publication_before_install(self):
        with tempfile.TemporaryDirectory(prefix="ergopti-receiving-catalogue-") as directory:
            root = Path(directory)
            input_path = root / "original.json"
            original = self.catalogue()
            original_bytes = json.dumps(original, sort_keys=True).encode()
            input_path.write_bytes(original_bytes)
            subject = RECEIVING.Receiver.__new__(RECEIVING.Receiver)
            subject.root, subject.source_hashes, subject.receipt = ROOT, {}, {}
            subject.options = SimpleNamespace(catalogue=input_path)
            subject.input_hashes = {
                "catalogue": hashlib.sha256(input_path.read_bytes()).hexdigest()
            }
            payload = subject.payload(root / "OwnedPayload.app")
            private_path = payload / "common/ai/data/managed_ollama_release.json"
            private_bytes = private_path.read_bytes()
            private = json.loads(private_bytes)
            self.assertEqual(input_path.read_bytes(), original_bytes)
            self.assertEqual(private["publication"]["mode"], "unpublished-ci")
            self.assertEqual(private["publication"]["tag"], "")
            self.assertEqual(private["publication"]["version"], "")
            self.assertEqual(
                private["publication"]["repository"], original["publication"]["repository"]
            )
            expected = json.loads(original_bytes)
            expected["publication"] = private["publication"]
            expected["assets"]["macos-arm64"]["url"] = ""
            self.assertEqual(private, expected)
            self.assertEqual(
                subject.receipt["receiving_catalogue"],
                {
                    "purpose": "owned-loopback-fixture",
                    "original_sha256": hashlib.sha256(original_bytes).hexdigest(),
                    "original_publication": original["publication"],
                    "projected_sha256": hashlib.sha256(private_bytes).hexdigest(),
                },
            )
            runtime = RECEIVING.load(
                "planned_receiving_runtime",
                payload / "macos/ai/engine/ollama/managed_ollama_runtime.py",
            )
            contract_bytes = (payload / "common/ai/data/managed_ollama_runtime.json").read_bytes()

            class OwnedBoundary(Exception):
                pass

            for data, admitted in [(original_bytes, False), (private_bytes, True)]:
                contract, asset = runtime.POLICY.select_asset(contract_bytes, data, "macos-arm64")
                with (
                    patch.object(
                        runtime,
                        "inputs",
                        return_value=(contract_bytes, data, "macos-arm64", contract, asset),
                    ),
                    patch.object(runtime, "owned_directory", side_effect=OwnedBoundary) as owned,
                ):
                    expected_error = OwnedBoundary if admitted else runtime.POLICY.RuntimeRefusal
                    with self.assertRaises(expected_error) as error:
                        runtime.install(
                            10, 1, fixture_url="http://127.0.0.1:12345/" + asset["filename"]
                        )
                    if admitted:
                        owned.assert_called_once_with()
                    else:
                        self.assertEqual(str(error.exception), "unavailable")
                        owned.assert_not_called()
            for url in [
                "https://127.0.0.1:12345/" + asset["filename"],
                "http://foreign.invalid:12345/" + asset["filename"],
                "http://user:password@127.0.0.1:12345/" + asset["filename"],
                "http://127.0.0.1:12345/foreign.tgz",
            ]:
                with (
                    patch.object(
                        runtime,
                        "inputs",
                        return_value=(
                            contract_bytes,
                            private_bytes,
                            "macos-arm64",
                            contract,
                            asset,
                        ),
                    ),
                    patch.object(runtime, "owned_directory") as owned,
                ):
                    with self.assertRaises(runtime.POLICY.RuntimeRefusal) as error:
                        runtime.install(10, 1, fixture_url=url)
                    self.assertEqual(str(error.exception), "unavailable")
                    owned.assert_not_called()
            for relative, fingerprint in subject.source_hashes.items():
                self.assertEqual(
                    hashlib.sha256((ROOT / relative).read_bytes()).hexdigest(), fingerprint
                )

    def test_invalid_original_catalogue_is_refused_before_projection_write(self):
        for mutation, reason in [
            (lambda value: value.update(runtime_contract_sha256="0" * 64), "unavailable"),
            (
                lambda value: value["publication"].update(repository="foreign/repository"),
                "receiving_catalogue_publication",
            ),
            (
                lambda value: value["assets"]["macos-arm64"].update(
                    url="https://foreign.invalid/input.tgz"
                ),
                "metadata",
            ),
            (lambda value: value["publication"].update(tag="v1.0.2"), None),
            (lambda value: None, "receiving_catalogue_input"),
            (lambda value: value.update(assets={}), "receiving_catalogue_assets"),
        ]:
            with (
                self.subTest(reason=reason),
                tempfile.TemporaryDirectory(prefix="ergopti-receiving-refusal-") as directory,
            ):
                root = Path(directory)
                input_path = root / "original.json"
                bad = self.catalogue()
                mutation(bad)
                encoded = json.dumps(bad).encode()
                input_path.write_bytes(encoded)
                subject = RECEIVING.Receiver.__new__(RECEIVING.Receiver)
                subject.root, subject.source_hashes, subject.receipt = ROOT, {}, {}
                subject.options = SimpleNamespace(catalogue=input_path)
                subject.input_hashes = {
                    "catalogue": hashlib.sha256(input_path.read_bytes()).hexdigest()
                }
                if reason == "receiving_catalogue_input":
                    subject.input_hashes["catalogue"] = "0" * 64
                with self.assertRaises(Exception) as refused:
                    subject.payload(root / "OwnedPayload.app")
                self.assertIn(
                    type(refused.exception).__name__,
                    ("RuntimeRefusal", "RuntimeError", "ValueError"),
                )
                if reason is not None:
                    self.assertEqual(str(refused.exception), reason)
                self.assertEqual(input_path.read_bytes(), encoded)
                self.assertNotIn("receiving_catalogue", subject.receipt)
                self.assertFalse(
                    (
                        root
                        / "OwnedPayload.app/Contents/Resources/apps/ergoptia/src/common/ai/data/managed_ollama_release.json"
                    ).exists()
                )


class NativeCommandExitControls(unittest.TestCase):
    def test_reserved_exit_status_requires_retirement_before_verdict(self):
        groups = load(
            "command_wnowait_owner",
            ROOT / "tools/diagnostics/macos/processes/macos_owned_process.py",
        )
        for status, timeout, refusal in [(0, 1, False), (7, 1, False), (0, 0, False), (0, 1, True)]:
            with self.subTest(status=status, timeout=timeout, retirement_refusal=refusal):
                events = []

                class Process:
                    pid = 12345
                    returncode = None
                    wait_calls = 0

                    def wait(self, *, timeout):
                        events.append("reap")
                        self.wait_calls += 1
                        self.returncode = status

                process = Process()

                class Native:
                    observed = 0

                    def observe_exit(self, child):
                        self_test.assertIs(child, process)
                        self_test.assertIsNone(child.returncode)
                        events.append("reserved_observation")
                        self.observed += 1
                        if timeout == 0 and self.observed == 1:
                            return None
                        if refusal:
                            operation.reservation_lost = True
                        return SimpleNamespace(si_pid=child.pid)

                    def live_members(self, group, leader):
                        self_test.assertEqual((group, leader), (process.pid, process.pid))
                        return []

                self_test = self
                operation = groups.OwnedProcessGroup(process, Native())

                class Acquisition:
                    def acquire_owned(self, arguments, native, register, **ports):
                        self_test.assertEqual(arguments, ["owned-recording-command"])
                        self_test.assertIs(native, operation.native)
                        self_test.assertIs(ports["stdin"], RECEIVING.subprocess.DEVNULL)
                        self_test.assertIs(ports["stdout"], ports["stderr"])
                        self_test.assertEqual(ports["env"], {"OWNED": "recording"})
                        ports["stdout"].write(b"owned-command-output")
                        register(operation)

                subject = RECEIVING.Receiver.__new__(RECEIVING.Receiver)
                subject.receipt = {}
                subject.fixture = SimpleNamespace(
                    groups=Acquisition(), native_groups=operation.native
                )
                # A recording PID can never authorize a real signal in this control.
                with (
                    patch.object(
                        groups,
                        "signal",
                        SimpleNamespace(SIGTERM="recording_term", SIGKILL="recording_kill"),
                    ),
                    patch.object(
                        groups.os,
                        "killpg",
                        side_effect=AssertionError("unexpected native signal"),
                        create=True,
                    ),
                ):
                    if refusal:
                        with self.assertRaisesRegex(RuntimeError, "native_command_retirement"):
                            subject.own_command(
                                ["owned-recording-command"], {"OWNED": "recording"}, timeout
                            )
                        self.assertFalse(operation.reaped)
                        self.assertIsNone(process.returncode)
                    elif timeout == 0:
                        with self.assertRaises(RECEIVING.subprocess.TimeoutExpired):
                            subject.own_command(
                                ["owned-recording-command"], {"OWNED": "recording"}, timeout
                            )
                    elif status != 0:
                        with self.assertRaisesRegex(RuntimeError, "actual_native_command"):
                            subject.own_command(
                                ["owned-recording-command"], {"OWNED": "recording"}, timeout
                            )
                    else:
                        self.assertEqual(
                            subject.own_command(
                                ["owned-recording-command"], {"OWNED": "recording"}, timeout
                            ),
                            b"owned-command-output",
                        )
                if status != 0 and not refusal and timeout != 0:
                    self.assertEqual(
                        subject.receipt["native_command_failure"],
                        {"command": "unknown", "exit": 7, "output_tail": ["owned-command-output"]},
                    )
                else:
                    self.assertNotIn("native_command_failure", subject.receipt)
                if not refusal:
                    self.assertTrue(operation.reaped)
                    self.assertEqual(process.returncode, status)
                    self.assertEqual(process.wait_calls, 1)
                    self.assertLess(events.index("reserved_observation"), events.index("reap"))
                self.assertEqual(operation.signals, [])


class NativeCommandFailureControls(unittest.TestCase):
    def test_failure_tail_is_bounded_redacted_and_printable(self):
        private_home = "/private/var/receiver-home"
        output = (
            "\x1b[?25lgathering model components \x1b[K\r"
            + "".join(f"copying file line {index}\n" for index in range(20))
            + f"Error: open {private_home}/.ollama/models/blobs: denied\x07\n"
        ).encode()
        failure = RECEIVING.native_command_failure(
            ["/private/ollama", "create", "native-source"], 1, output, (private_home, "")
        )
        self.assertEqual(failure["command"], "create")
        self.assertEqual(failure["exit"], 1)
        self.assertEqual(len(failure["output_tail"]), RECEIVING.NATIVE_COMMAND_TAIL_LINES)
        self.assertEqual(
            failure["output_tail"][-1], "Error: open <private>/.ollama/models/blobs: denied"
        )
        self.assertNotIn(private_home, json.dumps(failure))
        self.assertNotIn("\\u001b", json.dumps(failure))
        long_line = RECEIVING.native_command_failure(["x", "foreign"], 2, b"y" * 999, ())
        self.assertEqual(long_line["command"], "unknown")
        self.assertEqual(len(long_line["output_tail"][0]), RECEIVING.NATIVE_COMMAND_LINE_LIMIT)

    def test_every_receiver_code_has_a_closed_receipt_name(self):
        # An unlisted code reaches the receipt as "unknown": the 0.40.4 create
        # stage hid empty_default_receiving_store that way for two CI runs.
        source = (
            ROOT / "tools/diagnostics/macos/ollama/macos_managed_ollama_receiving.py"
        ).read_text(encoding="utf-8")
        raised = set()
        for node in ast.walk(ast.parse(source)):
            if not (isinstance(node, ast.Call) and isinstance(node.func, ast.Name)):
                continue
            if node.func.id in ("require", "RuntimeError") and node.args:
                code = node.args[-1]
                if isinstance(code, ast.Constant) and isinstance(code.value, str):
                    raised.add(code.value)
        # Raised by main() before any Receiver or receipt exists.
        raised.discard("genuine_macos_required")
        self.assertGreater(len(raised), 30)
        self.assertEqual(raised - RECEIVING.RECEIVER_FAILURE_CODES, set())


class NativeInferenceAccountingControls(unittest.TestCase):
    def test_run_publishes_validated_inference_after_cancellation_retirement(self):
        self.receive("manifests-v2/registry.invalid/library/native/latest")

    def test_legacy_manifest_store_is_not_an_ollama_0_40_4_create(self):
        # 0.40.4 writes only manifests-v2 on create; reading the legacy tree
        # failed the native Mac cells at the create stage with an unnamed code.
        with self.assertRaisesRegex(RuntimeError, "^actual_created_manifest$"):
            self.receive("manifests/registry.ollama.ai/library/native/latest")
        self.assertIn("actual_created_manifest", RECEIVING.RECEIVER_FAILURE_CODES)

    def test_registry_address_passes_the_ported_redirect_check(self):
        # A .test name failed upstream ValidateRedirectTarget's local lookup and
        # refused the pull; the literal must be an upstream public vector.
        address = ipaddress.ip_address(RECEIVING.REGISTRY_ADDRESS)
        vectors = (
            ROOT
            / "apps/ergoptia/src/common/core/network/native/go/native_http/address_policy_test.go"
        ).read_text(encoding="utf-8")
        self.assertIn(f'"{address}":', vectors)
        self.assertRegex(vectors, rf'"{re.escape(str(address))}":\s+true,')
        source = (
            ROOT / "tools/diagnostics/macos/ollama/macos_managed_ollama_receiving.py"
        ).read_text(encoding="utf-8")
        self.assertIn("WireFixture(native=True, origin_address=REGISTRY_ADDRESS)", source)

    def test_create_client_leaves_the_default_receiving_store_absent(self):
        # Without OLLAMA_CREATE_REMOTE the 0.40.4 client probes a loopback
        # server by writing into its own default store; the receiver refused it
        # under an unnamed code at the create stage.
        with self.assertRaisesRegex(RuntimeError, "^empty_default_receiving_store$"):
            self.receive("manifests-v2/registry.invalid/library/native/latest", create_remote=False)
        self.assertIn("empty_default_receiving_store", RECEIVING.RECEIVER_FAILURE_CODES)

    def receive(self, manifest_relative, create_remote=True):
        with tempfile.TemporaryDirectory() as temporary:
            subject = RECEIVING.Receiver.__new__(RECEIVING.Receiver)
            subject.root = ROOT
            subject.work = Path(temporary)
            subject.home = subject.work / "home"
            subject.home.mkdir()
            subject.source_hashes = {}
            subject.receipt = {}
            subject.clean = {}
            subject.api_environment = {}
            subject.port = 12345
            subject.binary = subject.work / "native-ollama"
            subject.settings = subject.work / "proxy-settings.json"
            subject.options = SimpleNamespace(profile="pac-inline")
            subject.prepare = Mock()
            subject.start = Mock()
            subject.stop = Mock()
            blob = b"created native model bytes"
            blob_name = "sha256:" + hashlib.sha256(blob).hexdigest()
            manifest = json.dumps(
                {"config": {"digest": blob_name, "size": len(blob)}, "layers": []}
            ).encode()

            def publish(store):
                manifest_path = store / manifest_relative
                manifest_path.parent.mkdir(parents=True)
                manifest_path.write_bytes(manifest)
                blob_path = store / "blobs" / blob_name.replace(":", "-")
                blob_path.parent.mkdir()
                blob_path.write_bytes(blob)

            def create(arguments, environment):
                self.assertEqual(arguments[1:3], ["create", "native-source"])
                if not create_remote:
                    environment = dict(environment)
                    environment.pop("OLLAMA_CREATE_REMOTE")
                # Ollama 0.40.4 sharedBlobStore (cmd/cmd.go): a loopback create
                # writes a probe blob below the client's own store, whose
                # folder outlives the probe, unless OLLAMA_CREATE_REMOTE is set.
                if environment.get("OLLAMA_CREATE_REMOTE") != "1":
                    store = Path(environment.get("OLLAMA_MODELS", subject.home / ".ollama/models"))
                    (store / "blobs").mkdir(parents=True, exist_ok=True)
                publish(subject.home / "producer-models")

            subject.own_command = Mock(side_effect=create)
            subject.registry = Mock(held_digest="sha256:held-native-body")
            subject.registry.pac.return_value = "function FindProxyForURL() {}"
            subject.fixture = SimpleNamespace(
                host="registry.invalid",
                origin_port=443,
                stats=lambda: {
                    "active": 0,
                    "records": [
                        {"event": "origin", "path": "/?native=manifest", "route": route}
                        for route in ["first", "second"]
                    ]
                    + [{"event": "held_closed", "closed": True}],
                },
            )
            pulled = SimpleNamespace(pending=True)

            def pull_model(_name, callback):
                publish(subject.home / ".ollama/models")
                callback({"status": "success"})
                return True

            pulled.pull = pull_model
            cancelled = SimpleNamespace(pending=True)

            def pull_cancelled(_name, callback, *, timeout):
                self.assertEqual(timeout, 30)
                callback({"digest": subject.registry.held_digest, "completed": 1})
                self.fail("cancellation must interrupt the native body callback")

            cancelled.pull = pull_cancelled
            subject.owner = Mock(side_effect=[pulled, Mock(), Mock(), cancelled])
            subject.retirement = Mock(side_effect=lambda owner: setattr(owner, "pending", False))
            response = io.BytesIO(
                json.dumps({"done": True, "eval_count": 2, "eval_duration": 1000}).encode()
            )
            opener = SimpleNamespace(open=Mock(return_value=response))
            with patch.object(RECEIVING.urllib.request, "build_opener", return_value=opener):
                subject.run()

            self.assertTrue(response.closed)
            self.assertEqual(subject.receipt["inference_eval_count"], 2)
            self.assertTrue(subject.receipt["native_pull_retired"])
            self.assertTrue(subject.receipt["native_cancel_retired"])
            self.assertEqual(subject.receipt["native_sockets"], 0)
            self.assertEqual(
                [call.args for call in subject.retirement.call_args_list],
                [(pulled,), (cancelled,)],
            )

    def observe(self, reply):
        subject = RECEIVING.Receiver.__new__(RECEIVING.Receiver)
        subject.port = 12345
        subject.receipt = {}
        subject.api_environment = {}
        subject.owner = Mock()
        opened = []

        def open_request(request, *, timeout):
            subject.owner.assert_called_once_with()
            self.assertEqual(timeout, 60)
            self.assertEqual(request.full_url, "http://127.0.0.1:12345/api/generate")
            self.assertEqual(request.get_method(), "POST")
            parameters = json.loads(request.data)
            self.assertEqual(parameters["model"], "private-fixture-model")
            self.assertEqual(parameters["options"]["num_gpu"], 0)
            self.assertEqual(parameters["options"]["num_predict"], 2)
            # The unchanged upstream runner accounts the first decode as prefill;
            # positive generation time starts only with the second native decode.
            value = reply(parameters) if callable(reply) else reply
            response = io.BytesIO(json.dumps(value).encode())
            opened.append(response)
            return response

        opener = SimpleNamespace(open=open_request)
        with patch.object(RECEIVING.urllib.request, "build_opener", return_value=opener):
            try:
                subject.receive_inference("private-fixture-model")
            finally:
                for response in opened:
                    self.assertTrue(
                        response.closed, "the HTTP owner closes before metric admission"
                    )
        return subject.receipt

    def test_two_decodes_observe_native_generation_after_prefill(self):
        def native_metrics(parameters):
            tokens = parameters["options"]["num_predict"]
            return {"done": True, "eval_count": tokens, "eval_duration": (tokens - 1) * 1000}

        self.assertEqual(
            self.observe(native_metrics),
            {"inference": {"done": True, "eval_count": 2, "eval_duration_ns": 1000}},
        )

    def test_incomplete_or_foreign_native_metrics_remain_refused(self):
        baseline = {"done": True, "eval_count": 2, "eval_duration": 1000}
        for field, values in {
            "done": [False, 1, "true", None],
            "eval_count": [0, 1, 3, True, 2.0, "2", None],
            "eval_duration": [0, -1, True, 1000.0, "1000", None],
        }.items():
            for value in values:
                with self.subTest(field=field, value=value):
                    with self.assertRaisesRegex(RuntimeError, "actual_native_inference"):
                        self.observe(baseline | {field: value})

    def test_inference_receipt_excludes_private_payload(self):
        self.assertEqual(
            self.observe(
                {
                    "done": True,
                    "eval_count": 2,
                    "eval_duration": 1000,
                    "model": "PRIVATE_MODEL",
                    "prompt": "PRIVATE_PROMPT",
                    "response": "PRIVATE_GENERATION",
                    "context": [101, 102],
                }
            ),
            {"inference": {"done": True, "eval_count": 2, "eval_duration_ns": 1000}},
        )

    def test_one_prefill_decode_cannot_satisfy_native_generation(self):
        with self.assertRaisesRegex(RuntimeError, "actual_native_inference"):
            self.observe({"done": True, "eval_count": 1, "eval_duration": 0})


if __name__ == "__main__":
    unittest.main()

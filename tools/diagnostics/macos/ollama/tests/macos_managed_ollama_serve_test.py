# tools/diagnostics/macos/ollama/tests/macos_managed_ollama_serve_test.py
"""Actual private serve composition over POSIX peers; native SDK/signing unrun."""

import contextlib
import hashlib
import io
import importlib.util
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "launch"))
import macos_app_dirs as app_dirs

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (the generated path projection)

ROOT = Path(__file__).resolve().parents[5]
SOURCE = Path(os.environ.get("ERGOPTI_SOURCE_ROOT", ROOT))
DEPENDENCY = Path(os.environ.get("ERGOPTI_SERVE_DEPENDENCY", ROOT))


def fingerprinted(name):
    """The runtime contract's own spelling of a source, which its catalogue repeats."""
    contract = json.loads((ROOT / rel("ai", "data/managed_ollama_runtime.json")).read_text("utf-8"))
    return next(path for path in contract["source_fingerprint_paths"] if path.endswith("/" + name))


def load(name, path):
    specification = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(specification)
    specification.loader.exec_module(module)
    return module


PEER = r"""
import base64, hashlib, hmac, json, os, pathlib, subprocess, sys
request = json.loads(sys.stdin.readline())
session = pathlib.Path(request['session_path'])
bootstrap = pathlib.Path(request['bootstrap_path'])
assert session.read_bytes() == bootstrap.read_bytes() == b''
assert request['proxy_url'] == '' and request['arguments'] == ['serve']
assert not any(name in request for name in ('token','environment','outgoing_worker'))
mode = pathlib.Path(__file__).parents[2] / 'mode'  # move-folder: history
if mode.read_text() == 'refuse':
    print('V1 REFUSED 116', flush=True)
    raise SystemExit(0)
relayed = 'relay_upstream' in request
if relayed and mode.read_text() == 'relay-refused':
    print('V1 RELAY_REFUSED relay_listen_failed', flush=True)
elif relayed:
    print('V1 RELAY 40123 ' + '0123456789abcdef' * 4, flush=True)
child = subprocess.Popen([sys.executable, '-c', 'import time; time.sleep(60)'])
try:
    print('V1 IMAGE_READY', child.pid, os.geteuid(), '123', '456', request['device'], request['inode'], flush=True)
    while True:
        line = sys.stdin.readline()
        if line == 'ACTIVATE\n':
            raw_session = session.read_bytes()
            data = json.loads(raw_session)
            envelope = json.loads(bootstrap.read_bytes())
            raw = base64.b64decode(envelope['payload'], validate=True)
            message = b'ERGOPTI_NATIVE_NETWORK_BOOTSTRAP_V1\n' + hashlib.sha256(raw_session).hexdigest().encode() + b'\n' + raw
            assert envelope['mac'] == hmac.new(bytes.fromhex(data['token']),message,hashlib.sha256).hexdigest()
            captured = json.loads(raw)
            assert captured['store']['value'] == request['models_path']
            assert captured['store']['cwd'] == request['store_cwd']
            assert captured['store']['mode'] == request['store_mode']
            print('V1 ACTIVE', flush=True)
            if request.get('listener_event') is True:
                print('V1 LISTENER_BOUND', session.name[7:-5], flush=True)
        elif line == 'CANCEL\n' or line == '':
            child.terminate(); child.wait()
            if relayed: print('V1 RELAY_CLOSED 0', flush=True)
            print('V1 OUTGOING_CLOSED 0', flush=True)
            print('V1 BOOTSTRAP_CLOSED 0', flush=True)
            print('V1 RETIRED 143 1 1 0 0 0 0', flush=True)
            break
finally:
    if child.poll() is None:
        child.terminate(); child.wait()
"""


@unittest.skipUnless(os.name == "posix", "Actual private POSIX process/file owners required")
class ProductionServeControls(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.home = Path(temporary.name)
        self.app = self.home / "Native.app"
        self.launcher = self.app / "Contents/MacOS/Ergoptia"
        self.launcher.parent.mkdir(parents=True)
        self.launcher.write_text("#!" + sys.executable + "\n" + PEER)
        self.launcher.chmod(0o755)
        (self.app / "mode").write_text("normal")
        payload = self.app / "Contents/Resources/apps/ergoptia/src"
        dependencies = [
            "macos/ai/adapters/suspended_image_owner.py",
            "macos/ai/adapters/ollama_bootstrap_owner.py",
            "macos/ai/adapters/trusted_native_guardian.py",
            "macos/ai/adapters/ollama_daemon_authority.py",
            "common/ai/adapters/python/managed_ollama_bootstrap.py",
            "common/ai/adapters/python/managed_ollama_daemon_authority.py",
            "common/ai/adapters/python/managed_ollama_runtime.py",
            "common/ai/adapters/python/managed_ollama_pull.py",
            "common/ai/adapters/python/managed_source_alias.py",
            "common/core/network/adapters/python_network_proxy_policy.py",
            "common/core/network/data/proxy_policy.json",
            "common/ai/data/managed_ollama_bootstrap.json",
            "common/core/network/adapters/python_proxy_auth_relay.py",
            "common/core/network/data/proxy_auth_relay.json",
            "macos/ai/engine/ollama/managed_ollama_proxy_relay.py",
        ]
        for relative in dependencies:
            target = payload / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(DEPENDENCY / "apps/ergoptia/src" / relative, target)
        for relative in (
            "macos/ai/adapters/source_alias_owner.py",
            "macos/core/network/adapters/native_http.py",
            "macos/core/network/adapters/native_ollama_api.py",
            "macos/ai/engine/ollama/managed_ollama_runtime.py",
            "macos/ai/engine/managed_bootstrap_http.py",
        ):
            target = payload / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(SOURCE / "apps/ergoptia/src" / relative, target)
        destination = payload / "macos/ai/engine/ollama/managed_ollama_serve.py"
        shutil.copy2(
            ROOT / "apps/ergoptia/src/macos/ai/engine/ollama/managed_ollama_serve.py", destination
        )
        self.subject = load("actual_production_serve", destination)
        self.target = self.home / app_dirs.SUPPORT_RELATIVE / "ollama-native-http"
        self.target.mkdir(parents=True, mode=0o755)
        # The production alias policy requires an actual private owned ancestor.
        self.target.parent.chmod(0o700)
        self.binary = self.target / "ollama"
        self.binary.write_bytes(b"independent admitted runtime bytes; no Mach-O claim")
        self.binary.chmod(0o755)
        self.asset = {
            "source_commit": "ab" * 20,
            "sha256": "cd" * 32,
            "binary_sha256": hashlib.sha256(self.binary.read_bytes()).hexdigest(),
            "capability": "ERGOPTI_OLLAMA_NATIVE_HTTP_V1",
            "native_http_capability": 1,
        }
        contract = b'{"fixture":"native signature and catalogue ports are injected"}'
        catalogue = json.dumps(
            {
                "repository_source_sha256": {
                    fingerprinted("managed_ollama_bootstrap.json"): hashlib.sha256(
                        (payload / "common/ai/data/managed_ollama_bootstrap.json").read_bytes()
                    ).hexdigest()
                }
            }
        ).encode()
        self.input_values = (contract, catalogue, "macos-arm64", {}, self.asset)
        self.native_calls = []

        def native_verify(*arguments, **options):
            self.native_calls.append((arguments, options))
            return self.binary

        for control in (
            patch.object(self.subject.RUNTIME, "inputs", return_value=self.input_values),
            patch.object(self.subject.RUNTIME, "native_verify", side_effect=native_verify),
            patch.dict(
                os.environ,
                {
                    "HOME": str(self.home),
                    "ERGOPTI_LAUNCHER_EXECUTABLE": str(self.launcher),
                    "ERGOPTI_LAUNCHER_DEVICE": str(self.launcher.stat().st_dev),
                    "ERGOPTI_LAUNCHER_INODE": str(self.launcher.stat().st_ino),
                },
                clear=True,
            ),
        ):
            control.start()
            self.addCleanup(control.stop)
        self.owner = None
        self.addCleanup(self.retire)

    def retire(self):
        if self.owner is not None:
            self.owner.cancelled = False
            self.owner.retire(5)

    def prepare(self):
        self.owner = self.subject.ServeOwner(
            11434, 5, 60, 5, register=lambda value: setattr(self, "owner", value)
        )
        return self.owner.prepare()

    def test_prepare_retains_original_source_and_keeps_three_files_empty(self):
        owner = self.prepare()
        self.assertEqual(os.fstat(owner.source_fd).st_ino, self.binary.stat().st_ino)
        self.assertFalse(os.get_inheritable(owner.source_fd))
        self.assertEqual(self.binary.stat().st_nlink, 2)
        for child in (owner.session, owner.bootstrap, owner.authority):
            self.assertEqual(child.path.read_bytes(), b"")
        self.assertIsNone(owner.operation.process)
        self.assertIs(owner.operation.outgoing, None)
        self.assertIsNotNone(owner.operation._default_guardian._descriptor)

    def test_real_start_private_bootstrap_and_sealed_source_handoff(self):
        before = dict(os.environ)
        owner = self.prepare().start()
        self.assertTrue(owner.operation.active)
        self.assertTrue(owner.operation.image_ready)
        self.assertNotEqual(owner.operation.listener["pid"], owner.operation.process.pid)
        proof = self.subject.AUTHORITY.POLICY.authenticate(
            owner.authority.path.read_bytes(),
            owner.session.path.read_bytes(),
            owner.policy.shared,
            os.geteuid(),
        )
        self.assertEqual(proof["source_alias"], owner.alias.proof)
        self.assertEqual(proof["listener"], owner.operation.listener)
        self.assertEqual(dict(os.environ), before)
        self.assertTrue(self.native_calls[-1][1]["source_alias"])
        self.assertTrue(owner.retire(5))
        self.assertTrue(owner.operation.physically_retired)
        self.assertEqual(self.binary.stat().st_nlink, 1)
        self.assertFalse(owner.authority.path.exists())
        self.assertIsNone(owner.source_fd)

    def test_custom_store_outside_home_and_relative_store_preserve_raw_value(self):
        for setting in ("/external/shared models", "../models containing spaces"):
            with self.subTest(setting=setting), patch.dict(os.environ, {"OLLAMA_MODELS": setting}):
                owner = self.prepare().start()
                payload = json.loads(
                    owner.policy.shared.authenticate(
                        owner.bootstrap.path.read_bytes(),
                        owner.session._written,
                        owner.session.data["token"],
                    )
                )
                self.assertEqual(
                    payload["store"], {"mode": "environment", "value": setting, "cwd": os.getcwd()}
                )
                self.assertEqual(owner.operation.request["models_path"], setting)
                self.assertTrue(owner.retire(5))

    def test_default_store_does_not_materialize_user_models_or_mutate_environment(self):
        with patch.dict(os.environ, {"OLLAMA_MODELS": ""}):
            owner = self.prepare().start()
            payload = json.loads(
                owner.policy.shared.authenticate(
                    owner.bootstrap._written, owner.session._written, owner.session.data["token"]
                )
            )
            self.assertEqual(payload["store"], {"mode": "default", "value": "", "cwd": os.getcwd()})
            self.assertEqual(os.environ["OLLAMA_MODELS"], "")
            self.assertEqual(owner.operation.request["models_path"], "")
            self.assertFalse((self.home / ".ollama/models").exists())

    def test_explicit_proxy_and_bypass_survive_and_inherited_trust_is_dropped(self):
        settings = {
            "HTTPS_PROXY": "http://user:synthetic-secret@relay.invalid:8080",
            "all_proxy": "socks5://other.invalid:1080",
            "NO_PROXY": ".corp.invalid",
            "SSL_CERT_FILE": "/external/account.pem",
            "SSL_CERT_DIR": "/external/hashed",
        }
        with patch.dict(os.environ, settings):
            owner = self.prepare().start()
            payload = json.loads(
                owner.policy.shared.authenticate(
                    owner.bootstrap._written, owner.session._written, owner.session.data["token"]
                )
            )
            # macOS downloads use the system and keychain trust only: the
            # daemon owner never seals an inherited CA bundle or folder.
            self.assertEqual(
                dict(payload["environment"]),
                {
                    name: value
                    for name, value in settings.items()
                    if name not in ("SSL_CERT_FILE", "SSL_CERT_DIR")
                },
            )
            self.assertEqual(os.environ["SSL_CERT_FILE"], settings["SSL_CERT_FILE"])
            public = json.dumps(owner.operation.request)
            self.assertNotIn("synthetic-secret", public)
            self.assertNotIn("account.pem", public)
            self.assertEqual(owner.operation.request["proxy_url"], "")

    # The sibling sign-in relay ({ergoptia.docs}/design/proxy-auth-relay.md, "macOS managed daemon")
    def relay_owner(self, answer, mode):
        relay = self.launcher.with_name("ergopti-proxy-relay")
        relay.write_text(
            "#!" + sys.executable + "\nimport pathlib, sys\n"
            "code, line = pathlib.Path(__file__).with_name('relay-answer').read_text().split(' ', 1)\n"
            "sys.stdout.write(line)\nraise SystemExit(int(code))\n"
        )
        relay.chmod(0o755)
        relay.with_name("relay-answer").write_text(answer)
        (self.app / "mode").write_text(mode)
        self.receipt = self.home / "caches/proxy_relay_refusal"
        options = self.subject.RELAY.RelayOptions(
            str(self.receipt), "registry.ollama.ai:443", 1000, 1000, 1000, 5000
        )
        self.owner = self.subject.ServeOwner(
            11434,
            5,
            60,
            5,
            register=lambda value: setattr(self, "owner", value),
            relay_options=options,
        )
        settings = {"HTTPS_PROXY": "http://relay.invalid:8080", "NO_PROXY": ".corp.invalid"}
        with patch.dict(os.environ, settings), contextlib.redirect_stderr(io.StringIO()) as log:
            owner = self.owner.prepare().start()
        payload = json.loads(
            owner.policy.shared.authenticate(
                owner.bootstrap._written, owner.session._written, owner.session.data["token"]
            )
        )
        return owner, dict(payload["environment"]), log.getvalue()

    def test_relay_route_replaces_the_selected_proxy_in_the_sealed_snapshot(self):
        token = "0123456789abcdef" * 4
        owner, environment, log = self.relay_owner(
            '0 {"schema":1,"status":"required","scheme":"negotiate"}\n', "relay"
        )
        self.assertEqual(
            environment,
            {
                "HTTPS_PROXY": "http://ergopti:%s@127.0.0.1:40123" % token,
                "NO_PROXY": ".corp.invalid",
            },
        )
        self.assertEqual(owner.operation.request["relay_upstream"], "http://relay.invalid:8080")
        self.assertNotIn(token, json.dumps(owner.operation.request))
        self.assertNotIn(token, log)
        self.assertNotIn("relay.invalid", log)
        self.assertFalse(self.receipt.exists())
        self.assertTrue(owner.retire(5))

    def test_refused_listen_starts_without_proxy_and_writes_the_receipt(self):
        owner, environment, log = self.relay_owner(
            '0 {"schema":1,"status":"required","scheme":"negotiate"}\n', "relay-refused"
        )
        self.assertEqual(environment, {"NO_PROXY": ".corp.invalid"})
        self.assertEqual(self.receipt.read_text(), "relay_listen_failed\n")
        self.assertIn("Managed Ollama proxy sign-in relay: refused relay_listen_failed.", log)
        self.assertTrue(owner.retire(5))

    def test_refused_probe_asks_no_relay_and_starts_without_proxy(self):
        owner, environment, log = self.relay_owner(
            '3 {"schema":1,"status":"refused","reason":"sign_in_unavailable"}\n', "normal"
        )
        self.assertEqual(environment, {"NO_PROXY": ".corp.invalid"})
        self.assertNotIn("relay_upstream", owner.operation.request)
        self.assertEqual(self.receipt.read_text(), "sign_in_unavailable\n")
        self.assertEqual(log, "Managed Ollama proxy sign-in relay: refused sign_in_unavailable.\n")
        self.assertTrue(owner.retire(5))

    def test_missing_source_bound_policy_fingerprint_refuses_before_fd_or_alias(self):
        values = list(self.input_values)
        values[1] = b'{"repository_source_sha256":{}}'
        with patch.object(self.subject.RUNTIME, "inputs", return_value=values):
            with self.assertRaisesRegex(self.subject.ServeRefusal, "source"):
                self.prepare()
        self.assertIsNone(self.owner.source_fd)
        self.assertEqual(self.binary.stat().st_nlink, 1)
        self.assertEqual(self.native_calls, [])

    def test_modified_policy_refuses_before_runtime_acquisition(self):
        path = self.subject.SHARED / "ai/data/managed_ollama_bootstrap.json"
        path.write_bytes(path.read_bytes() + b" ")
        with self.assertRaisesRegex(RuntimeError, "policy"):
            self.prepare()
        self.assertIsNone(self.owner.source_fd)
        self.assertEqual(self.native_calls, [])

    def test_changed_retained_source_bytes_refuse_before_secret_creation(self):
        self.binary.write_bytes(b"foreign in-place runtime bytes")
        with self.assertRaisesRegex(self.subject.ServeRefusal, "source"):
            self.prepare()
        self.assertIsNone(self.owner.session)
        self.assertIsNone(self.owner.source_fd)
        self.assertEqual(self.binary.stat().st_nlink, 1)

    def test_duplicate_prepare_and_start_refuse_without_overwriting_owners(self):
        owner = self.prepare()
        session, descriptor = owner.session, owner.source_fd
        with self.assertRaisesRegex(self.subject.ServeRefusal, "state"):
            owner.prepare()
        self.assertIs(owner.session, session)
        self.assertEqual(owner.source_fd, descriptor)
        owner.start()
        with self.assertRaisesRegex(self.subject.ServeRefusal, "state"):
            owner.start()
        self.assertTrue(owner.operation.active)

    def test_pending_actual_guardian_never_releases_files_or_source(self):
        owner = self.prepare().start()
        descriptor = owner.source_fd
        with patch.object(owner.operation, "settle", return_value=False):
            self.assertFalse(owner.retire(5))
        self.assertEqual(owner.source_fd, descriptor)
        self.assertTrue(owner.alias.executable.exists())
        self.assertTrue(owner.authority.path.exists())
        self.assertTrue(owner.retire(5))

    def test_native_close_debt_cannot_be_returned_as_success(self):
        owner = self.prepare().start()
        self.assertTrue(owner.operation.settle(5))
        with patch.object(owner.operation, "settle", return_value=False):
            self.assertFalse(owner.retire(5))
        self.assertIsNotNone(owner._cleanup_debt)
        self.assertIsNone(owner.source_fd)
        self.assertFalse(owner.authority.path.exists())
        self.assertFalse(owner.retire(5))

    def test_startup_clock_and_cancellation_refuse_before_secret_release(self):
        owner = self.prepare()
        owner.cancelled = True
        with self.assertRaisesRegex(self.subject.ServeRefusal, "cancelled"):
            owner.start()
        self.assertIsNone(owner.operation.process)
        for child in (owner.session, owner.bootstrap, owner.authority):
            self.assertEqual(child.path.read_bytes(), b"")
        owner.cancelled = False
        self.assertTrue(owner.retire(5))

    def test_retired_fresh_owner_cannot_reacquire_source_or_private_files(self):
        self.owner = self.subject.ServeOwner(
            11434, 5, 60, 5, register=lambda value: setattr(self, "owner", value)
        )
        self.assertTrue(self.owner.retire(5))
        original_deadline = self.owner._retirement_deadline
        with self.assertRaisesRegex(self.subject.ServeRefusal, "state"):
            self.owner.prepare()
        self.assertEqual(self.owner._retirement_deadline, original_deadline)
        self.assertIsNone(self.owner.source_fd)
        self.assertIsNone(self.owner.session)
        self.assertIsNone(self.owner.bootstrap)
        self.assertIsNone(self.owner.authority)
        self.assertEqual(self.binary.stat().st_nlink, 1)
        self.assertEqual(self.native_calls, [])
        self.assertFalse((self.target.parent / "ollama-native-sessions").exists())

    def test_cli_names_the_refusal_the_driver_logs(self):
        native_failure = self.subject.API.ENGINE.NativeHTTPError("protocol")
        native_failure.native_diagnostic = {
            "stage": "native_request",
            "exception_class": "NativeHTTPError",
            "native_child_pid": 4242,
            "native_child_status": -9,
            "native_receipt_reason": "/private/secret",
            "cleanup": "confirmed",
        }
        argv = [
            "managed_ollama_serve.py",
            "--port",
            "11435",
            "--timeout",
            "5",
            "--idle-timeout",
            "60",
            "--retirement-timeout",
            "5",
        ]
        for raised, expected in (
            (
                self.subject.ServeRefusal("unavailable"),
                r"\AManaged Ollama daemon admission refused: unavailable\.\n\Z",
            ),
            (
                ValueError("/private/secret/path"),
                r"\AManaged Ollama daemon admission refused: ValueError at "
                r"macos_managed_ollama_serve_test\.py:\d+ \w+\.\n\Z",
            ),
            (
                native_failure,
                r"\AManaged Ollama daemon admission refused: NativeHTTPError at "
                r"macos_managed_ollama_serve_test\.py:\d+ \w+, reason=protocol, "
                r"stage=native_request, native_child_status=-9, cleanup=confirmed\.\n\Z",
            ),
        ):
            diagnostic = io.StringIO()

            def refuse(*arguments, **options):
                raise raised

            with (
                patch.object(self.subject, "serve", side_effect=refuse),
                patch.object(sys, "stderr", diagnostic),
                patch.object(sys, "argv", argv),
            ):
                self.assertEqual(self.subject.main(), 78)
            self.assertRegex(diagnostic.getvalue(), expected)
            self.assertNotIn("secret", diagnostic.getvalue())

    def test_closed_native_activation_refuses_before_acquisition(self):
        with patch.object(self.subject, "NATIVE_PRODUCTION_QUALIFIED", False):
            with self.assertRaisesRegex(self.subject.ServeRefusal, "unavailable"):
                self.subject.serve(11434, 5, 60, 5)
        self.assertEqual(self.native_calls, [])
        self.assertEqual(self.binary.stat().st_nlink, 1)

    def run_lifecycle(self, stream, *, nonce="0123456789abcdef0123456789abcdef", prepare=None):
        original = self.subject.ServeOwner
        original_wait = original.wait

        def acquire(*args, register, **kwargs):
            def capture(owner):
                self.owner = owner
                register(owner)

            return original(*args, register=capture, **kwargs)

        def cancelled_wait(owner, retirement_timeout):
            owner.cancelled = True
            return original_wait(owner, retirement_timeout)

        with (
            patch.object(self.subject, "NATIVE_PRODUCTION_QUALIFIED", True),
            patch.object(self.subject, "ServeOwner", side_effect=acquire),
            patch.object(original, "wait", autospec=True, side_effect=cancelled_wait),
            patch.object(sys, "stdout", stream),
        ):
            if prepare is None:
                return self.subject.serve(11434, 5, 60, 5, caller_nonce=nonce)
            with patch.object(original, "prepare", autospec=True, side_effect=prepare):
                return self.subject.serve(11434, 5, 60, 5, caller_nonce=nonce)

    def test_unqualified_lifecycle_acknowledges_only_no_acquisition_refusal(self):
        stream = io.StringIO()
        with (
            patch.object(self.subject, "NATIVE_PRODUCTION_QUALIFIED", False),
            patch.object(sys, "stdout", stream),
        ):
            with self.assertRaisesRegex(self.subject.ServeRefusal, "unavailable"):
                self.subject.serve(11434, 5, 60, 5, caller_nonce="ab" * 16)
        self.assertEqual(
            stream.getvalue(), "ERGOPTI_MANAGED_DAEMON_V1 " + "ab" * 16 + " RETIRED 78\n"
        )
        self.assertIsNone(self.owner)
        self.assertEqual(self.native_calls, [])

    def test_malformed_caller_binding_refuses_before_native_acquisition(self):
        for nonce in (True, 7, "", "A" * 32, "a" * 31, "a" * 33, "a" * 31 + "\n"):
            with self.subTest(nonce=nonce), patch.object(sys, "stdout", io.StringIO()) as stream:
                with self.assertRaisesRegex(self.subject.ServeRefusal, "protocol"):
                    self.subject.serve(11434, 5, 60, 5, caller_nonce=nonce)
                self.assertEqual(stream.getvalue(), "")
                self.assertIsNone(self.owner)
                self.assertEqual(self.native_calls, [])

    def test_active_precedes_only_original_native_and_namespace_retirement_ack(self):
        observed = []
        fixture = self

        class RecordingStream(io.StringIO):
            def write(self, value):
                if " ACTIVE" in value:
                    observed.append("active")
                    fixture.assertTrue(fixture.owner.operation.image_ready)
                    fixture.assertTrue(fixture.owner.operation.active)
                    fixture.assertTrue(fixture.owner.authority._written)
                    fixture.assertFalse(fixture.owner.operation.physically_retired)
                    fixture.assertIsNotNone(fixture.owner.source_fd)
                elif " RETIRED" in value:
                    observed.append("retired")
                    fixture.assertTrue(fixture.owner.operation.physically_retired)
                    fixture.assertIsNone(fixture.owner.source_fd)
                    fixture.assertFalse(fixture.owner.session._created)
                    fixture.assertFalse(fixture.owner.authority._created)
                    fixture.assertFalse(fixture.owner.bootstrap._created)
                    fixture.assertFalse(fixture.owner.alias._created)
                return super().write(value)

        stream = RecordingStream()
        self.assertEqual(self.run_lifecycle(stream), 78)
        self.assertEqual(observed, ["active", "retired"])
        self.assertEqual(
            stream.getvalue(),
            "ERGOPTI_MANAGED_DAEMON_V1 0123456789abcdef0123456789abcdef ACTIVE\n"
            "ERGOPTI_MANAGED_DAEMON_V1 0123456789abcdef0123456789abcdef RETIRED 78\n",
        )
        self.assertEqual(self.binary.stat().st_nlink, 1)

    def test_active_publication_reentry_cancels_before_wait_without_false_success(self):
        fixture = self

        class CancelStream(io.StringIO):
            def write(self, value):
                if " ACTIVE" in value:
                    fixture.owner.cancelled = True
                return super().write(value)

        stream = CancelStream()
        with self.assertRaisesRegex(self.subject.ServeRefusal, "cancelled"):
            self.run_lifecycle(stream)
        self.assertEqual(stream.getvalue().count(" ACTIVE\n"), 1)
        self.assertEqual(stream.getvalue().count(" RETIRED 78\n"), 1)
        self.assertTrue(self.owner.operation.physically_retired)
        self.assertIsNone(self.owner.source_fd)

    def test_publication_failure_preserves_primary_and_exact_physical_cleanup(self):
        primary = OSError("independent private sink refusal")

        class RefusedStream(io.StringIO):
            def write(self, value):
                raise primary

        with self.assertRaises(self.subject.ServeRefusal) as caught:
            self.run_lifecycle(RefusedStream())
        self.assertIs(caught.exception.primary, primary)
        self.assertIs(caught.exception.cleanup, primary)
        self.assertTrue(self.owner.operation.physically_retired)
        self.assertIsNone(self.owner.source_fd)
        self.assertEqual(self.binary.stat().st_nlink, 1)

    def test_pending_native_cleanup_never_emits_retired_or_releases_source(self):
        stream = io.StringIO()
        original = self.subject.ServeOwner
        with patch.object(original, "retire", return_value=False):
            with self.assertRaisesRegex(self.subject.ServeRefusal, "cleanup"):
                self.run_lifecycle(stream)
        self.assertEqual(stream.getvalue().count(" ACTIVE\n"), 1)
        self.assertNotIn("RETIRED", stream.getvalue())
        self.assertFalse(self.owner.operation.physically_retired)
        self.assertIsNotNone(self.owner.source_fd)
        self.assertTrue(self.owner.session._created)
        self.owner.cancelled = False
        self.assertTrue(self.owner.retire(5))

    def test_partial_preparation_failure_keeps_primary_after_real_retirement(self):
        original_prepare = self.subject.ServeOwner.prepare
        primary = RuntimeError("independent post-prepare refusal")

        def fail_after_prepare(owner):
            original_prepare(owner)
            raise primary

        stream = io.StringIO()
        with self.assertRaises(RuntimeError) as caught:
            self.run_lifecycle(stream, prepare=fail_after_prepare)
        self.assertIs(caught.exception, primary)
        self.assertNotIn("ACTIVE", stream.getvalue())
        self.assertEqual(stream.getvalue().count(" RETIRED 78\n"), 1)
        self.assertTrue(self.owner.operation.physically_retired)
        self.assertIsNone(self.owner.source_fd)
        self.assertEqual(self.binary.stat().st_nlink, 1)

    def test_operation_refusal_names_its_primary_and_cleanup_failures(self):
        # Field run 2026-11-05: a failed startup whose cleanup failed too printed only "operation"
        def raised(error):
            try:
                raise error
            except RuntimeError as caught:
                return caught

        refusal = self.subject.ServeRefusal(
            "operation",
            primary=raised(RuntimeError("bind refused")),
            cleanup=raised(RuntimeError("retire refused")),
        )
        facts = self.subject.serve_refusal_facts(refusal)
        self.assertRegex(
            facts, r"^operation, primary=RuntimeError at \S+:\d+ raised, cleanup=RuntimeError at "
        )
        self.assertNotIn("/", facts)
        self.assertEqual(
            self.subject.serve_refusal_facts(self.subject.ServeRefusal("state")), "state"
        )
        # Field run 2026-11-05: the cleanup debt is recorded, never raised, so it
        # has no traceback; naming it raised IndexError and lost the whole line.
        debt = self.subject.ServeRefusal(
            "cleanup",
            primary=RuntimeError("admission"),
            facts={"guardian_refused": 70, "guardian_status": 0},
        )
        nested = self.subject.serve_refusal_facts(
            self.subject.ServeRefusal(
                "operation", primary=raised(RuntimeError("bind")), cleanup=debt
            )
        )
        self.assertRegex(
            nested,
            r"^operation, primary=RuntimeError at \S+:\d+ raised, cleanup=cleanup, "
            r"cleanup_guardian_refused=70, cleanup_guardian_status=0, cleanup_primary=RuntimeError$",
        )

    def test_legacy_serve_without_binding_emits_no_new_protocol_bytes(self):
        stream = io.StringIO()
        self.assertEqual(self.run_lifecycle(stream, nonce=None), 78)
        self.assertEqual(stream.getvalue(), "")
        self.assertTrue(self.owner.operation.physically_retired)
        self.assertIsNone(self.owner.source_fd)

    def test_actual_peer_terminal_zero_uses_original_wait_and_all_cleanup_acks(self):
        source = self.launcher.read_text()
        active = "            print('V1 ACTIVE', flush=True)\n"
        self.assertEqual(source.count(active), 1)
        acknowledgment = self.app / "lifecycle-active-ack"
        self.assertFalse(acknowledgment.exists())
        terminal = (
            active
            + "            import select\n"
            + "            ack = pathlib.Path(__file__).parents[2] / 'lifecycle-active-ack'\n"  # move-folder: history
            + "            while not ack.exists():\n"
            + "                if select.select([sys.stdin], [], [], 0.01)[0]:\n"
            + "                    command = sys.stdin.readline()\n"
            + "                    if command in ('CANCEL\\n', ''): break\n"
            + "                    raise RuntimeError('unexpected private control')\n"
            + "            child.terminate(); child.wait()\n"
            + "            print('V1 OUTGOING_CLOSED 0', flush=True)\n"
            + "            print('V1 BOOTSTRAP_CLOSED 0', flush=True)\n"
            + "            print('V1 RETIRED 0 1 1 0 0 0 0', flush=True)\n"
            + "            break\n"
        )
        # Only this independent actual POSIX peer completes its real child.
        # Production wait(), guardian EOF/reap and native closure stay unchanged.
        self.launcher.write_text(source.replace(active, terminal))
        original = self.subject.ServeOwner

        def acquire(*args, register, **kwargs):
            def capture(owner):
                self.owner = owner
                register(owner)

            return original(*args, register=capture, **kwargs)

        fixture = self

        class ActiveAcknowledgmentStream(io.StringIO):
            def write(self, value):
                count = super().write(value)
                expected = "ERGOPTI_MANAGED_DAEMON_V1 " + "cd" * 16 + " ACTIVE\n"
                if self.getvalue() == expected:
                    fixture.assertTrue(fixture.owner.authority._written)
                    fixture.assertFalse(acknowledgment.exists())
                    # print() writes the payload and newline separately. Only
                    # the complete outer frame may release private peer exit.
                    acknowledgment.write_text("ACTIVE")
                return count

        stream = ActiveAcknowledgmentStream()
        with (
            patch.object(self.subject, "NATIVE_PRODUCTION_QUALIFIED", True),
            patch.object(self.subject, "ServeOwner", side_effect=acquire),
            patch.object(sys, "stdout", stream),
        ):
            self.assertEqual(self.subject.serve(11434, 5, 60, 5, caller_nonce="cd" * 16), 0)
        self.assertEqual(
            stream.getvalue(),
            "ERGOPTI_MANAGED_DAEMON_V1 " + "cd" * 16 + " ACTIVE\n"
            "ERGOPTI_MANAGED_DAEMON_V1 " + "cd" * 16 + " RETIRED 0\n",
        )
        self.assertEqual(acknowledgment.read_text(), "ACTIVE")
        self.assertEqual(self.owner.operation._retired, (0, (0, 0, 0)))
        self.assertEqual(self.owner.operation._outgoing_closed, 0)
        self.assertEqual(self.owner.operation._bootstrap_closed, 0)
        self.assertEqual(self.owner.operation.process.returncode, 0)
        self.assertEqual(self.owner.operation._eof, {"stdout", "stderr"})
        self.assertTrue(self.owner.operation.physically_retired)
        self.assertIsNone(self.owner.operation.process.stdin)
        self.assertIsNone(self.owner.operation.process.stdout)
        self.assertIsNone(self.owner.operation.process.stderr)
        self.assertIsNone(self.owner.source_fd)
        for owner in (self.owner.authority, self.owner.bootstrap, self.owner.session):
            self.assertFalse(owner._created)
            self.assertIsNone(owner._file_fd)
            self.assertIsNone(owner._directory_fd)
        self.assertFalse(self.owner.alias._created)
        self.assertFalse(self.owner.alias._fds)
        self.assertEqual(self.binary.stat().st_nlink, 1)

    def readiness_peer(self, mode="good", *, prepare=True):
        """Real helper processes with modeled wire/socket evidence, never Darwin credit."""
        payload = self.app / "api-fixture.json"
        role_peer = r"""
import hashlib, hmac, json, pathlib, struct, sys, time

if len(sys.argv) > 1 and sys.argv[1] in ('--managed-ollama-listener-probe', '--managed-ollama-api-worker'):
    request = json.loads(sys.stdin.buffer.readline())
    with open(pathlib.Path(__file__).parents[2] / 'api-executables.txt', 'a') as seen:  # move-folder: history
        seen.write(request['executable'] + '\n')
    fixture = json.loads((pathlib.Path(__file__).parents[2] / 'api-fixture.json').read_text())  # move-folder: history
    session, identity = fixture['session'], fixture['listener']
    mode = fixture['mode']
    def frame(tag, value):
        value = value if isinstance(value, bytes) else json.dumps(value).encode()
        raw = tag + value
        sys.stdout.buffer.write(struct.pack('>I', len(raw)) + raw)
        sys.stdout.buffer.flush()
    if mode == 'wait':
        time.sleep(60)
    if mode == 'foreign':
        identity['pid'] += 1
    if request.get('method'):
        assert request['method'] == 'GET' and request['path'] == '/api/ergopti-native-http-admission'
        headers = dict(request['headers'])
        assert 'X-Ergopti-Native-Operation' not in headers
        challenge = headers['X-Ergopti-Native-Challenge']
        value = {'version':1, 'capability':'ERGOPTI_OLLAMA_NATIVE_HTTP_V1',
                 'pid':identity['pid'], 'source_commit':session['source_commit'],
                 'asset_sha256':session['asset_sha256'], 'binary_sha256':session['binary_sha256'],
                 'device':session['device'], 'inode':session['inode'], 'port':session['port'],
                 'lease_id':hashlib.sha256(session['token'].encode()).hexdigest()}
        body = json.dumps(value, separators=(',', ':')).encode()
        signature = hmac.new(session['token'].encode(),
            b'ERGOPTI_NATIVE_RESPONSE_V1\n' + challenge.encode() + b'\n' + body,
            hashlib.sha256).hexdigest()
        if mode == 'wrong-hmac':
            signature = '0' * 64
        frame(b'H', {'version':1, 'status':200, 'headers':[['X-Ergopti-Native-Proof', signature]]})
        frame(b'D', body)
    frame(b'C', {'version':1, 'success':True, 'reason':'complete', 'listener':identity})
    raise SystemExit(0)
"""
        self.launcher.write_text("#!" + sys.executable + "\n" + role_peer + PEER)
        self.launcher.chmod(0o755)
        if not prepare:
            return
        owner = self.prepare().start()
        self.readiness_payload(owner, mode)
        return owner

    def readiness_payload(self, owner, mode="good"):
        (self.app / "api-fixture.json").write_text(
            json.dumps(
                {
                    "session": owner.session.data,
                    "listener": owner.operation.listener,
                    "mode": mode,
                }
            )
        )

    def test_readiness_uses_original_listener_session_and_closes_both_helpers(self):
        owner = self.readiness_peer()
        original_deadline = owner.deadline
        self.assertIs(owner.acquire_readiness(), owner)
        self.assertTrue(owner._api_ready)
        self.assertTrue(owner._api_admission.admitted)
        self.assertFalse(owner._api_admission.submitted)
        self.assertEqual(owner._api_admission.listener, owner.operation.listener)
        self.assertEqual(owner.deadline, original_deadline)
        self.assertEqual(len(owner._api_responses), 2)
        # The launcher's API worker refuses (exit 64) any path but the canonical one.
        self.assertEqual(
            (self.app / "api-executables.txt").read_text().splitlines(),
            [str(self.binary), str(self.binary)],
        )
        for record in owner._api_responses:
            self.assertTrue(record["closed"])
            response = record["response"]
            self.assertEqual(response._absolute, original_deadline)
            self.assertEqual(response._process.returncode, 0)
            self.assertTrue(response._process.stdout.closed)
            self.assertTrue(response._process.stdin.closed)
        self.assertTrue(owner.retire(5))
        self.assertTrue(owner.operation.physically_retired)

    def test_readiness_foreign_listener_never_sends_session_request(self):
        owner = self.readiness_peer("foreign")
        with self.assertRaises(self.subject.AUTHORITY.POLICY.AuthorityRefusal):
            owner.acquire_readiness()
        self.assertFalse(owner._api_ready)
        self.assertEqual(len(owner._api_responses), 1)
        self.assertTrue(owner._api_responses[0]["closed"])
        self.assertTrue(owner.retire(5))

    def test_readiness_wrong_hmac_never_grants_ready_and_retires_real_helpers(self):
        owner = self.readiness_peer("wrong-hmac")
        with self.assertRaises(self.subject.PULL.POLICY.RuntimeRefusal):
            owner.acquire_readiness()
        self.assertFalse(owner._api_ready)
        self.assertFalse(owner._api_admission.admitted)
        self.assertEqual(len(owner._api_responses), 2)
        self.assertTrue(all(value["closed"] for value in owner._api_responses))
        self.assertTrue(owner.retire(5))

    def test_readiness_expired_serve_clock_cannot_be_renewed(self):
        owner = self.readiness_peer()
        original_deadline = owner.deadline
        with patch.object(self.subject.time, "monotonic", return_value=original_deadline):
            with self.assertRaises(self.subject.ServeRefusal) as raised:
                owner.acquire_readiness()
        self.assertEqual(str(raised.exception), "deadline")
        self.assertEqual(owner._api_responses, [])
        self.assertFalse(owner._api_ready)
        self.assertEqual(owner.deadline, original_deadline)
        self.assertTrue(owner.retire(5))

    def test_readiness_cancelled_before_acquisition_keeps_original_daemon_for_retirement(self):
        owner = self.readiness_peer()
        owner.cancelled = True
        with self.assertRaises(self.subject.ServeRefusal) as raised:
            owner.acquire_readiness()
        self.assertEqual(str(raised.exception), "cancelled")
        self.assertEqual(owner._api_responses, [])
        self.assertFalse(owner.operation.physically_retired)
        self.assertTrue(owner.retire(5))

    def test_readiness_close_uncertainty_is_retained_and_never_retried(self):
        owner = self.readiness_peer()
        original = self.subject.API.ENGINE.NativeHTTPResponse.close
        primary = RuntimeError("independent helper close uncertainty")
        calls = []

        def close(response):
            calls.append(response)
            original(response)
            raise primary

        with patch.object(self.subject.API.ENGINE.NativeHTTPResponse, "close", close):
            with self.assertRaises(RuntimeError) as raised:
                owner.acquire_readiness()
        self.assertIs(raised.exception, primary)
        self.assertEqual(len(calls), 1)
        self.assertFalse(owner._api_ready)
        self.assertFalse(owner.retire(5))
        self.assertFalse(owner.retire(5))
        self.assertEqual(len(calls), 1)
        self.assertTrue(owner.alias._created)
        self.assertIsNotNone(owner.source_fd)
        # The injected refusal occurred after genuine closure. Explicit fixture
        # evidence discharges only fixture debt so our native peer is not orphaned.
        record = owner._api_responses[0]
        self.assertTrue(record["response"]._closed)
        self.assertEqual(record["response"]._process.returncode, 0)
        record["closed"] = True
        owner._cleanup_debt = None
        self.assertTrue(owner.retire(5))

    def test_readiness_registration_reentry_retains_daemon_and_refuses_publication(self):
        owner = self.readiness_peer()
        original = owner._register_api_response
        observations = []

        def register(response):
            accepted = original(response)
            observations.append(owner.retire(5))
            return accepted

        with patch.object(owner, "_register_api_response", side_effect=register):
            with self.assertRaises(self.subject.API.ENGINE.NativeHTTPError) as raised:
                owner.acquire_readiness()
        self.assertEqual(raised.exception.reason, "protocol")
        self.assertIsNotNone(owner._retirement_deadline)
        self.assertEqual(observations, [False])
        self.assertFalse(owner._api_ready)
        self.assertTrue(owner._api_responses[0]["closed"])
        self.assertTrue(owner.retire(5))

    def test_optional_readiness_requires_caller_binding_before_any_owner_acquisition(self):
        with patch.object(self.subject, "ServeOwner") as owner:
            with self.assertRaises(self.subject.ServeRefusal):
                self.subject.serve(11434, 5, 60, 5, acquire_readiness=True)
            owner.assert_not_called()
        # The macOS driver starts no other Ollama, so the native owner is open.
        self.assertTrue(self.subject.NATIVE_PRODUCTION_QUALIFIED)

    def test_optional_cli_publishes_ready_only_after_original_socket_session_join(self):
        self.readiness_peer(prepare=False)
        fixture = self
        original_constructor = self.subject.ServeOwner
        original_start = original_constructor.start

        def acquire(*args, register, **kwargs):
            def capture(owner):
                fixture.owner = owner
                register(owner)

            return original_constructor(*args, register=capture, **kwargs)

        def start(owner):
            result = original_start(owner)
            fixture.readiness_payload(owner)
            return result

        class ReadyAcknowledgmentStream(io.StringIO):
            def write(self, value):
                count = super().write(value)
                expected = (
                    "ERGOPTI_MANAGED_DAEMON_V1 " + "ef" * 16 + " ACTIVE\n"
                    "ERGOPTI_MANAGED_DAEMON_V1 " + "ef" * 16 + " READY\n"
                )
                if self.getvalue() == expected:
                    fixture.assertTrue(fixture.owner._api_admission.admitted)
                    fixture.assertTrue(fixture.owner._api_ready)
                    fixture.assertTrue(all(row["closed"] for row in fixture.owner._api_responses))
                    fixture.owner.cancelled = True
                return count

        stream = ReadyAcknowledgmentStream()
        error = io.StringIO()
        argv = [
            "managed_ollama_serve.py",
            "--port",
            "11434",
            "--timeout",
            "5",
            "--idle-timeout",
            "60",
            "--retirement-timeout",
            "5",
            "--caller-nonce",
            "ef" * 16,
            "--acquire-readiness",
        ]
        with (
            patch.object(self.subject, "NATIVE_PRODUCTION_QUALIFIED", True),
            patch.object(original_constructor, "start", start),
            patch.object(self.subject, "ServeOwner", side_effect=acquire),
            patch.object(sys, "stdout", stream),
            patch.object(sys, "stderr", error),
            patch.object(sys, "argv", argv),
        ):
            self.assertEqual(self.subject.main(), 78)
        self.assertEqual(error.getvalue(), "Managed Ollama daemon admission refused: cancelled.\n")
        self.assertEqual(
            stream.getvalue(),
            "ERGOPTI_MANAGED_DAEMON_V1 " + "ef" * 16 + " ACTIVE\n"
            "ERGOPTI_MANAGED_DAEMON_V1 " + "ef" * 16 + " READY\n"
            "ERGOPTI_MANAGED_DAEMON_V1 " + "ef" * 16 + " RETIRED 78\n",
        )
        self.assertFalse(self.owner._api_ready)
        self.assertTrue(self.owner.operation.physically_retired)
        self.assertIsNone(self.owner.source_fd)
        self.assertTrue(all(row["closed"] for row in self.owner._api_responses))

    def test_readiness_rejects_changed_original_helper_before_any_api_child(self):
        owner = self.readiness_peer()
        original_bytes = self.launcher.read_bytes()
        # This is a genuine changed named/held file, not an injected trust result.
        self.launcher.write_bytes(original_bytes + b"\n# independent changed helper bytes\n")
        try:
            with self.assertRaises(RuntimeError) as raised:
                owner.acquire_readiness()
            self.assertEqual(str(raised.exception), "helper")
            self.assertFalse(owner._api_ready)
            self.assertEqual(owner._api_responses, [])
            self.assertFalse(owner.operation.physically_retired)
        finally:
            self.launcher.write_bytes(original_bytes)
        self.assertTrue(owner.retire(5))

    def test_readiness_resolver_helper_mutation_refuses_before_api_child(self):
        owner = self.readiness_peer()
        original_bytes = self.launcher.read_bytes()
        original_resolve = self.subject.API.ENGINE._resolve_worker
        observations = []

        def resolve():
            executable = original_resolve()
            self.launcher.write_bytes(original_bytes + b"\n# changed during actual resolver seam\n")
            observations.append(executable)
            return executable

        try:
            with patch.object(self.subject.API.ENGINE, "_resolve_worker", side_effect=resolve):
                with self.assertRaises(RuntimeError) as raised:
                    owner.acquire_readiness()
            self.assertEqual(str(raised.exception), "helper")
            self.assertEqual(observations, [str(self.launcher)])
            self.assertFalse(owner._api_ready)
            self.assertEqual(len(owner._api_responses), 1)
            response = owner._api_responses[0]["response"]
            self.assertIsNone(response._process)
            self.assertIsNone(response._selector.get_map())
            self.assertTrue(response._closed)
            self.assertTrue(owner._api_responses[0]["closed"])
            self.assertFalse(owner.operation.physically_retired)
        finally:
            self.launcher.write_bytes(original_bytes)
        self.assertTrue(owner.retire(5))

    def test_readiness_resolver_session_mutation_refuses_before_api_child(self):
        owner = self.readiness_peer()
        original_bytes = owner.session.path.read_bytes()
        original_resolve = self.subject.API.ENGINE._resolve_worker
        observations = []

        def resolve():
            executable = original_resolve()
            owner.session.path.write_bytes(original_bytes + b" ")
            observations.append(executable)
            return executable

        try:
            with patch.object(self.subject.API.ENGINE, "_resolve_worker", side_effect=resolve):
                with self.assertRaises(self.subject.OWNER.ImageRefusal) as raised:
                    owner.acquire_readiness()
            self.assertEqual(str(raised.exception), "session")
            self.assertEqual(observations, [str(self.launcher)])
            self.assertFalse(owner._api_ready)
            self.assertEqual(len(owner._api_responses), 1)
            response = owner._api_responses[0]["response"]
            self.assertIsNone(response._process)
            self.assertIsNone(response._selector.get_map())
            self.assertTrue(response._closed)
            self.assertTrue(owner._api_responses[0]["closed"])
            self.assertFalse(owner.operation.physically_retired)
        finally:
            owner.session.path.write_bytes(original_bytes)
        self.assertTrue(owner.retire(5))


@unittest.skipUnless(os.name == "posix", "Actual private POSIX process owners required")
class ListenerBeforeAPIControls(unittest.TestCase):
    setUp = ProductionServeControls.setUp
    prepare = ProductionServeControls.prepare
    retire = ProductionServeControls.retire
    readiness_peer = ProductionServeControls.readiness_peer
    readiness_payload = ProductionServeControls.readiness_payload

    def test_listener_event_is_consumed_before_original_socket_helpers(self):
        self.readiness_peer(prepare=False)
        self.owner = self.subject.ServeOwner(
            11434,
            5,
            60,
            5,
            listener_event=True,
            register=lambda owner: setattr(self, "owner", owner),
        )
        self.owner.prepare().start()
        self.readiness_payload(self.owner)
        self.owner.acquire_readiness()
        self.assertTrue(self.owner.operation.listener_bound)
        self.assertTrue(self.owner._api_ready)
        self.assertEqual(len(self.owner._api_responses), 2)
        self.assertTrue(all(row["closed"] for row in self.owner._api_responses))
        self.assertTrue(self.owner.retire(5))
        self.assertFalse(self.owner._api_ready)

    def test_expired_event_join_refuses_before_any_socket_helper_and_retains_daemon(self):
        self.readiness_peer(prepare=False)
        self.owner = self.subject.ServeOwner(
            11434,
            5,
            60,
            5,
            listener_event=True,
            register=lambda owner: setattr(self, "owner", owner),
        )
        self.owner.prepare().start()
        self.readiness_payload(self.owner)
        self.owner.operation._startup_deadline = 0
        with self.assertRaises(self.subject.OWNER.ImageRefusal):
            self.owner.acquire_readiness()
        self.assertEqual(self.owner._api_responses, [])
        self.assertFalse(self.owner._api_ready)
        self.assertFalse(self.owner.operation.physically_retired)
        self.assertTrue(self.owner.retire(5))

    def test_cancel_drains_matching_late_listener_event_without_granting_api_readiness(self):
        # The actual private peer deliberately emits no event during ACTIVATE;
        # it emits exactly one matching event only after receiving CANCEL.
        before = """            if request.get('listener_event') is True:
                print('V1 LISTENER_BOUND', session.name[7:-5], flush=True)
"""
        self.assertEqual(PEER.count(before), 1)
        peer = PEER.replace(before, "")
        before_cancel = "        elif line == 'CANCEL\\n' or line == '':\n"
        self.assertEqual(peer.count(before_cancel), 1)
        peer = peer.replace(
            before_cancel,
            before_cancel
            + "            if request.get('listener_event') is True:\n"
            + "                print('V1 LISTENER_BOUND', session.name[7:-5], flush=True)\n",
        )
        with patch.dict(globals(), {"PEER": peer}):
            self.readiness_peer(prepare=False)
        self.owner = self.subject.ServeOwner(
            11434,
            5,
            60,
            5,
            listener_event=True,
            register=lambda owner: setattr(self, "owner", owner),
        )
        self.owner.prepare().start()
        self.readiness_payload(self.owner)
        operation = self.owner.operation
        self.assertFalse(operation.listener_bound)
        operation._startup_deadline = 0
        with self.assertRaisesRegex(self.subject.OWNER.ImageRefusal, "deadline"):
            self.owner.acquire_readiness()
        self.assertEqual(self.owner._api_responses, [])
        self.assertFalse(self.owner._api_ready)
        self.assertFalse(operation.physically_retired)
        self.assertTrue(self.owner.retire(5))
        self.assertTrue(operation._listener_event_seen)
        self.assertFalse(operation.listener_bound)
        self.assertFalse(operation._protocol_debt)
        self.assertEqual(operation._startup_deadline, 0)
        self.assertTrue(operation.physically_retired)
        self.assertTrue(operation._guardian_retirement_proven)
        self.assertIsNotNone(operation._retired)
        self.assertEqual(operation._outgoing_closed, 0)
        self.assertEqual(operation._bootstrap_closed, 0)
        self.assertEqual(operation._eof, {"stdout", "stderr"})
        self.assertEqual(operation.process.returncode, 0)
        for stream in ("stdin", "stdout", "stderr"):
            self.assertIsNone(getattr(operation.process, stream))
        self.assertIsNone(operation._selector)
        self.assertIsNone(self.owner.source_fd)
        self.assertEqual(self.binary.stat().st_nlink, 1)
        self.assertFalse(self.owner._api_ready)
        self.assertEqual(self.owner._api_responses, [])


@unittest.skipUnless(os.name == "posix", "Actual private POSIX process/file owners required")
class CallerInputControls(unittest.TestCase):
    setUp = ProductionServeControls.setUp
    retire = ProductionServeControls.retire

    @contextlib.contextmanager
    def caller_pipe(self):
        saved = os.dup(0)
        reader, writer = os.pipe()
        state = {"writer": writer}
        try:
            os.dup2(reader, 0)
            os.close(reader)
            reader = None
            identity = os.fstat(0)
            state["identity"] = (identity.st_dev, identity.st_ino)
            yield state
            actual = os.fstat(0)
            self.assertEqual((actual.st_dev, actual.st_ino), state["identity"])
        finally:
            os.dup2(saved, 0)
            os.close(saved)
            if reader is not None:
                os.close(reader)
            if state["writer"] is not None:
                os.close(state["writer"])

    def close_caller(self, state):
        descriptor = state["writer"]
        self.assertIsNotNone(descriptor)
        state["writer"] = None
        os.close(descriptor)

    def actual_cli(self, stream):
        original = self.subject.ServeOwner

        def acquire(*arguments, register, **options):
            def capture(owner):
                self.owner = owner
                register(owner)

            return original(*arguments, register=capture, **options)

        with (
            patch.object(self.subject, "NATIVE_PRODUCTION_QUALIFIED", True),
            patch.object(self.subject, "ServeOwner", side_effect=acquire),
            patch.object(sys, "stdout", stream),
            patch.object(sys, "stderr", io.StringIO()) as diagnostic,
            patch.object(
                sys,
                "argv",
                [
                    "managed_ollama_serve.py",
                    "--port",
                    "11434",
                    "--timeout",
                    "5",
                    "--idle-timeout",
                    "60",
                    "--retirement-timeout",
                    "5",
                    "--caller-nonce",
                    "ab" * 16,
                    "--owned-stdin",
                ],
            ),
        ):
            result = self.subject.main()
        # The reason is one fixed word the driver logs, never a path or a value,
        # then the retained failures' path-free facts (serve_refusal_facts).
        self.assertRegex(
            diagnostic.getvalue(),
            r"\AManaged Ollama daemon admission refused: [a-z_]+(, [a-z_]+=[\w.: -]+)*\.\n\Z",
        )
        self.assertNotIn("/", diagnostic.getvalue())
        return result

    def terminal_ack(self, stream, *, active):
        prefix = "ERGOPTI_MANAGED_DAEMON_V1 " + "ab" * 16
        expected = (prefix + " ACTIVE\n" if active else "") + prefix + " RETIRED 78\n"
        self.assertEqual(stream.getvalue(), expected)
        self.assertTrue(self.owner.operation.physically_retired)
        self.assertIsNotNone(self.owner.operation.process.returncode)
        self.assertIsNone(self.owner.operation._selector)
        self.assertIsNone(self.owner.source_fd)
        for resource in (
            self.owner.alias,
            self.owner.session,
            self.owner.bootstrap,
            self.owner.authority,
        ):
            self.assertFalse(resource._created)
        self.assertEqual(self.binary.stat().st_nlink, 1)

    def active_stream(self, callback):
        fixture = self

        class CompleteLineSink(io.StringIO):
            def write(self, value):
                result = super().write(value)
                if self.getvalue() == "ERGOPTI_MANAGED_DAEMON_V1 " + "ab" * 16 + " ACTIVE\n":
                    fixture.assertTrue(fixture.owner.operation.active)
                    fixture.assertTrue(fixture.owner.authority._written)
                    fixture.assertFalse(fixture.owner.operation.physically_retired)
                    callback()
                return result

        return CompleteLineSink()

    def test_owned_stdin_requires_literal_boolean_and_original_caller_binding(self):
        for value, nonce in ((True, None), (1, "ab" * 16), (None, "ab" * 16), ("true", "ab" * 16)):
            with self.subTest(value=value), patch.object(sys, "stdout", io.StringIO()) as stream:
                with self.assertRaisesRegex(self.subject.ServeRefusal, "protocol"):
                    self.subject.serve(11434, 5, 60, 5, caller_nonce=nonce, owned_stdin=value)
                self.assertEqual(stream.getvalue(), "")
                self.assertIsNone(self.owner)
                self.assertEqual(self.native_calls, [])

    def test_real_eof_before_prepare_refuses_without_native_acquisition(self):
        with self.caller_pipe() as state:
            self.close_caller(state)
            stream = io.StringIO()
            self.assertEqual(self.actual_cli(stream), 78)
            self.assertTrue(self.owner.cancelled)
            self.assertIsNone(self.owner.operation)
            self.assertIsNone(self.owner.source_fd)
            self.assertIsNone(self.owner.session)
            self.assertEqual(self.native_calls, [])
            self.assertEqual(
                stream.getvalue(), "ERGOPTI_MANAGED_DAEMON_V1 " + "ab" * 16 + " RETIRED 78\n"
            )

    def test_complete_active_then_real_eof_retires_original_child_and_namespace(self):
        with self.caller_pipe() as state:
            stream = self.active_stream(lambda: self.close_caller(state))
            self.assertEqual(self.actual_cli(stream), 78)
            self.assertTrue(self.owner.cancelled)
            self.terminal_ack(stream, active=True)

    def test_real_eof_wakes_original_startup_selector_before_image_ready(self):
        anchor = "    print('V1 IMAGE_READY', child.pid, os.geteuid(), '123', '456', request['device'], request['inode'], flush=True)\n"
        source = self.launcher.read_text()
        self.assertEqual(source.count(anchor), 1)
        held = (
            "    if mode.read_text() == 'caller_wait':\n"
            "        assert sys.stdin.readline() in ('CANCEL\\n', '')\n"
            "        child.terminate(); child.wait()\n"
            "        print('V1 OUTGOING_CLOSED 0', flush=True)\n"
            "        print('V1 BOOTSTRAP_CLOSED 0', flush=True)\n"
            "        print('V1 RETIRED 143 1 1 0 0 0 0', flush=True)\n"
            "        raise SystemExit(0)\n"
        )
        self.launcher.write_text(source.replace(anchor, held + anchor, 1))
        (self.app / "mode").write_text("caller_wait")
        with self.caller_pipe() as state:
            original = self.subject.OWNER.selectors.DefaultSelector
            original_register = original.register

            def register(selector, fileobj, events, data=None):
                result = original_register(selector, fileobj, events, data)
                if data == "stdout":
                    self.close_caller(state)
                return result

            with patch.object(original, "register", register):
                stream = io.StringIO()
                self.assertEqual(self.actual_cli(stream), 78)
            self.assertTrue(self.owner.cancelled)
            self.assertFalse(self.owner.operation.image_ready)
            self.terminal_ack(stream, active=False)

    def test_nonempty_caller_input_is_protocol_refusal_not_an_extra_command(self):
        with self.caller_pipe() as state:
            stream = self.active_stream(lambda: os.write(state["writer"], b"X"))
            self.assertEqual(self.actual_cli(stream), 78)
            self.assertTrue(self.owner.cancelled)
            self.terminal_ack(stream, active=True)
            self.assertNotIn("X", stream.getvalue())

    def test_replaced_borrowed_pipe_refuses_and_still_drains_original_guardian(self):
        with self.caller_pipe() as state:
            alternate_reader, alternate_writer = os.pipe()
            try:

                def replace():
                    os.dup2(alternate_reader, 0)
                    actual = os.fstat(0)
                    self.assertNotEqual((actual.st_dev, actual.st_ino), state["identity"])
                    state["identity"] = (actual.st_dev, actual.st_ino)

                stream = self.active_stream(replace)
                self.assertEqual(self.actual_cli(stream), 78)
                self.terminal_ack(stream, active=True)
            finally:
                os.close(alternate_reader)
                os.close(alternate_writer)

    def test_uncertain_original_selector_close_retains_debt_and_never_publishes_retired(self):
        with self.caller_pipe() as state:
            selector_type = self.subject.OWNER.selectors.DefaultSelector
            original_close = selector_type.close
            primary = OSError("independent original selector close uncertainty")
            closes = []

            def close(selector):
                closes.append(selector)
                original_close(selector)
                raise primary

            stream = self.active_stream(lambda: self.close_caller(state))
            with patch.object(selector_type, "close", close):
                self.assertEqual(self.actual_cli(stream), 78)
            self.assertEqual(len(closes), 1)
            self.assertEqual(
                stream.getvalue(), "ERGOPTI_MANAGED_DAEMON_V1 " + "ab" * 16 + " ACTIVE\n"
            )
            self.assertFalse(self.owner.operation.physically_retired)
            self.assertIs(self.owner.operation._close_debt, primary)
            self.assertIs(self.owner._caller_input._close_error, primary)
            self.assertIsNotNone(self.owner.source_fd)
            self.assertTrue(self.owner.session._created)
            self.assertFalse(self.owner.retire(5))
            self.assertEqual(len(closes), 1)
            self.assertIsNone(self.owner.operation.process.stdin)
            self.assertIsNone(self.owner.operation.process.stdout)
            self.assertIsNone(self.owner.operation.process.stderr)
            self.assertIsNotNone(self.owner.operation.process.returncode)
            # Test-owned destruction is separate from producer retirement. The
            # original selector's actual close ran once and raised; never retry
            # its uncertain descriptor or certify native guardian retirement.
            # The remaining capabilities have never reached an OS close: their
            # original owners stopped at the earlier physical-retirement guard.
            # Capture/refence each still-held capability, remove its test handle
            # before one OS close, and let the test-owned temporary root remove
            # names. All original debt/retirement flags remain unchanged.
            retained = []

            def capture(holder, attribute):
                descriptor = getattr(holder, attribute)
                self.assertIsNotNone(descriptor)
                observed = os.fstat(descriptor)
                retained.append((holder, attribute, descriptor, observed))

            capture(self.owner.operation._default_guardian, "_descriptor")
            capture(self.owner, "source_fd")
            for resource in (self.owner.authority, self.owner.bootstrap, self.owner.session):
                capture(resource, "_file_fd")
                capture(resource, "_directory_fd")
            alias_descriptors = list(self.owner.alias._fds.items())
            alias_identities = {key: os.fstat(descriptor) for key, descriptor in alias_descriptors}
            for holder, attribute, descriptor, observed in retained:
                self.assertEqual(getattr(holder, attribute), descriptor)
                current = os.fstat(descriptor)
                self.assertEqual(
                    (current.st_dev, current.st_ino, current.st_mode),
                    (observed.st_dev, observed.st_ino, observed.st_mode),
                )
                setattr(holder, attribute, None)
                os.close(descriptor)
            for key, descriptor in alias_descriptors:
                self.assertEqual(self.owner.alias._fds[key], descriptor)
                observed = alias_identities[key]
                current = os.fstat(descriptor)
                self.assertEqual(
                    (current.st_dev, current.st_ino, current.st_mode),
                    (observed.st_dev, observed.st_ino, observed.st_mode),
                )
                self.owner.alias._fds.pop(key)
                os.close(descriptor)
            self.assertFalse(self.owner.operation.physically_retired)
            self.assertFalse(self.owner.operation._guardian_retirement_proven)
            self.assertIs(self.owner.operation._close_debt, primary)
            self.assertIs(self.owner._caller_input._close_error, primary)
            self.owner = None


if __name__ == "__main__":
    unittest.main()

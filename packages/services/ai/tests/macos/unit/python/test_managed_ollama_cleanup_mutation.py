"""Pin the GET-only retirement: handoff validation, clocks, request argv and published proof."""

import hashlib
import hmac
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import types
import unittest
from unittest import mock

# ===============================
# ===== 1) Module loading ======
# ===============================

NAME = "managed_ollama_cleanup"
REPOSITORY = Path(__file__).resolve().parents[7]
APP = REPOSITORY / "apps/ergoptia/src/macos/ai/engine/ollama"
SOURCE = Path(
    os.environ.get(
        "ERGOPTI_MUT_SOURCE_DIR",
        REPOSITORY / "packages/services/ai/src/macos/engine/ollama",
    )
)


def load_source(module_name):
    """Run the package source as if it sat in the app mount, where its imports resolve."""
    installed = str(APP / (NAME + ".py"))
    module = types.ModuleType(module_name)
    module.__file__ = installed
    before, bytecode = set(sys.modules), sys.dont_write_bytecode
    sys.dont_write_bytecode = True
    try:
        code = compile((SOURCE / (NAME + ".py")).read_text("utf-8"), installed, "exec")
        exec(code, module.__dict__)
    finally:
        sys.dont_write_bytecode = bytecode
        for added in set(sys.modules) - before:
            if added.startswith("ergopti"):
                del sys.modules[added]
    return module


CLEANUP = load_source("mutation_cleanup")
AUTH = CLEANUP.AUTH
REFUSAL = AUTH.AuthorityRefusal
NONCE, ORIGINAL = "n" * 36, "o" * 36
OPERATION = "1" * 32
BOOT = "01234567-89ab-cdef-0123-456789abcdef"
ADMISSION = "/api/ergopti-native-http-admission"
STARTED = 1_000_000_000_000
RETIREMENT_MS = 5000
DEADLINE = STARTED + RETIREMENT_MS * 1_000_000


# ===============================
# ===== 2) Boot and runtime =====
# ===============================


class BootSessionTests(unittest.TestCase):
    def boot(self, output=BOOT.encode(), *, platform="darwin", timeout=2.5, error=None):
        self.calls = []

        def run(arguments, **keywords):
            self.calls.append((arguments, keywords))
            if error is not None:
                raise error
            return types.SimpleNamespace(stdout=output)

        fake = types.SimpleNamespace(
            run=run,
            PIPE=subprocess.PIPE,
            DEVNULL=subprocess.DEVNULL,
            SubprocessError=subprocess.SubprocessError,
        )
        with (
            mock.patch.object(CLEANUP, "subprocess", fake),
            mock.patch.object(CLEANUP, "sys", types.SimpleNamespace(platform=platform)),
        ):
            return CLEANUP.boot_session(timeout)

    def test_reads_and_normalises_the_boot_identifier(self):
        self.assertEqual(self.boot(("  " + BOOT.upper() + "\n").encode()), BOOT)
        self.assertEqual(
            self.calls,
            [
                (
                    ["/usr/sbin/sysctl", "-n", "kern.bootsessionuuid"],
                    {
                        "stdout": subprocess.PIPE,
                        "stderr": subprocess.DEVNULL,
                        "check": True,
                        "timeout": 2.5,
                    },
                )
            ],
        )

    def test_sub_second_timeout_is_accepted(self):
        self.assertEqual(self.boot(timeout=0.5), BOOT)

    def test_output_is_bounded_to_64_bytes(self):
        self.assertEqual(self.boot(BOOT.encode().ljust(64)), BOOT)
        with self.assertRaises(REFUSAL):
            self.boot(BOOT.encode().ljust(65))

    def test_refuses_without_running_on_bad_platform_or_timeout(self):
        for keywords in (
            {"platform": "linux"},
            {"timeout": 0},
            {"timeout": -1},
            {"timeout": float("inf")},
            {"timeout": float("nan")},
        ):
            with self.subTest(keywords=keywords):
                with self.assertRaises(REFUSAL):
                    self.boot(**keywords)
                self.assertEqual(self.calls, [])

    def test_refuses_failed_command_or_malformed_identifier(self):
        for keywords in (
            {"error": OSError()},
            {"error": subprocess.TimeoutExpired("sysctl", 1)},
            {"output": b""},
            {"output": BOOT.encode() + b"0"},
            {"output": BOOT.replace("-", "").encode()},
        ):
            with self.subTest(keywords=keywords):
                with self.assertRaises(REFUSAL):
                    self.boot(**keywords)


class VerifyRuntimeTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.binary = Path(temporary.name).resolve() / "ollama"
        self.binary.write_bytes(b"x")
        actual = self.binary.stat()
        self.asset = {"source_commit": "a" * 40, "binary_sha256": "b" * 64, "sha256": "c" * 64}
        self.authority = {
            "contract_sha256": hashlib.sha256(b"contract").hexdigest(),
            "catalogue_sha256": hashlib.sha256(b"catalogue").hexdigest(),
            "source_alias": None,
            "executable": str(self.binary),
            "session": {
                "source_commit": "a" * 40,
                "binary_sha256": "b" * 64,
                "asset_sha256": "c" * 64,
                "device": str(actual.st_dev),
                "inode": str(actual.st_ino),
            },
        }
        self.calls = []

    def verify(self, returned=None):
        def native_verify(*positional, **keywords):
            self.calls.append((positional, keywords))
            return returned or self.binary

        runtime = CLEANUP.RUNTIME
        inputs = (b"contract", b"catalogue", "macos-arm64", {"k": 1}, self.asset)
        with (
            mock.patch.object(runtime, "inputs", lambda: inputs),
            mock.patch.object(runtime, "native_verify", native_verify),
            mock.patch.object(runtime, "owned_directory", lambda: Path("/owned")),
            mock.patch.object(CLEANUP.POLICY, "receipt", lambda *values: ("receipt", values)),
        ):
            CLEANUP.verify_runtime(self.authority, 12.5)

    def test_admits_the_exact_runtime_without_alias_keywords(self):
        self.verify()
        receipt = ("receipt", (b"contract", b"catalogue", "macos-arm64", self.asset))
        self.assertEqual(self.calls, [((Path("/owned"), {"k": 1}, self.asset, receipt, 12.5), {})])

    def test_alias_authority_verifies_the_alias_with_its_identity(self):
        self.authority["source_alias"] = {"nonce": "x"}
        self.verify()
        session = self.authority["session"]
        self.assertEqual(
            self.calls[0][1],
            {
                "source_alias": {"nonce": "x"},
                "source_identity": {"device": session["device"], "inode": session["inode"]},
            },
        )

    def test_refuses_each_changed_identity(self):
        cases = [(self.authority, "contract_sha256"), (self.authority, "catalogue_sha256")]
        cases.append((self.authority, "executable"))
        cases += [
            (self.authority["session"], name)
            for name in ("source_commit", "binary_sha256", "asset_sha256", "device", "inode")
        ]
        for owner, name in cases:
            with self.subTest(name=name):
                original = owner[name]
                owner[name] = "0"
                with self.assertRaises(REFUSAL):
                    self.verify()
                owner[name] = original

    def test_identity_is_that_of_the_path_itself_not_of_a_link_target(self):
        link = self.binary.with_name("link")
        link.symlink_to(self.binary)
        self.authority["executable"] = str(link)
        with self.assertRaises(REFUSAL):
            self.verify(link)


# ==============================
# ===== 3) Handoff fixture =====
# ==============================

LISTENER = {
    "pid": 4321,
    "uid": os.geteuid(),
    "start_seconds": "10",
    "start_microseconds": "20",
    "device": "7",
    "inode": "8",
}
SESSION = {
    "version": 1,
    "token": "a" * 64,
    "source_commit": "b" * 40,
    "binary_sha256": "c" * 64,
    "asset_sha256": "d" * 64,
    "device": "7",
    "inode": "8",
    "port": "11434",
}


class Response:
    def __init__(self, world, headers):
        self.world = world
        challenge = dict(headers)["X-Ergopti-Native-Challenge"]
        body = {
            "version": 1,
            "capability": "ERGOPTI_OLLAMA_NATIVE_HTTP_V1",
            "pid": LISTENER["pid"],
            "lease_id": hashlib.sha256(SESSION["token"].encode()).hexdigest(),
            "operation_id": OPERATION,
            "operation_state": world.state,
            "native_helpers": 0,
            "background_downloads": 0,
        }
        body.update({name: SESSION[name] for name in SESSION if name not in ("version", "token")})
        payload = json.dumps(body).encode()
        signed = b"ERGOPTI_NATIVE_RESPONSE_V1\n" + challenge.encode() + b"\n" + payload
        proof = hmac.new(SESSION["token"].encode(), signed, hashlib.sha256).hexdigest()
        self.headers = [("X-Ergopti-Native-Proof", proof)]
        self.size = len(payload)
        self.chunks = [payload[:10], payload[10:], b""]
        self.status = world.status
        self.listener = world.observed

    def __enter__(self):
        return self

    def __exit__(self, *unused):
        if self.world.exit_error is not None:
            raise self.world.exit_error

    def read(self):
        self.world.during_read()
        return self.chunks.pop(0)


class Handoff(unittest.TestCase):
    """A real sealed operation on disk, with an injected listener and clock."""

    alias = None

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        anchor = self.root / "anchor"
        anchor.touch(0o600)
        anchor.chmod(0o600)
        observed = anchor.stat()
        anchor_ref = {
            "path": str(anchor),
            "device": str(observed.st_dev),
            "inode": str(observed.st_ino),
        }
        owner = types.SimpleNamespace(
            admitted=True,
            submitted=False,
            listener=dict(LISTENER),
            session=dict(SESSION),
            executable="/owned/ollama",
            operation=OPERATION,
            contract_sha256="e" * 64,
            catalogue_sha256="f" * 64,
            source_alias=self.alias,
        )
        policy = {"retirement_ms": RETIREMENT_MS, "idle_ms": 2500, "maximum_bytes": 4096}
        clock = types.SimpleNamespace(monotonic_ns=lambda: STARTED)
        with mock.patch.object(AUTH, "time", clock):
            files = AUTH.OperationFiles(anchor_ref, ORIGINAL)
            files.bind(owner, policy, CLEANUP.POLICY.private_session, CLEANUP.PORTS.listener)
            files.seal_window(DEADLINE / 1_000_000_000, lambda timeout: BOOT)
            files.close()
        sealed = anchor.read_bytes()
        self.directory = Path(str(anchor) + ".operation")
        self.value = {
            "version": 1,
            "nonce": NONCE,
            "original_nonce": ORIGINAL,
            "original_worker_status": 78,
            "operation": OPERATION,
            "anchor": dict(anchor_ref, sha256=hashlib.sha256(sealed).hexdigest()),
            "receipt_path": str(self.root / "receipt"),
        }
        self.now = STARTED
        self.state, self.status, self.observed = "retired", 200, dict(LISTENER)
        self.exit_error = None
        self.during_read = lambda: None
        self.requests, self.boots, self.verifications = [], [], []
        self.boot_value = BOOT

    def open_request(self, *positional, **keywords):
        self.requests.append((positional, keywords))
        return Response(self, positional[7])

    def receive(self, mode="original-window", timeout=5.0, **keywords):
        ports = types.SimpleNamespace(
            listener=CLEANUP.PORTS.listener, open_request=self.open_request
        )

        def boot(remaining):
            self.boots.append(remaining)
            return self.boot_value

        keywords.setdefault("verify", lambda *values: self.verifications.append(values))
        keywords.setdefault("boot", boot)
        keywords.setdefault("ports", ports)
        return CLEANUP.receive(
            self.value, mode=mode, timeout=timeout, now_ns=lambda: self.now, **keywords
        )

    def proof(self, **changes):
        anchor = json.loads(Path(self.value["anchor"]["path"]).read_bytes())
        expected = {
            "version": 1,
            "nonce": NONCE,
            "original_nonce": ORIGINAL,
            "original_worker_status": 78,
            "operation": OPERATION,
            "authority_sha256": anchor["authority"]["sha256"],
            "window_sha256": anchor["window"]["sha256"],
            "state": "pending",
            "worker_status": 78,
            "request_reaped": True,
            "daemon_operation_retired": False,
            "source_admitted": False,
            "listener_bound": False,
        }
        expected.update(changes)
        return expected

    def retired(self):
        return self.proof(
            state="retired",
            worker_status=0,
            daemon_operation_retired=True,
            source_admitted=True,
            listener_bound=True,
        )


# ======================
# ===== 4) receive =====
# ======================


class ReceiveTests(Handoff):
    def test_retired_daemon_operation_is_proved_by_one_authenticated_get(self):
        self.now = STARTED + 1_000_000_000
        descriptors = len(os.listdir("/proc/self/fd"))
        self.assertEqual(self.receive(), self.retired())
        self.assertEqual(len(os.listdir("/proc/self/fd")), descriptors)
        self.assertEqual(self.boots, [4.0])
        self.assertEqual(self.verifications[0][1], DEADLINE / 1_000_000_000)
        self.assertEqual(self.verifications[0][0]["operation"], OPERATION)
        [(arguments, keywords)] = self.requests
        self.assertEqual(keywords, {})
        self.assertEqual(
            arguments[:7],
            ("/owned/ollama", "7", "8", 11434, LISTENER, "GET", ADMISSION),
        )
        headers = dict(arguments[7])
        self.assertEqual(headers["X-Ergopti-Native-Operation"], OPERATION)
        self.assertEqual(headers["X-Ergopti-Native-Body-SHA256"], hashlib.sha256(b"").hexdigest())
        signed = "\n".join(
            (
                "ERGOPTI_NATIVE_AUTH_V1",
                "GET",
                "127.0.0.1:11434",
                ADMISSION,
                hashlib.sha256(b"").hexdigest(),
                OPERATION,
                headers["X-Ergopti-Native-Challenge"],
            )
        )
        self.assertEqual(
            headers["X-Ergopti-Native-Session"],
            hmac.new(SESSION["token"].encode(), signed.encode(), hashlib.sha256).hexdigest(),
        )
        self.assertEqual(arguments[8:], ("", 4.0, 2.5))

    def test_active_operation_stays_pending_with_a_bound_listener(self):
        self.state = "active"
        self.assertEqual(self.receive(), self.proof(source_admitted=True, listener_bound=True))

    def test_non_200_and_foreign_listener_leave_the_listener_unbound(self):
        for name, value in (("status", 204), ("observed", dict(LISTENER, pid=1))):
            with self.subTest(name=name):
                original = getattr(self, name)
                setattr(self, name, value)
                self.assertEqual(self.receive(), self.proof(source_admitted=True))
                setattr(self, name, original)

    def test_listener_restarted_under_the_same_process_id_is_refused(self):
        self.observed = dict(LISTENER, start_seconds="11")
        self.assertEqual(self.receive(), self.proof(source_admitted=True))

    def test_sub_second_timeout_is_accepted_in_the_original_window(self):
        self.assertEqual(self.receive(timeout=0.5), self.retired())

    def test_response_bytes_are_bounded_by_the_original_policy(self):
        size = Response(self, [("X-Ergopti-Native-Challenge", "0" * 64)]).size
        for maximum, bound in ((size, True), (size - 1, False)):
            with self.subTest(maximum=maximum):
                real = AUTH.ReadOperation

                def limited(*values, limit=maximum):
                    store = real(*values)
                    store.value["policy"]["maximum_bytes"] = limit
                    return store

                with mock.patch.object(AUTH, "ReadOperation", limited):
                    self.assertEqual(self.receive()["listener_bound"], bound)

    def test_context_exit_failure_prevents_the_acknowledgement(self):
        self.exit_error = RuntimeError()
        self.assertEqual(self.receive(), self.proof(source_admitted=True))

    def test_refused_request_admits_no_source(self):
        def refuse(*values, **keywords):
            raise OSError()

        ports = types.SimpleNamespace(listener=CLEANUP.PORTS.listener, open_request=refuse)
        self.assertEqual(self.receive(ports=ports), self.proof())

    def test_cancellation_is_reported_as_130(self):
        def cancel(*values):
            raise CLEANUP.Cancelled()

        self.assertEqual(self.receive(verify=cancel), self.proof(worker_status=130))

    def test_clock_before_the_original_start_refuses(self):
        self.now = STARTED - 1
        self.assertEqual(self.receive(), self.proof())
        self.assertEqual(self.boots, [])

    def test_original_window_ends_exactly_at_its_deadline(self):
        self.now = DEADLINE
        self.assertEqual(self.receive(), self.proof())
        self.assertEqual((self.boots, self.requests), ([], []))
        self.now = DEADLINE - 1
        self.assertEqual(self.receive(timeout=99), self.retired())

    def test_another_boot_session_never_reaches_the_runtime(self):
        self.boot_value = BOOT[:-1] + "0"
        self.assertEqual(self.receive(), self.proof())
        self.assertEqual((self.verifications, self.requests), ([], []))

    def test_explicit_cleanup_runs_on_its_own_start(self):
        self.now = DEADLINE + 10_000_000_000
        proof = self.receive("explicit-cleanup", 5, started_ns=self.now - 1_000_000_000)
        self.assertEqual(proof, self.retired())
        self.assertEqual(self.boots, [4.0])
        self.boots.clear()
        self.assertEqual(self.receive("explicit-cleanup"), self.retired())
        self.assertEqual(self.boots, [5.0])
        self.assertEqual(self.receive("explicit-cleanup", started_ns=self.now), self.retired())

    def test_explicit_cleanup_requires_the_sealed_budget_and_a_past_start(self):
        for keywords in (
            {"timeout": 6.0},
            {"timeout": 5.0004},
            {"started_ns": STARTED + 1},
            {"started_ns": float(STARTED)},
        ):
            with self.subTest(keywords=keywords):
                self.assertEqual(self.receive("explicit-cleanup", **keywords), self.proof())
                self.assertEqual(self.boots, [])

    def test_changed_handoff_after_verification_sends_nothing(self):
        def tamper(*unused):
            (self.directory / "extra").touch()

        self.assertEqual(self.receive(verify=tamper), self.proof())
        self.assertEqual(self.requests, [])

    def test_changed_handoff_after_the_response_withholds_retirement(self):
        self.during_read = lambda: (self.directory / "extra").touch()
        self.assertEqual(self.receive(), self.proof(source_admitted=True, listener_bound=True))

    def test_deadline_passing_during_the_response_withholds_retirement(self):
        def expire():
            self.now = DEADLINE

        self.during_read = expire
        self.assertEqual(self.receive(), self.proof(source_admitted=True, listener_bound=True))

    def test_wrong_anchor_publishes_an_unbound_pending_proof(self):
        self.value["anchor"]["sha256"] = "0" * 64
        proof = self.receive()
        self.assertEqual((proof["authority_sha256"], proof["window_sha256"]), ("", ""))
        self.assertEqual((proof["state"], proof["worker_status"]), ("pending", 78))

    def test_every_invalid_handoff_field_raises_before_any_read(self):
        cases = [
            ("version", 2),
            ("version", True),
            ("version", 1.0),
            ("original_worker_status", 77),
            ("original_worker_status", 78.0),
            ("nonce", ORIGINAL),
            ("nonce", "short"),
            ("original_nonce", "short"),
            ("operation", "1" * 31),
            ("extra", 1),
        ]
        for name, value in cases:
            with self.subTest(name=name, value=value):
                original = dict(self.value)
                self.value[name] = value
                with self.assertRaises(REFUSAL):
                    self.receive()
                self.value = original

    def test_invalid_mode_or_timeout_raises(self):
        cases = [("other", 5.0)]
        cases += [
            ("original-window", value) for value in (True, "5", 0, -1, float("inf"), float("nan"))
        ]
        for mode, timeout in cases:
            with self.subTest(mode=mode, timeout=timeout):
                with self.assertRaises(REFUSAL):
                    self.receive(mode, timeout)


class AliasReceiveTests(Handoff):
    alias = {
        "version": 1,
        "nonce": "2" * 32,
        "directory_device": "1",
        "directory_inode": "2",
        "ancestor_device": "3",
        "ancestor_inode": "4",
        "lease_device": "5",
        "lease_inode": "6",
        "binary_sha256": "c" * 64,
    }

    def test_alias_proof_travels_with_the_request(self):
        self.assertEqual(self.receive(), self.retired())
        self.assertEqual(self.requests[0][1], {"source_alias": self.alias})


if __name__ == "__main__":
    unittest.main()

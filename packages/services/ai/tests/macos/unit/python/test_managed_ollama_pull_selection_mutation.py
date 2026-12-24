"""Pin the pull's request schema and the source-qualified owner selection."""

import json
import os
from pathlib import Path
import signal
import sys
import tempfile
import types
import unittest
from unittest import mock

# ===============================
# ===== 1) Module loading ======
# ===============================

NAME = "managed_ollama_pull"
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


PULL = load_source("mutation_pull")
REFUSAL = PULL.POLICY.RuntimeRefusal
SESSION_REFUSAL = PULL.SESSIONS.POLICY.RuntimeRefusal
RUNTIME_REFUSAL = PULL.RUNTIME.POLICY.RuntimeRefusal
NONCE = "12345678-1234-1234-1234-123456789012"
REFUSED_PREFIX = "Managed Ollama pull admission refused: "


class Time:
    """A monotonic clock that only `sleep` and the test advance."""

    def __init__(self, now=1000.0):
        self.now, self.sleeps = now, []

    def monotonic(self):
        return self.now

    def sleep(self, seconds):
        self.sleeps.append(seconds)
        self.now += seconds


def temporary_directory(test):
    temporary = tempfile.TemporaryDirectory()
    test.addCleanup(temporary.cleanup)
    return Path(temporary.name).resolve()


# =======================================
# ===== 2) Cancellation and request =====
# =======================================


class CancellationTests(unittest.TestCase):
    def test_signal_interrupts_until_retirement_starts(self):
        cancellation = PULL.Cancellation()
        self.assertEqual((cancellation.requested, cancellation.retiring), (False, False))
        with self.assertRaises(PULL.Cancelled):
            cancellation.signal(signal.SIGTERM, None)
        self.assertTrue(cancellation.requested)
        cancellation = PULL.Cancellation()
        cancellation.retiring = True
        cancellation.signal(signal.SIGTERM, None)
        self.assertTrue(cancellation.requested)

    def test_cancellation_is_not_an_ordinary_exception(self):
        self.assertFalse(issubclass(PULL.Cancelled, Exception))


class RequestTests(unittest.TestCase):
    def setUp(self):
        self.value = {
            "version": 2,
            "model": "library/llama3.2:1b_q-4",
            "port": 11434,
            "nonce": NONCE,
            "receipt_path": "/r",
            "anchor": {},
        }

    def read(self, data=None, *, deadline=1010.0, ready=True):
        stream = tempfile.TemporaryFile()
        self.addCleanup(stream.close)
        stream.write(json.dumps(self.value).encode() if data is None else data)
        stream.seek(0)
        self.selects = []

        def wait(read, write, exceptional, timeout):
            self.selects.append(timeout)
            return (read if ready else [], [], [])

        with (
            mock.patch.object(PULL, "time", Time()),
            mock.patch.object(PULL, "select", types.SimpleNamespace(select=wait)),
            mock.patch.object(PULL, "sys", types.SimpleNamespace(stdin=stream)),
        ):
            return PULL.request(deadline)

    def refused(self, reason, *arguments, **keywords):
        with self.assertRaises(REFUSAL) as caught:
            self.read(*arguments, **keywords)
        self.assertEqual(str(caught.exception), reason)

    def test_returns_the_exact_request_under_the_deadline(self):
        self.assertEqual(self.read(), self.value)
        self.assertEqual(self.selects[0], 10.0)

    def test_deadline_and_silence_refuse(self):
        self.refused("deadline", deadline=1000.0)
        self.refused("deadline", deadline=999.0)
        self.refused("deadline", ready=False)

    def test_less_than_a_second_left_still_reads(self):
        self.assertEqual(self.read(deadline=1000.5), self.value)

    def test_input_is_bounded_to_65536_bytes(self):
        data = json.dumps(self.value).encode()
        self.assertEqual(self.read(data.ljust(65536)), self.value)
        self.refused("protocol", data.ljust(65537))

    def test_port_bounds(self):
        for port in (1024, 65535):
            self.value["port"] = port
            self.assertEqual(self.read()["port"], port)
        for port in (1023, 65536, 11434.0, "11434"):
            with self.subTest(port=port):
                self.value["port"] = port
                self.refused("protocol")

    def test_each_invalid_field_is_refused(self):
        cases = [
            ("version", 1),
            ("version", 2.0),
            ("model", 5),
            ("model", ""),
            ("model", "-x"),
            ("model", "a b"),
            ("nonce", 5),
            ("nonce", NONCE[:-1]),
            ("nonce", NONCE + "1"),
            ("receipt_path", 5),
            ("receipt_path", "relative"),
            ("extra", 1),
        ]
        for name, value in cases:
            with self.subTest(name=name, value=value):
                original = dict(self.value)
                self.value[name] = value
                self.refused("protocol")
                self.value = original


# ==============================
# ===== 3) Owner selection =====
# ==============================

ASSET = {"source_commit": "a" * 40, "binary_sha256": "b" * 64, "sha256": "c" * 64}


class Owner:
    admit_error = None

    def __init__(self, *arguments):
        self.arguments, self.admitted_with = arguments, []

    def admit(self, timeout):
        self.admitted_with.append(timeout)
        if self.admit_error is not None:
            raise self.admit_error


class SelectionFixture(unittest.TestCase):
    def setUp(self):
        self.root = temporary_directory(self)
        self.target = self.root / "ollama-native-http"
        self.target.mkdir()
        self.binary = self.target / "ollama"
        self.binary.write_bytes(b"x")
        self.binary.chmod(0o700)
        self.clock = Time()
        self.verifications, self.selections = [], []
        self.verify_error = None
        self.contract = {"binary_path": "ollama"}
        self.catalogue = json.dumps(
            {
                "repository_source_sha256": {
                    "apps/ergoptia/src/_shared/ai/data/managed_ollama_bootstrap.json": "p"
                }
            }
        ).encode()
        self.patch(PULL, "time", self.clock)
        self.patch(PULL.RUNTIME, "owned_directory", lambda: self.target)
        self.patch(PULL.RUNTIME, "native_verify", self.native_verify)
        self.patch(PULL.RUNTIME.POLICY, "receipt", lambda *values: ("receipt", values))
        self.patch(
            PULL.RUNTIME,
            "inputs",
            lambda: (b"contract", self.catalogue, "host", self.contract, ASSET),
        )
        self.patch(PULL.PULL, "PullOwner", Owner)
        self.patch(Owner, "admit_error", None)
        self.patch(PULL.SESSIONS, "select", self.select)

    def patch(self, target, name, value):
        patcher = mock.patch.object(target, name, value)
        patcher.start()
        self.addCleanup(patcher.stop)

    def native_verify(self, *positional, **keywords):
        self.verifications.append((positional, keywords))
        if self.verify_error is not None:
            raise self.verify_error
        return self.binary

    def select(self, *positional, **keywords):
        self.selections.append((positional, keywords))
        return types.SimpleNamespace()

    def expected(self):
        actual = self.binary.stat()
        return {
            "source_commit": "a" * 40,
            "binary_sha256": "b" * 64,
            "asset_sha256": "c" * 64,
            "device": str(actual.st_dev),
            "inode": str(actual.st_ino),
        }

    def digests(self, owner):
        return (owner.contract_sha256, owner.catalogue_sha256)

    def expected_digests(self):
        return (PULL.AUTH.digest(b"contract"), PULL.AUTH.digest(self.catalogue))


class SelectOwnerTests(SelectionFixture):
    def choose(self, deadline=1020.0):
        return PULL.select_owner({"port": 2000}, deadline, 3.0, 99)

    def test_selects_a_session_of_the_verified_binary(self):
        owner = self.choose()
        self.assertEqual(self.digests(owner), self.expected_digests())
        positional, keywords = self.verifications[0]
        self.assertEqual(positional[:3], (self.target, self.contract, ASSET))
        self.assertEqual((positional[4], keywords), (1020.0, {}))
        [(arguments, selection)] = self.selections
        self.assertEqual(selection, {})
        self.assertEqual(arguments[0], self.root / "ollama-native-sessions")
        self.assertEqual((arguments[1], arguments[2], arguments[4]), (2000, self.expected(), 20.0))

    def test_authentication_admits_an_owner_for_the_session(self):
        self.choose()
        authenticate = self.selections[0][0][3]
        session = {"s": 1}
        owner = authenticate(session, 4.0)
        self.assertEqual(owner.arguments, (session, str(self.binary), PULL.PORTS, 3.0, 99))
        self.assertEqual(owner.admitted_with, [4.0])

    def test_admission_failures_become_a_skipped_session(self):
        self.choose()
        authenticate = self.selections[0][0][3]
        for error in (REFUSAL("x"), PULL.PORTS.ENGINE.NativeHTTPError("protocol"), OSError()):
            with self.subTest(error=type(error).__name__):
                Owner.admit_error = error
                with self.assertRaises(SESSION_REFUSAL) as caught:
                    authenticate({}, 1.0)
                self.assertEqual(str(caught.exception), "session")
        Owner.admit_error = KeyError()
        with self.assertRaises(KeyError):
            authenticate({}, 1.0)

    def test_less_than_a_second_left_still_selects(self):
        self.choose(1000.5)
        self.assertEqual(self.selections[0][0][4], 0.5)

    def test_identity_is_that_of_the_returned_path_not_of_a_link_target(self):
        target = self.binary.with_name("real")
        self.binary.rename(target)
        self.binary.symlink_to(target)
        self.choose()
        self.assertEqual(self.selections[0][0][2]["inode"], str(self.binary.lstat().st_ino))

    def test_expired_clock_selects_nothing(self):
        with self.assertRaises(REFUSAL) as caught:
            self.choose(1000.0)
        self.assertEqual(str(caught.exception), "deadline")
        self.assertEqual(self.selections, [])

    def test_only_a_runtime_refusal_falls_back_to_the_alias(self):
        self.verify_error = RUNTIME_REFUSAL("deadline")
        with self.assertRaises(RUNTIME_REFUSAL):
            self.choose()
        self.verify_error = RUNTIME_REFUSAL("runtime")
        with mock.patch.object(PULL, "select_alias_owner", lambda *a: a):
            result = self.choose()
        self.assertEqual(
            result,
            (
                {"port": 2000},
                1020.0,
                3.0,
                99,
                b"contract",
                self.catalogue,
                "host",
                self.contract,
                ASSET,
            ),
        )


class Interrupted(BaseException):
    pass


class SelectAliasTests(SelectionFixture):
    def setUp(self):
        super().setUp()
        self.loaded, self.policies, self.pairs, self.bound = [], [], [], []
        self.read_error = None
        self.claim = {"source_alias": {"nonce": "n"}}
        self.session = {"device": "4", "inode": "5"}

        class AliasRefusal(Exception):
            pass

        def read_pair(*positional, progress):
            self.pairs.append(positional)
            progress()
            if self.read_error is not None:
                raise self.read_error
            return self.session, self.claim

        def bound_ports(*values):
            self.bound.append(values)
            return "bound-ports"

        def policy(*positional, **keywords):
            self.policies.append((positional, keywords))
            return types.SimpleNamespace(shared="shared-policy")

        self.source = types.SimpleNamespace(
            read_pair=read_pair,
            POLICY=types.SimpleNamespace(
                BoundAliasPorts=bound_ports, AuthorityRefusal=AliasRefusal
            ),
        )
        modules = {
            "ergopti_pull_daemon_authority": self.source,
            "ergopti_pull_bootstrap_policy": types.SimpleNamespace(BootstrapPolicy=policy),
            "ergopti_pull_bootstrap_proxy": types.SimpleNamespace(ProxyPolicy=lambda: "proxy"),
        }

        def load(name, path):
            self.loaded.append(path)
            return modules[name]

        self.patch(PULL, "load", load)

    def choose(self, deadline=1020.0):
        return PULL.select_alias_owner(
            {"port": 2000},
            deadline,
            3.0,
            99,
            b"contract",
            self.catalogue,
            "host",
            self.contract,
            ASSET,
        )

    def callbacks(self):
        self.choose()
        positional, keywords = self.selections[0]
        return keywords["read_candidate"], positional[3]

    def refused(self, reason, deadline=1020.0):
        with self.assertRaises(REFUSAL) as caught:
            self.choose(deadline)
        self.assertEqual(str(caught.exception), reason)
        self.assertEqual(self.selections, [])

    def test_selects_under_the_catalogued_bootstrap_policy(self):
        owner = self.choose()
        self.assertEqual(self.digests(owner), self.expected_digests())
        self.assertEqual(
            self.loaded,
            [
                PULL.DRIVER / "ai/adapters/ollama_daemon_authority.py",
                PULL.DRIVER / "ai/adapters/ollama_bootstrap_owner.py",
                PULL.SHARED / "core/network/adapters/python_network_proxy_policy.py",
            ],
        )
        self.assertEqual(
            self.policies,
            [
                (
                    (PULL.SHARED / "ai/data/managed_ollama_bootstrap.json", "proxy"),
                    {"expected_contract_sha256": "p"},
                )
            ],
        )
        [(positional, keywords)] = self.selections
        self.assertEqual(positional[0], self.root / "ollama-native-sessions")
        self.assertEqual((positional[1], positional[2]), (2000, self.expected()))
        self.assertEqual(positional[4], 20.0)
        self.assertEqual(set(keywords), {"read_candidate"})

    def test_uncatalogued_bootstrap_policy_is_refused(self):
        self.catalogue = json.dumps({"repository_source_sha256": {}}).encode()
        self.refused("session")

    def test_binary_must_be_a_private_regular_file_of_this_user(self):
        for mode in (0o720, 0o702):
            with self.subTest(mode=mode):
                self.binary.chmod(mode)
                self.refused("session")
        self.binary.chmod(0o755)
        fake = types.SimpleNamespace(stat=os.stat, geteuid=lambda: os.geteuid() + 1, path=os.path)
        with mock.patch.object(PULL, "os", fake):
            self.refused("session")
        self.binary.unlink()
        self.binary.mkdir(0o700)
        self.refused("session")

    def test_expired_clock_selects_nothing(self):
        self.refused("deadline", 1000.0)

    def test_world_readable_executable_binary_is_accepted(self):
        self.binary.chmod(0o755)
        self.choose()
        self.assertEqual(len(self.selections), 1)

    def test_less_than_a_second_left_still_selects(self):
        self.choose(1000.5)
        self.assertEqual(self.selections[0][0][4], 0.5)

    def test_symlinked_binary_is_refused(self):
        target = self.binary.with_name("real")
        self.binary.rename(target)
        self.binary.symlink_to(target)
        self.refused("session")

    def test_candidate_is_read_and_authenticated_through_its_own_alias(self):
        read_candidate, authenticate = self.callbacks()
        self.assertIs(read_candidate("dir", "name"), self.session)
        self.assertEqual(self.pairs, [("dir", "name", "shared-policy", os.geteuid())])
        owner = authenticate(self.session, 9.0)
        self.assertEqual(owner.arguments, (self.session, str(self.binary), "bound-ports", 3.0, 99))
        self.assertEqual(owner.source_alias, {"nonce": "n"})
        self.assertEqual(owner.admitted_with, [20.0])
        self.assertEqual(self.bound, [(PULL.PORTS, self.claim, self.session, os.geteuid())])
        positional, keywords = self.verifications[0]
        self.assertEqual(positional[:3], (self.target, self.contract, ASSET))
        self.assertEqual(positional[4], 1020.0)
        self.assertEqual(
            keywords,
            {"source_alias": {"nonce": "n"}, "source_identity": {"device": "4", "inode": "5"}},
        )

    def test_only_the_session_just_read_is_authenticated(self):
        read_candidate, authenticate = self.callbacks()
        with self.assertRaises(SESSION_REFUSAL) as caught:
            authenticate(self.session, 1.0)
        self.assertEqual(str(caught.exception), "session")
        read_candidate("dir", "name")
        with self.assertRaises(SESSION_REFUSAL):
            authenticate(dict(self.session), 1.0)
        self.assertEqual(self.verifications, [])

    def test_reading_checks_the_clock(self):
        read_candidate, _ = self.callbacks()
        self.clock.now = 1020.0
        with self.assertRaises(SESSION_REFUSAL):
            read_candidate("dir", "name")

    def test_authentication_checks_the_clock_and_maps_closed_failures(self):
        read_candidate, authenticate = self.callbacks()
        read_candidate("dir", "name")
        for error in (
            RUNTIME_REFUSAL("x"),
            REFUSAL("x"),
            self.source.POLICY.AuthorityRefusal(),
            PULL.PORTS.ENGINE.NativeHTTPError("protocol"),
            OSError(),
        ):
            with self.subTest(error=type(error).__name__):
                self.verify_error = error
                with self.assertRaises(SESSION_REFUSAL) as caught:
                    authenticate(self.session, 1.0)
                self.assertEqual(str(caught.exception), "session")
        self.verify_error = None
        self.clock.now = 1020.0
        with self.assertRaises(SESSION_REFUSAL):
            authenticate(self.session, 1.0)

    def test_uncertain_cleanup_stops_the_selection(self):
        read_candidate, _ = self.callbacks()
        self.read_error = RuntimeError()
        self.read_error.cleanup = OSError()
        with self.assertRaises(RuntimeError) as caught:
            read_candidate("dir", "name")
        self.assertIs(caught.exception, self.read_error)

    def test_wrapped_interruption_is_raised_as_itself(self):
        read_candidate, _ = self.callbacks()
        self.read_error = RuntimeError()
        self.read_error.primary = Interrupted()
        with self.assertRaises(Interrupted):
            read_candidate("dir", "name")

    def test_ordinary_read_failure_skips_the_candidate(self):
        read_candidate, _ = self.callbacks()
        for primary in (None, ValueError()):
            self.read_error = RuntimeError()
            self.read_error.primary = primary
            with self.assertRaises(SESSION_REFUSAL) as caught:
                read_candidate("dir", "name")
            self.assertEqual(str(caught.exception), "session")


if __name__ == "__main__":
    unittest.main()

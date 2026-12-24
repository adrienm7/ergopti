# packages/services/ai/tests/macos/unit/python/test_managed_ollama_serve_prepare_mutation.py
"""Pin what the serve owner admits, seals and asks for before any daemon runs."""

import contextlib
import json
import math
import os
from pathlib import Path
import re
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import managed_ollama_serve_fixture as fixture
from managed_ollama_serve_fixture import NOW, ServeCase, subject

PROXY_NAMES = (
    "http_proxy",
    "HTTP_PROXY",
    "https_proxy",
    "HTTPS_PROXY",
    "all_proxy",
    "ALL_PROXY",
)


class Stop(Exception):
    """Ends a preparation at the point under test."""


# ==============================
# ==============================
# ======= 1/ Constructor =======
# ==============================
# ==============================


class Constructor(ServeCase):
    def build(self, *arguments, **options):
        self.registered = []
        return subject.ServeOwner(*arguments, register=self.registered.append, **options)

    def test_a_fresh_owner_holds_nothing_and_registers_itself(self):
        relay = self.relay_options()
        owner = self.build(
            11434, 5, 60, 7, listener_event=True, log_directory="/logs/a", relay_options=relay
        )
        self.assertEqual(self.registered, [owner])
        self.assertEqual(
            vars(owner),
            {
                "_relay_options": relay,
                "relay_decision": None,
                "_log_directory": "/logs/a",
                "_listener_event": True,
                "port": 11434,
                "idle_timeout": 60,
                "retirement_timeout": 7,
                "deadline": NOW + 5,
                "source_fd": None,
                "binary": None,
                "alias": None,
                "session": None,
                "bootstrap": None,
                "authority": None,
                "operation": None,
                "_prepared": False,
                "_started": False,
                "_retirement_deadline": None,
                "_cleanup_debt": None,
                "cancelled": False,
                "_caller_input": None,
                "_api_responses": [],
                "_api_admission": None,
                "_api_ready": False,
                "_api_current": None,
                "_api_acquiring": False,
            },
        )
        plain = self.build(1024, 0.5, 0.5, 0.5)
        self.assertEqual(
            (plain._listener_event, plain._log_directory, plain._relay_options),
            (False, None, None),
        )

    def test_the_port_and_the_clocks_are_bounded(self):
        self.assertEqual(self.build(65535, 5, 60, 7).port, 65535)
        refused = [(port, 5, 60, 7) for port in (1023, 65536, 11434.0, "11434", True)]
        for position in (1, 2, 3):
            for value in (0, -1, math.nan, math.inf, True, "5", None):
                arguments = [11434, 5, 60, 7]
                arguments[position] = value
                refused.append(tuple(arguments))
        for arguments in refused:
            with self.subTest(arguments=arguments), self.refuses("protocol"):
                self.build(*arguments)
            self.assertEqual(self.registered, [])

    def test_the_options_are_closed(self):
        logs = ("", "logs", "/", "//a", "/a//b", "/a/", "/a/./b", "/a/../b", "/a\0b", Path("/a"))
        refused = [{"log_directory": value} for value in logs]
        refused += [{"listener_event": 1}, {"listener_event": None}, {"relay_options": {}}]
        for options in refused:
            with self.subTest(options=options), self.refuses("protocol"):
                self.build(11434, 5, 60, 7, **options)
            self.assertEqual(self.registered, [])


# ============================
# ============================
# ======= 2/ Progress  =======
# ============================
# ============================


class Progress(ServeCase):
    def test_the_deadline_itself_is_late(self):
        owner = self.owner(timeout=5)
        self.clock.now = NOW + 4.999
        self.assertIsNone(owner.progress())
        self.clock.now = NOW + 5
        with self.refuses("deadline"):
            owner.progress()

    def test_the_caller_is_asked_before_the_cancellation_is_read(self):
        owner = self.owner()
        owner._caller_input = SimpleNamespace(probe=lambda: setattr(owner, "cancelled", True))
        with self.refuses("cancelled"):
            owner.progress()

    def test_a_source_check_needs_both_the_alias_and_its_descriptor(self):
        owner = self.owner().prepare()
        verified = len(self.verified)
        for name in ("alias", "source_fd"):
            held = getattr(owner, name)
            setattr(owner, name, None)
            with self.subTest(missing=name), self.refuses("source"):
                owner.source_check()
            setattr(owner, name, held)
        self.assertEqual(len(self.verified), verified)

    def test_a_source_check_verifies_the_aliased_runtime_inside_its_context(self):
        owner = self.owner().prepare()
        self.verified.clear()
        inside = []

        class Context:
            def __enter__(self):
                inside.append(len(self_verified))

            def __exit__(self, *_):
                inside.append(len(self_verified))

        self_verified = self.verified
        with patch.object(owner.alias, "context", Context):
            self.assertIsNone(owner.source_check())
        self.assertEqual(inside, [0, 1])
        self.assertEqual(
            self.verified,
            [
                (
                    (self.target, self.contract, self.asset, owner.expected_receipt, NOW + 5),
                    {"source_alias": owner.alias.proof, "source_identity": owner.identity},
                )
            ],
        )

    def test_a_source_check_refuses_a_cancellation_on_either_side(self):
        fresh = self.owner()
        fresh.cancelled = True
        with self.refuses("cancelled"):
            fresh.source_check()
        owner = self.owner().prepare()
        self.verified.clear()
        owner.cancelled = True
        with self.refuses("cancelled"):
            owner.source_check()
        self.assertEqual(self.verified, [])
        owner.cancelled = False

        def cancel(*_, **__):
            owner.cancelled = True

        # The context looks at the clock on its own way out: only the owner is left
        with (
            patch.object(owner.alias, "context", contextlib.nullcontext),
            patch.object(subject.RUNTIME, "native_verify", side_effect=cancel),
            self.refuses("cancelled"),
        ):
            owner.source_check()


# ===============================
# ===============================
# ======= 3/ Preparation  =======
# ===============================
# ===============================


class Preparation(ServeCase):
    def test_the_request_names_only_public_facts(self):
        link = self.home / "link"
        link.symlink_to(self.home)
        os.environ["HOME"] = str(link)
        owner = self.owner(timeout=5.5)
        self.assertIs(owner.prepare(), owner)
        self.assertTrue(owner._prepared)
        found = self.binary.stat()
        identity = {"device": str(found.st_dev), "inode": str(found.st_ino)}
        self.assertEqual(owner.identity, identity)
        policy = fixture.BUNDLE.shared / "core/network/data/proxy_policy.json"
        self.assertEqual(
            owner.operation.request,
            {
                "version": 1,
                "executable": str(owner.alias.executable),
                "arguments": ["serve"],
                **identity,
                "session_path": str(owner.session.path),
                "remaining_ms": 5500,
                "home": str(self.home),
                "network_policy": str(policy),
                "host": "127.0.0.1:11434",
                **owner.bootstrap.fields(),
            },
        )
        self.assertTrue(policy.is_file())
        self.assertEqual(owner.operation.launcher, fixture.BUNDLE.launcher)
        self.assertEqual(owner.operation.source_check, owner.source_check)
        self.assertIsNone(owner.operation.outgoing)

    def test_every_owner_is_retained_and_bound_to_the_one_operation(self):
        owner = self.owner().prepare()
        operation = owner.operation
        self.assertIs(operation.session, owner.session)
        self.assertIs(operation.bootstrap, owner.bootstrap)
        for held in (owner.session, owner.bootstrap, owner.authority, owner.alias):
            self.assertIs(held._operation, operation)
        self.assertEqual(os.fstat(owner.source_fd).st_ino, self.binary.stat().st_ino)
        self.assertEqual(owner.binary, self.binary)
        self.assertEqual(owner.alias.fingerprint, self.asset["binary_sha256"])
        self.assertEqual(owner.alias.progress, owner.progress)

    def test_the_private_session_describes_the_admitted_runtime(self):
        first = self.owner(port=2048).prepare()
        data = dict(first.session.data)
        token = data.pop("token")
        self.assertRegex(token, r"\A[0-9a-f]{64}\Z")
        self.assertEqual(
            data,
            {
                "version": 1,
                "port": "2048",
                "source_commit": self.asset["source_commit"],
                "asset_sha256": self.asset["sha256"],
                "binary_sha256": self.asset["binary_sha256"],
                **first.identity,
            },
        )
        self.assertEqual(first.session.directory, self.target.parent / "ollama-native-sessions")
        self.assertTrue(first.retire(5))
        self.assertNotEqual(self.owner().prepare().session.data["token"], token)

    def test_the_runtime_is_verified_against_its_receipt(self):
        owner = self.owner().prepare()
        receipt = subject.RUNTIME.POLICY.receipt(
            b"contract", json.dumps(self.catalogue).encode(), "host", self.asset
        )
        self.assertEqual(owner.expected_receipt, receipt)
        self.assertEqual(
            self.verified, [((self.target, self.contract, self.asset, receipt, NOW + 5), {})]
        )

    def test_the_snapshot_drops_inherited_trust_and_rounds_the_idle_bound_up(self):
        os.environ.update(HTTPS_PROXY="http://relay.invalid:80", SSL_CERT_FILE="/a.pem")
        owner = self.owner(idle=1.0001).prepare()
        snapshot = owner.bootstrap.snapshot
        self.assertEqual(snapshot.environment(), [["HTTPS_PROXY", "http://relay.invalid:80"]])
        self.assertEqual(json.loads(snapshot.shared._payload)["idle_timeout_ms"], 1001)

    def test_the_optional_fields_appear_only_when_asked_for(self):
        request = self.owner(listener_event=True, log_directory="/logs").prepare().operation.request
        self.assertIs(request["listener_event"], True)
        self.assertEqual(request["log_directory"], "/logs")

    def test_an_owner_holding_anything_never_prepares_again(self):
        held = {"_prepared": True, "_started": True, "_retirement_deadline": 0}
        for name in ("source_fd", "alias", "session", "bootstrap", "authority", "operation"):
            held[name] = "held"
        for name, value in held.items():
            owner = subject.ServeOwner(11434, 5, 60, 7, register=lambda value: None)
            setattr(owner, name, value)
            with self.subTest(held=name), self.refuses("state"):
                owner.prepare()
        subject.RUNTIME.inputs.assert_not_called()

    def test_a_cancelled_owner_reads_nothing(self):
        owner = self.owner()
        owner.cancelled = True
        with self.refuses("cancelled"):
            owner.prepare()
        subject.RUNTIME.inputs.assert_not_called()

    def test_the_network_policy_must_be_the_catalogued_one(self):
        name = next(iter(self.catalogue["repository_source_sha256"]))
        self.catalogue["repository_source_sha256"][name] = "0" * 64
        with self.refuses("policy", subject.BOOT.ImageRefusal):
            self.owner().prepare()
        del self.catalogue["repository_source_sha256"][name]
        with self.refuses("source"):
            self.owner().prepare()
        self.assertEqual(self.verified, [])

    def test_the_remaining_time_is_floored_and_never_zero(self):
        for left, expected in ((1.2349, 1234), (0.0004, 1)):
            owner = self.owner()
            acquire = subject.AUTHORITY.DaemonAuthority.acquire

            def late(*arguments, **options):
                self.clock.now = owner.deadline - left
                return acquire(*arguments, **options)

            with (
                self.subTest(left=left),
                patch.object(subject.AUTHORITY.DaemonAuthority, "acquire", side_effect=late),
                patch.object(subject.OWNER, "SuspendedImageOwner", side_effect=Stop) as image,
                self.assertRaises(Stop),
            ):
                owner.prepare()
            self.assertEqual(image.call_args.args[1]["remaining_ms"], expected)

    def test_a_missing_home_is_refused(self):
        os.environ["HOME"] = str(self.home / "missing")
        with self.assertRaises(FileNotFoundError):
            self.owner().prepare()
        self.assertEqual(self.binary.stat().st_nlink, 1)

    def test_a_cancellation_after_the_private_files_asks_no_guardian(self):
        owner = self.owner()
        acquire = subject.AUTHORITY.DaemonAuthority.acquire

        def cancel(*arguments, **options):
            owner.cancelled = True
            return acquire(*arguments, **options)

        with (
            patch.object(subject.AUTHORITY.DaemonAuthority, "acquire", side_effect=cancel),
            patch.object(subject.NATIVE, "_resolve_worker") as resolve,
            self.refuses("cancelled"),
        ):
            owner.prepare()
        resolve.assert_not_called()

    def test_the_caller_pipe_wraps_the_selector_of_the_operation(self):
        reader, writer = os.pipe()
        self.addCleanup(os.close, reader)
        self.addCleanup(os.close, writer)
        with fixture.descriptor_zero(reader):
            owner = self.owner()
            owner._caller_input = subject._CallerInput(owner)
            owner.prepare()
            self.assertIs(owner.operation._selector, owner._caller_input)
            self.assertIs(owner._caller_input.get_key(0).data, owner._caller_input._key)
            self.assertTrue(owner.retire(5))


# ==================================
# ==================================
# ======= 4/ Source refusals =======
# ==================================
# ==================================


class SourceRefusals(ServeCase):
    def refused(self, reason="source", kind=None):
        """Prepare, expect the refusal, and find every resource given back."""
        owner = self.owner()
        opened = set(os.listdir("/proc/self/fd")) if os.path.isdir("/proc/self/fd") else None
        with self.refuses(reason, kind) as caught:
            owner.prepare()
        self.assertIsNone(owner.source_fd)
        self.assertIsNone(owner.alias)
        self.assertFalse(owner._prepared)
        if opened is not None:
            self.assertEqual(set(os.listdir("/proc/self/fd")), opened)
        return caught.exception

    def test_a_binary_others_may_write_or_nobody_may_run_is_refused(self):
        for mode in (0o720, 0o702, 0o600):
            self.binary.chmod(mode)
            with self.subTest(mode=oct(mode)):
                self.refused()

    def test_any_execute_bit_is_enough(self):
        for mode in (0o700, 0o610, 0o601):
            self.binary.chmod(mode)
            with self.subTest(mode=oct(mode)):
                self.assertTrue(self.owner().prepare().retire(5))

    def test_a_second_name_or_a_foreign_owner_is_refused(self):
        with patch.object(os, "geteuid", return_value=os.geteuid() + 1):
            self.refused()
        os.link(self.binary, self.target / "second")
        self.refused()

    def test_only_a_regular_file_reached_without_a_link_is_a_source(self):
        self.binary_path = self.target / "pipe"
        os.mkfifo(self.binary_path, 0o700)
        writer = os.open(self.binary_path, os.O_RDWR)
        self.addCleanup(os.close, writer)
        self.refused()
        self.binary_path = self.target / "link"
        self.binary_path.symlink_to(self.binary)
        with self.assertRaises(OSError):
            self.owner().prepare()

    def test_the_bytes_must_be_the_catalogued_ones(self):
        self.binary.write_bytes(self.payload[:-1] + b"X")
        self.refused()

    def test_a_file_touched_while_it_is_read_is_refused(self):
        read = os.pread
        before = os.stat(self.binary)

        def touching(*arguments):
            chunk = read(*arguments)
            if not chunk:
                # Same bytes, size and modification time: only the change time moves
                while os.stat(self.binary).st_ctime_ns == before.st_ctime_ns:
                    os.utime(self.binary, ns=(before.st_atime_ns, before.st_mtime_ns))
            return chunk

        with patch.object(os, "pread", side_effect=touching):
            self.refused()

    def test_reading_the_source_obeys_a_cancellation(self):
        owner = self.owner()
        read = os.pread

        def cancelling(*arguments):
            owner.cancelled = True
            return read(*arguments)

        with (
            patch.object(os, "pread", side_effect=cancelling) as reads,
            self.refuses("cancelled"),
        ):
            owner.prepare()
        self.assertEqual(reads.call_count, 1)

    def test_an_unfinished_cleanup_retains_both_failures(self):
        owner = self.owner(retirement=7)
        primary, debt = Stop(), OSError()

        def pending(**_):
            owner._cleanup_debt = debt
            return False

        with (
            patch.object(subject.NATIVE, "_resolve_worker", side_effect=primary),
            patch.object(owner, "retire", side_effect=pending) as retire,
            self.refuses("operation") as caught,
        ):
            owner.prepare()
        retire.assert_called_once_with(timeout=7)
        self.assertIs(caught.exception.primary, primary)
        self.assertIs(caught.exception.cleanup, debt)
        self.assertIs(caught.exception.__cause__, primary)

    def test_every_partial_owner_is_given_back(self):
        for module, name in (
            (subject.OWNER.EmptySession, "acquire"),
            (subject.BOOT.EmptyNetworkBootstrap, "acquire"),
            (subject.AUTHORITY.DaemonAuthority, "acquire"),
            (subject.NATIVE, "_resolve_worker"),
        ):
            owner = self.owner()
            with (
                self.subTest(failing=module.__name__),
                patch.object(module, name, side_effect=Stop),
                self.assertRaises(Stop),
            ):
                owner.prepare()
            self.assertIsNone(owner.source_fd)
            self.assertEqual([file.name for file in self.target.iterdir()], ["ollama"])
            sessions = self.target.parent / "ollama-native-sessions"
            self.assertEqual(list(sessions.iterdir()) if sessions.exists() else [], [])

    def test_an_owner_that_failed_while_acquiring_is_registered_first(self):
        # Each acquisition reports its owner before it can fail
        for kind, name in (
            (subject.ALIASES.AliasOwner, "alias"),
            (subject.OWNER.EmptySession, "session"),
            (subject.BOOT.EmptyNetworkBootstrap, "bootstrap"),
            (subject.AUTHORITY.DaemonAuthority, "authority"),
            (subject.OWNER, "operation"),
        ):
            owner = self.owner()
            held = SimpleNamespace(
                retire=lambda: None,
                settle=lambda timeout: True,
                physically_retired=True,
                _created=set(),
                _fds={},
            )

            def interrupted(*_, register, **__):
                register(held)
                raise Stop

            attribute = "SuspendedImageOwner" if name == "operation" else "acquire"
            with (
                self.subTest(owner=name),
                patch.object(kind, attribute, side_effect=interrupted),
                self.assertRaises((Stop, subject.ServeRefusal)),
            ):
                owner.prepare()
            self.assertIs(getattr(owner, name), held)


# =================================
# =================================
# ======= 5/ Sign-in relay  =======
# =================================
# =================================


class SignInRelay(ServeCase):
    def setUp(self):
        super().setUp()
        os.environ.update(HTTPS_PROXY="http://relay.invalid:8080", NO_PROXY=".corp.invalid")
        self.captured = [
            ["HTTPS_PROXY", "http://relay.invalid:8080"],
            ["NO_PROXY", ".corp.invalid"],
        ]
        self.log = self.install(patch.object(subject.RELAY, "log"))
        self.options = self.relay_options()
        self.receipt = Path(self.options.receipt)

    def prepared(self, decision):
        self.decide = self.install(patch.object(subject.RELAY, "decide", return_value=decision))
        return self.owner(relay_options=self.options).prepare()

    def required(self):
        return subject.RELAY.RelayDecision(
            "required", name="HTTPS_PROXY", upstream="http://relay.invalid:8080"
        )

    def test_the_probe_reads_the_captured_route_and_the_startup_clock(self):
        owner = self.prepared(subject.RELAY.RelayDecision("keep"))
        self.decide.assert_called_once_with(
            self.options,
            self.captured,
            ["https_proxy", "HTTPS_PROXY", "all_proxy", "ALL_PROXY"],
            str(fixture.BUNDLE.launcher),
            remaining=5.0,
        )
        self.assertEqual(owner.bootstrap.snapshot.environment(), self.captured)
        self.assertIsNone(owner.bootstrap.relayed)
        self.assertNotIn("relay_upstream", owner.operation.request)

    def test_a_late_probe_keeps_a_positive_bound(self):
        owner = self.owner(relay_options=self.options)
        snapshot = SimpleNamespace(environment=lambda: [])
        for left, expected in ((-3, 0.001), (0.0005, 0.001), (0.25, 0.25)):
            self.clock.now = owner.deadline - left
            with (
                self.subTest(left=left),
                patch.object(
                    subject.RELAY, "decide", return_value=subject.RELAY.RelayDecision("keep")
                ) as decide,
            ):
                self.assertIs(owner._decide_relay(snapshot), snapshot)
            self.assertAlmostEqual(decide.call_args.kwargs["remaining"], expected)

    def test_a_refused_probe_removes_every_proxy(self):
        owner = self.prepared(subject.RELAY.RelayDecision("refused", reason="denied"))
        self.assertEqual(owner._relay_proxy_names, PROXY_NAMES)
        self.assertEqual(owner.bootstrap.snapshot.environment(), [["NO_PROXY", ".corp.invalid"]])
        self.assertIsNone(owner.bootstrap.relayed)
        self.assertNotIn("relay_upstream", owner.operation.request)

    def test_a_required_relay_is_asked_for_beside_the_daemon(self):
        owner = self.prepared(self.required())
        fields = {k: v for k, v in owner.operation.request.items() if k.startswith("relay_")}
        self.assertEqual(
            fields,
            {
                "relay_upstream": "http://relay.invalid:8080",
                "relay_dial_ms": 11,
                "relay_handshake_ms": 12,
                "relay_idle_ms": 13,
            },
        )
        self.assertEqual(owner.bootstrap.snapshot.environment(), self.captured)

    def test_no_options_and_no_launcher_ask_no_probe(self):
        with patch.object(subject.RELAY, "decide") as decide:
            owner = self.owner().prepare()
            self.assertIsNone(owner.relay_decision)
            self.assertTrue(owner.retire(5))
            os.environ["ERGOPTI_LAUNCHER_INODE"] = "0"
            owner = self.owner(relay_options=self.options)
            snapshot = object()
            self.assertIs(owner._decide_relay(snapshot), snapshot)
            with self.assertRaises(subject.NATIVE.NativeHTTPError) as caught:
                owner.prepare()
        self.assertEqual(caught.exception.reason, "unavailable")
        # The start refused, not the probe: the runtime was already verified
        self.assertEqual(len(self.verified), 2)
        self.assertIsNone(owner.relay_decision)
        decide.assert_not_called()

    def sealed(self, owner):
        payload = owner.policy.shared.authenticate(
            owner.bootstrap._written, owner.session._written, owner.session.data["token"]
        )
        return json.loads(payload)["environment"]

    def test_the_answered_route_replaces_the_selected_proxy(self):
        owner = self.prepared(self.required())
        owner.operation.relay_answer = ("route", 40123, "0a" * 32)
        owner.start()
        self.assertEqual(
            self.sealed(owner),
            [
                ["HTTPS_PROXY", "http://ergopti:%s@127.0.0.1:40123" % ("0a" * 32)],
                ["NO_PROXY", ".corp.invalid"],
            ],
        )
        self.log.assert_called_once_with("started")
        self.assertEqual(owner.relay_decision.outcome, "required")

    def test_an_unanswered_or_refused_relay_starts_without_a_proxy(self):
        for answer, reason in (
            (("refused", "relay_listen_failed"), "relay_listen_failed"),
            (None, "relay_unavailable"),
        ):
            with self.subTest(answer=answer):
                owner = self.prepared(self.required())
                owner.operation.relay_answer = answer
                owner.start()
                self.assertEqual(self.sealed(owner), [["NO_PROXY", ".corp.invalid"]])
                self.assertEqual(self.receipt.read_text(encoding="utf-8"), reason + "\n")
                self.assertEqual(
                    (owner.relay_decision.outcome, owner.relay_decision.reason),
                    ("refused", reason),
                )
                self.assertTrue(owner.retire(5))


class ModulePaths(unittest.TestCase):
    def test_the_production_port_is_open(self):
        self.assertIs(subject.NATIVE_PRODUCTION_QUALIFIED, True)

    def test_the_loader_returns_the_executed_file(self):
        module = subject.load("serve_loader_probe", subject.SHARED / "../_shared" / self.POLICY)
        self.assertEqual(module.__name__, "serve_loader_probe")
        self.assertTrue(re.fullmatch(r"[0-9a-f]{64}", module.RUNTIME.sha256(b"")))

    POLICY = "ai/adapters/python/managed_ollama_daemon_authority.py"


if __name__ == "__main__":
    unittest.main()

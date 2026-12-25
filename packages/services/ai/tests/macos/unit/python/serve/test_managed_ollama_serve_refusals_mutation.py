# packages/services/ai/tests/macos/unit/python/serve/test_managed_ollama_serve_refusals_mutation.py

"""Pin the source refusals, sign-in relay and module paths of the serve owner."""

import json
import os
from pathlib import Path
import re
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import managed_ollama_serve_fixture as fixture

from managed_ollama_serve_fixture import ServeCase, subject
from serve_prepare_support import PROXY_NAMES, Stop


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

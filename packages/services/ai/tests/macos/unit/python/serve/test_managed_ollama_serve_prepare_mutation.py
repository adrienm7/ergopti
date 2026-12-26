# packages/services/ai/tests/macos/unit/python/serve/test_managed_ollama_serve_prepare_mutation.py

"""Pin the constructor, progress and preparation of the serve owner."""

import contextlib
import json
import math
import os
from pathlib import Path
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import managed_ollama_serve_fixture as fixture

from managed_ollama_serve_fixture import NOW, ServeCase, subject
from serve_prepare_support import Stop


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


if __name__ == "__main__":
    unittest.main()

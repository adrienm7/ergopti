# packages/services/ai/tests/macos/unit/python/ollama_pull/test_managed_ollama_pull_alias_mutation.py

"""Pin the pull's selection of a source alias."""

import json
import os
import types
import unittest
from unittest import mock

from pull_selection_support import ASSET, SelectionFixture
from pull_support import PULL, REFUSAL, RUNTIME_REFUSAL, SESSION_REFUSAL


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

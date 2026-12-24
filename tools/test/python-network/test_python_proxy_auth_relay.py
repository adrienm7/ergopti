# tools/test/python-network/test_python_proxy_auth_relay.py
"""The sign-in relay's command line and probe line, read in Python.

managed_ollama_proxy_relay_test.py reads the vectors shared with the Go relay
and the Lua policy. These tables pin the bounds of this reader: malformed
contracts and arguments, and answers off the contract.
"""

import copy
import json
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools/lib"))

from paths import shared  # noqa: E402

sys.path.insert(0, str(shared("core/network/adapters")))

import python_proxy_auth_relay as relay  # noqa: E402

UPSTREAM = "http://proxy.example:8080"


class RelayTests(unittest.TestCase):
    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.path = Path(owner.name) / "contract.json"
        self.contract = json.loads(relay.CONTRACT.read_text(encoding="utf-8"))
        self.policy = relay.ProxyAuthRelay()

    def load(self, contract):
        self.path.write_text(json.dumps(contract), encoding="utf-8")
        return relay.ProxyAuthRelay(self.path)

    def refused(self, reason, action, *arguments):
        with self.assertRaises(relay.RelayPolicyError) as caught:
            action(*arguments)
        self.assertEqual(str(caught.exception), reason)

    def test_the_name_of_the_installed_relay(self):
        self.assertEqual(relay.EXECUTABLE_NAME, "ergopti-proxy-relay")

    def test_the_contract(self):
        policy = self.policy
        self.assertEqual(policy.refusals, set(self.contract["refusals"]))
        self.assertEqual(policy.relay_user, self.contract["relay_user"])
        self.assertEqual(policy.sign_in_environment, tuple(self.contract["sign_in_environment"]))
        self.assertEqual(policy.schemes, set(self.contract["schemes"]))
        self.assertEqual(policy.statuses, set(self.contract["probe_statuses"]))
        self.assertEqual(policy.exits, self.contract["exit_codes"])
        self.contract["max_sign_in_value_bytes"] = 1
        self.assertEqual(self.load(self.contract).max_sign_in_value_bytes, 1)

    def test_a_malformed_contract_is_refused(self):
        refusals = self.contract["refusals"]
        exits = self.contract["exit_codes"]
        without = {name: key for name, key in refusals.items() if name != relay.UNAVAILABLE}
        for name, value in (
            ("schema_version", 2),
            ("refusals", list(refusals)),
            ("refusals", without),
            ("refusals", dict(refusals, Bad="network.relay.failed")),
            ("refusals", dict(refusals, bad="network.other.failed")),
            ("refusals", dict(refusals, bad=5)),
            ("exit_codes", dict(exits, ok=1)),
            ("exit_codes", dict(exits, refused="3")),
            ("exit_codes", dict(exits, invalid_arguments=None)),
            ("sign_in_environment", []),
            ("sign_in_environment", ["GOOD", "bad"]),
            ("sign_in_environment", ["GOOD", 5]),
            ("max_sign_in_value_bytes", 0),
            ("max_sign_in_value_bytes", -1),
            ("max_sign_in_value_bytes", "1"),
            ("max_sign_in_value_bytes", 1.5),
            ("relay_user", "Two words"),
            ("relay_user", 5),
            ("schemes", None),
        ):
            contract = copy.deepcopy(self.contract)
            contract[name] = value
            with self.subTest(name=name, value=value):
                self.refused("contract", self.load, contract)
        for name in self.contract:
            if name in ("token_bytes", "posix_schemes", "limits"):
                continue
            contract = copy.deepcopy(self.contract)
            del contract[name]
            with self.subTest(absent=name):
                self.refused("contract", self.load, contract)
        self.path.write_text("{", encoding="utf-8")
        self.refused("contract", relay.ProxyAuthRelay, self.path)
        self.refused("contract", relay.ProxyAuthRelay, self.path.with_name("absent"))

    def test_the_upstream(self):
        longest = "a" * 253
        for proxy, expected in (
            ("http://Proxy:1", "http://proxy:1"),
            ("http://proxy:65535/", "http://proxy:65535"),
            ("http://proxy:00080", "http://proxy:80"),
            ("http://%s:1" % longest, "http://%s:1" % longest),
            ("http://%sa:1" % longest, None),
            ("http://a..b:1", None),
            ("http://a_b:1", None),
            ("http://proxy:0", None),
            ("http://proxy:65536", None),
            ("http://proxy:1/path", None),
            (b"http://proxy:1", None),
        ):
            with self.subTest(proxy):
                self.assertEqual(relay.ProxyAuthRelay.upstream(proxy), expected)

    def test_the_authority(self):
        for origin, expected in (
            ("https://Host.example", "host.example:443"),
            ("https://host/", None),
            ("https://host:443", None),
            ("https://a..b", None),
            ("http://host", None),
            (None, None),
            (5, None),
        ):
            with self.subTest(origin):
                self.assertEqual(relay.ProxyAuthRelay.authority(origin), expected)

    def test_the_probe_command(self):
        timings = {"dial_ms": 1, "handshake_ms": 2}
        self.assertEqual(
            self.policy.probe_args(UPSTREAM, "host:443", timings),
            [
                "probe",
                "--upstream",
                UPSTREAM,
                "--authority",
                "host:443",
                "--dial-timeout-ms",
                "1",
                "--handshake-timeout-ms",
                "2",
            ],
        )
        for reason, upstream, authority, wrong in (
            ("upstream", UPSTREAM + "/", "host:443", timings),
            ("upstream", UPSTREAM, None, timings),
            ("authority", UPSTREAM, "host", timings),
            ("authority", UPSTREAM, "host:443 --more", timings),
            ("timings", UPSTREAM, "host:443", {"dial_ms": 0, "handshake_ms": 2}),
            ("timings", UPSTREAM, "host:443", {"dial_ms": 1, "handshake_ms": 0}),
            ("timings", UPSTREAM, "host:443", {"dial_ms": 1.0, "handshake_ms": 2}),
            ("timings", UPSTREAM, "host:443", {"dial_ms": 1}),
        ):
            with self.subTest(reason=reason, upstream=upstream, timings=wrong):
                self.refused(reason, self.policy.probe_args, upstream, authority, wrong)

    def test_the_sign_in_variables(self):
        limit = self.contract["max_sign_in_value_bytes"]
        longest = "é" * (limit // 2)
        first, second = self.policy.sign_in_environment
        self.assertEqual(
            self.policy.sign_in_values({first: longest, second: "b", "OTHER": "c"}),
            {first: longest, second: "b"},
        )
        self.assertEqual(self.policy.sign_in_values({first: "", second: "b"}), {second: "b"})
        for value in ("a\0", "a\r", "a\n", longest + "a"):
            self.refused("sign_in_environment", self.policy.sign_in_values, {second: value})

    def test_the_probe_answer(self):
        head = '{"schema":1,"status":"%s"%s}'
        negotiate = ',"scheme":"negotiate"'
        rejected = ',"reason":"sign_in_rejected"'
        for code, status, rest, expected in (
            (0, "not_needed", "", ("not_needed", None)),
            (0, "required", negotiate, ("required", "negotiate")),
            (3, "refused", rejected, ("refused", "sign_in_rejected")),
            (2, "refused", rejected, ("refused", "sign_in_rejected")),
        ):
            line = head % (status, rest)
            for end in ("", "\n", "\r\n"):
                self.assertEqual(self.policy.read_probe(code, line + end), expected)
        for code, line in (
            (False, head % ("not_needed", "")),
            (None, head % ("not_needed", "")),
            (1, head % ("not_needed", "")),
            (0, (head % ("not_needed", "")).encode()),
            (0, head % ("not_needed", ',"more":1')),
            (0, head % ("not_needed", "\n")),
            (0, head % ("other", "")),
            (0, (head % ("not_needed", "")).replace("1", "2")),
            (0, (head % ("not_needed", "")) + "\nmore"),
            (3, head % ("required", negotiate)),
            (0, head % ("required", "")),
            (0, head % ("required", ',"scheme":"basic"')),
            (0, head % ("required", negotiate + ',"more":1')),
            (0, head % ("refused", rejected)),
            (1, head % ("refused", rejected)),
            (3, head % ("refused", "")),
            (3, head % ("refused", ',"reason":"unknown"')),
            (3, head % ("refused", ',"reason":"relay_unavailable"')),
        ):
            with self.subTest(code=code, line=line):
                self.assertEqual(
                    self.policy.read_probe(code, line), ("refused", "relay_unavailable")
                )


if __name__ == "__main__":
    unittest.main()

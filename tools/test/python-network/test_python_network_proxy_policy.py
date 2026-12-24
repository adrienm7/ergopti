# tools/test/python-network/test_python_network_proxy_policy.py
"""The Python reading of the proxy contract: which route each URL takes.

The shared parity corpus proves the common cases on every language. These
tables pin the bounds this adapter owns: malformed contracts, URLs, relays and
bypass lists.
"""

import copy
import json
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools/lib"))

from paths import shared  # noqa: E402

ADAPTERS = shared("core/network/adapters")
sys.path.insert(0, str(ADAPTERS))

import python_network_proxy_policy as proxy  # noqa: E402

CONTRACT = json.loads((ADAPTERS.parent / "data/proxy_policy.json").read_text(encoding="utf-8"))
RELAY = "http://relay.example:8080"


def changed(path, value):
    """The contract with one field replaced, or removed when ``value`` is absent."""
    contract = copy.deepcopy(CONTRACT)
    owner = contract
    *parents, last = path.split(".")
    for name in parents:
        owner = owner[name]
    if value is Ellipsis:
        del owner[last]
    else:
        owner[last] = value
    return contract


class ProxyPolicyTests(unittest.TestCase):
    def setUp(self):
        self.policy = proxy.ProxyPolicy()

    def refused(self, action, *arguments):
        with self.assertRaises(proxy.ProxyPolicyError) as caught:
            action(*arguments)
        self.assertEqual(str(caught.exception), "proxy-policy-invalid")
        self.assertIsNone(caught.exception.__cause__)

    def test_the_contract_is_the_single_source(self):
        self.assertEqual(self.policy.maximum_bytes, CONTRACT["max_proxy_bytes"])
        self.assertEqual(self.policy.maximum_selections, CONTRACT["max_selections"])
        self.assertEqual(self.policy.maximum_hops, CONTRACT["redirects"]["max_hops"])
        self.assertEqual(
            self.policy.system_lookup_environment_exclusions,
            tuple(CONTRACT["system_lookup_environment_exclusions"]),
        )
        given = proxy.ProxyPolicy(changed("max_selections", 1))
        self.assertEqual(given.maximum_selections, 1)

    def test_a_malformed_contract_is_refused(self):
        names = ("environment_precedence.http", "environment_bypass_precedence")
        lists = names + ("system_lookup_environment_exclusions",)
        cases = [("schema_version", value) for value in (0, 2, True, "1", 1.0, ...)]
        cases += [(name, value) for name in lists for value in ([], ["a", "a"], [""], ["a", 1])]
        cases += [(name, "ab") for name in names]
        cases += [
            ("loopback." + name, [])
            for name in ("dns_hosts", "dns_suffixes", "ipv4_cidrs", "ipv6_addresses")
        ]
        cases += [
            ("allowed_proxy_schemes", []),
            ("loopback.ipv4_cidrs", ["nowhere"]),
            ("environment_precedence.https", ...),
            ("environment_precedence.ftp", ["ftp_proxy"]),
        ]
        cases += [
            (name, value)
            for name in ("max_proxy_bytes", "max_selections", "redirects.max_hops")
            for value in (0, -1, True, "1", 1.5, ...)
        ]
        for name, value in cases:
            with self.subTest(name=name, value=value):
                self.refused(proxy.ProxyPolicy, changed(name, value))
        for contract in ([], 5):
            self.refused(proxy.ProxyPolicy, contract)

    def routes(self, cases, environment=None):
        for url, expected in cases:
            with self.subTest(url=url):
                self.assertEqual(self.policy.route(url, environment or {}), expected)

    def test_the_local_host_never_uses_a_relay(self):
        relay = {name: RELAY for name in ("http_proxy", "https_proxy", "all_proxy")}
        direct, relayed = ("direct", None), ("environment", RELAY)
        self.routes(
            (
                ("http://localhost/", direct),
                ("http://LOCALHOST.:8080/", direct),
                ("https://a.localhost", direct),
                ("http://127.9.8.7/", direct),
                ("http://[::1]/", direct),
                ("http://alocalhost/", relayed),
                ("http://localhost.example/", relayed),
                ("http://128.0.0.1/", relayed),
                ("http://[::2]/", relayed),
                ("http://127.0.0.1.example/", relayed),
            ),
            relay,
        )
        whole = proxy.ProxyPolicy(changed("loopback.dns_suffixes", ["zone"]))
        self.assertEqual(whole.route("http://azone/", relay), direct)
        self.assertEqual(whole.route("http://zone/", relay), relayed)

    def test_invalid_urls_are_refused(self):
        for url in (
            None,
            b"http://a/",
            "ftp://a/",
            "//a/",
            "http://",
            "http://a/\x1f",
            "http://a/\x7f",
            "http://user@a/",
            "http://user:secret@a/",
            "http://:secret@a/",
            "http://a/#part",
            "http://a b/",
            "http://a\u00a0b/",
            "http://a:0/",
            "http://a:65536/",
            "http://a:x/",
            "http://a..b/",
            "http://[::1/",
        ):
            with self.subTest(url=url):
                self.refused(self.policy.route, url, {})
        self.routes(
            (url, ("native", None))
            for url in ("http://a/ ", "HTTP://a:1/", "http://a:65535/", "http://a!b/", "http://é/")
        )

    def test_invalid_environments_are_refused(self):
        for environment in (None, [], {"a": 1}, {1: "a"}, {"a": "b", "c": None}):
            with self.subTest(environment):
                self.refused(self.policy.route, "http://a/", environment)

    def test_the_first_variable_that_is_set_selects_the_relay(self):
        for url, names in (
            ("http://a/", ("http_proxy", "all_proxy", "ALL_PROXY")),
            ("HTTPS://a/", ("https_proxy", "HTTPS_PROXY", "all_proxy", "ALL_PROXY")),
        ):
            environment = {name: "http://%s:1" % name.replace("_", "-") for name in names}
            for name in names:
                self.assertEqual(
                    self.policy.route(url, environment), ("environment", environment[name])
                )
                environment[name] = ""
            self.assertEqual(self.policy.route(url, environment), ("native", None))
        self.assertEqual(self.policy.route("http://a/", {"HTTP_PROXY": RELAY}), ("native", None))

    def test_the_relay(self):
        for relay in (
            "socks5h://user:secret@relay:1",
            "http://user:two words@relay",
            "HTTP://relay/",
            "http://relay:65535",
            "http://a!b",
            "http://relay",
        ):
            self.routes((("http://a/", ("environment", relay)),), {"http_proxy": relay})
        for relay in (
            "ftp://relay",
            "relay:8080",
            "http://",
            "http://relay/path",
            "http://relay?query",
            "http://relay#part",
            "http://re lay",
            "http://relay:0",
            "http://relay:65536",
            "http://relay:x",
            "http://relay/\x1f",
            "http://relay\x7f",
            "http://[relay",
        ):
            with self.subTest(relay=relay):
                self.refused(self.policy.route, "http://a/", {"http_proxy": relay})
        # The limit counts bytes, and is itself allowed.
        small = proxy.ProxyPolicy(changed("max_proxy_bytes", 10))
        self.assertEqual(
            small.route("http://a/", {"http_proxy": "http://é1"}), ("environment", "http://é1")
        )
        self.refused(small.route, "http://a/", {"http_proxy": "http://é12"})

    def test_the_bypass_list(self):
        for url, bypass, direct in (
            ("http://a.example/", "*", True),
            ("http://a.example/", " x , A.Example ", True),
            ("http://a.example/", "example", True),
            ("http://a.example/", ".example", True),
            ("http://a.example/", "*.example", True),
            ("http://a.example/", "example.", True),
            ("http://aexample/", "example", False),
            ("http://a.example/", "b.example", False),
            ("http://a.example/", "", False),
            ("http://a.example/", ",,", False),
            ("http://a.example/", "a.example:80", True),
            ("http://a.example/", "a.example:81", False),
            ("http://a.example:81/", "a.example:81", True),
            ("https://a.example/", "a.example:443", True),
            ("https://a.example/", "a.example:80", False),
            ("http://a.example/", "http://a.example", True),
            ("http://a.example/", "user@a.example", False),
            ("http://a.example/", "user:secret@a.example", False),
            ("http://a.example/", "a.example:x, a.example", True),
            ("http://a.example/", "a.example:x", False),
            ("http://a.example/", "[a, a.example", True),
            ("http://10.1.2.3/", "10.1.0.0/16", True),
            ("http://10.1.2.3/", "10.1.9.9/16", True),
            ("http://10.1.2.3/", "10.2.0.0/16", False),
            ("http://10.1.2.3/", "10.1.2.3", True),
            ("http://10.1.2.3/", "x/8,10.1.2.3", True),
            ("http://[2001:db8::1]/", "2001:db8:0::1", True),
            ("http://[2001:db8::1]/", "2001:db8::2", False),
            ("http://[2001:db8::1]/", "2001:db8::/32", True),
            ("http://[2001:db8::1]/", "[2001:db8::1]:80", True),
            ("http://[fe80:0::1%eth0]/", "fe80::1%eth0", True),
            ("http://[fe80::1%eth0]/", "fe80::1%eth1", False),
        ):
            with self.subTest(url=url, bypass=bypass):
                self.assertEqual(
                    self.policy.route(url, {"no_proxy": bypass, "all_proxy": RELAY}),
                    ("direct", None) if direct else ("environment", RELAY),
                )
        both = {"no_proxy": "", "NO_PROXY": "a.example", "all_proxy": RELAY}
        self.assertEqual(self.policy.route("http://a.example/", both), ("direct", None))
        both["no_proxy"] = "b.example"
        self.assertEqual(self.policy.route("http://a.example/", both), ("environment", RELAY))


if __name__ == "__main__":
    unittest.main()

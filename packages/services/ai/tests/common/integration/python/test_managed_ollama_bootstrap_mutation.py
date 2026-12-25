# packages/services/ai/tests/common/integration/python/test_managed_ollama_bootstrap_mutation.py

"""Pin the private bootstrap envelope, its contract admission and the capture."""

import base64
import hashlib
import hmac
import importlib.util
import json
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

SOURCE = Path(__file__).resolve().parents[4] / "src" / "common" / "adapters" / "python"
SPEC = importlib.util.spec_from_file_location(
    "bootstrap_mutation_subject", SOURCE / "managed_ollama_bootstrap.py"
)
BOOT = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(BOOT)

CONTRACT = {
    "schema_version": 1,
    "maximum_metadata_bytes": 100000,
    "hmac_domain": "TEST_DOMAIN\n",
    "trust_environment": ["SSL_CERT_FILE", "SSL_CERT_DIR"],
    "maximum_certificate_bytes": 7,
    "maximum_certificate_files": 9,
}
PROXY = SimpleNamespace(
    maximum_bytes=4096,
    system_lookup_environment_exclusions=("ALL_PROXY", "HTTPS_PROXY"),
    bypass_order=("no_proxy", "NO_PROXY", "ALL_PROXY"),
)
TOKEN = "0f" * 32
SESSION = b'{"session":1}'


class Fixture(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.path = Path(temporary.name) / "contract.json"

    def policy(self, proxy=PROXY, pin=None, **changes):
        self.path.write_text(json.dumps({**CONTRACT, **changes}))
        return BOOT.BootstrapPolicy(self.path, proxy, expected_contract_sha256=pin)

    def refused(self, reason, function, *arguments, **keywords):
        with self.assertRaises(BOOT.BootstrapRefusal) as caught:
            function(*arguments, **keywords)
        self.assertEqual(str(caught.exception), reason)
        return caught.exception


# ================================
# ===== 1) Lexical functions =====
# ================================


class LexicalTests(Fixture):
    def test_metadata_reads_nested_objects(self):
        self.assertEqual(BOOT.metadata(b'{"a":{"b":[1]},"c":2}'), {"a": {"b": [1]}, "c": 2})

    def test_metadata_refuses_duplicates_and_garbage_without_context(self):
        for raw in (b'{"a":1,"a":2}', b'{"x":{"a":1,"a":1}}', b"{", b"\xff\xfe\xff", None):
            with self.subTest(raw=raw):
                self.refused("policy", BOOT.metadata, raw)
        self.assertTrue(self.refused("policy", BOOT.metadata, "{secret").__suppress_context__)

    def test_encode_is_sorted_compact_raw_utf8(self):
        self.assertEqual(
            BOOT.encode({"b": "é", "a": [1, 2]}), '{"a":[1,2],"b":"é"}'.encode("utf-8")
        )


# =====================================
# ===== 2) Contract and admission =====
# =====================================


class ContractTests(Fixture):
    def test_admitted_contract_publishes_every_field(self):
        policy = self.policy()
        self.assertEqual(policy.domain, b"TEST_DOMAIN\n")
        self.assertEqual(policy.maximum_bytes, 100000)
        self.assertEqual(policy.maximum_value_bytes, 4096)
        self.assertEqual(
            policy.names,
            ("ALL_PROXY", "HTTPS_PROXY", "no_proxy", "NO_PROXY", "SSL_CERT_FILE", "SSL_CERT_DIR"),
        )
        self.assertEqual(policy.trust_names, ("SSL_CERT_FILE", "SSL_CERT_DIR"))
        self.assertEqual(policy.sha256, hashlib.sha256(self.path.read_bytes()).hexdigest())

    def test_smallest_positive_limits_are_admitted(self):
        policy = self.policy(
            maximum_metadata_bytes=1, maximum_certificate_bytes=1, maximum_certificate_files=1
        )
        self.assertEqual(policy.maximum_bytes, 1)

    def test_pinned_digest_must_match_the_file_bytes(self):
        self.policy()
        digest = hashlib.sha256(self.path.read_bytes()).hexdigest()
        self.assertEqual(self.policy(pin=digest).sha256, digest)
        other = ("0" if digest[0] != "0" else "1") + digest[1:]
        for pin in (other, digest.upper(), digest[:-1], digest.encode(), "é" * 64, ""):
            with self.subTest(pin=pin):
                self.refused("policy", self.policy, pin=pin)

    def test_schema_keys_and_version_are_exact(self):
        self.refused("policy", self.policy, extra=1)
        self.path.write_text(json.dumps({k: v for k, v in CONTRACT.items() if k != "hmac_domain"}))
        self.refused("policy", BOOT.BootstrapPolicy, self.path, PROXY)
        for version in (True, 1.0, 2, 0, "1"):
            with self.subTest(version=version):
                self.refused("policy", self.policy, schema_version=version)

    def test_limits_are_positive_integers(self):
        for key in (
            "maximum_metadata_bytes",
            "maximum_certificate_bytes",
            "maximum_certificate_files",
        ):
            for value in (0, -1, True, 1.5, "5"):
                with self.subTest(key=key, value=value):
                    self.refused("policy", self.policy, **{key: value})

    def test_trust_environment_is_a_unique_list_of_names(self):
        for value in ([], "AB", {"A": 1}, ["A", "A"], ["A", ""], [1], ["A\0B"], [["A"]]):
            with self.subTest(value=value):
                self.refused("policy", self.policy, trust_environment=value)

    def test_domain_is_non_empty_ascii_text(self):
        for value in ("", "é", 5, ["a"]):
            with self.subTest(value=value):
                self.refused("policy", self.policy, hmac_domain=value)

    def test_unreadable_contract_is_a_policy_refusal(self):
        error = self.refused("policy", BOOT.BootstrapPolicy, self.path, PROXY)
        self.assertTrue(error.__suppress_context__)


# ===================================
# ===== 3) Sealing and receipts =====
# ===================================


class EnvelopeTests(Fixture):
    def envelope(self, body, session=SESSION, **changes):
        digest = hashlib.sha256(session).hexdigest()
        message = b"TEST_DOMAIN\n" + digest.encode() + b"\n" + body
        value = {
            "version": 1,
            "session_sha256": digest,
            "payload": base64.b64encode(body).decode(),
            "mac": hmac.new(bytes.fromhex(TOKEN), message, hashlib.sha256).hexdigest(),
            **changes,
        }
        return (json.dumps(value, sort_keys=True, separators=(",", ":")) + "\n").encode()

    def test_seal_produces_the_exact_wire_and_authenticates_back(self):
        policy = self.policy()
        wire = policy.seal(b"payload", SESSION, TOKEN)
        self.assertEqual(wire, self.envelope(b"payload"))
        self.assertEqual(policy.authenticate(wire, SESSION, TOKEN), b"payload")

    def test_a_single_byte_payload_and_session_are_enough(self):
        policy = self.policy()
        wire = policy.seal(b"p", b"s", TOKEN)
        self.assertEqual(policy.authenticate(wire, b"s", TOKEN), b"p")

    def test_seal_refuses_malformed_inputs(self):
        policy = self.policy()
        cases = [
            (b"p", SESSION, TOKEN.upper()),
            (b"p", SESSION, TOKEN[:-2]),
            (b"p", SESSION, TOKEN + "00"),
            (b"p", SESSION, TOKEN.encode()),
            (bytearray(b"p"), SESSION, TOKEN),
            (b"", SESSION, TOKEN),
            (b"p", bytearray(SESSION), TOKEN),
            (b"p", b"", TOKEN),
        ]
        for case in cases:
            with self.subTest(case=case):
                self.refused("session", policy.seal, *case)

    def test_payload_and_wire_bounds_are_inclusive(self):
        length = len(self.envelope(b"payload"))
        exact = self.policy(maximum_metadata_bytes=length)
        wire = exact.seal(b"payload", SESSION, TOKEN)
        self.assertEqual(len(wire), length)
        self.assertEqual(exact.authenticate(wire, SESSION, TOKEN), b"payload")
        short = self.policy(maximum_metadata_bytes=length - 1)
        self.refused("policy", short.seal, b"payload", SESSION, TOKEN)
        self.refused("session", short.authenticate, wire, SESSION, TOKEN)
        small = self.policy(maximum_metadata_bytes=8)
        self.refused("policy", small.seal, b"x" * 8, SESSION, TOKEN)
        self.refused("session", small.seal, b"x" * 9, SESSION, TOKEN)

    def test_authenticate_refuses_non_bytes_and_empty_wire(self):
        policy = self.policy()
        wire = self.envelope(b"payload")
        for value in (b"", bytearray(wire), wire.decode()):
            with self.subTest(value=value):
                self.refused("session", policy.authenticate, value, SESSION, TOKEN)

    def test_authenticate_refuses_each_altered_field(self):
        policy = self.policy()
        other = "0" * 64
        cases = {
            "version bool": {"version": True},
            "version float": {"version": 1.0},
            "version two": {"version": 2},
            "extra": {"extra": 1},
            "session digest": {"session_sha256": other},
            "mac": {"mac": other},
            "session type": {"session_sha256": 1},
            "payload type": {"payload": 1},
            "mac type": {"mac": None},
            "non-ascii mac": {"mac": "é"},
            "payload alphabet": {"payload": "cGF5!bG9hZA=="},
            "payload text": {"payload": "é"},
        }
        for name, change in cases.items():
            with self.subTest(name=name):
                wire = self.envelope(b"payload", **change)
                self.refused("session", policy.authenticate, wire, SESSION, TOKEN)

    def test_authenticate_binds_session_bytes_and_token(self):
        policy = self.policy()
        wire = self.envelope(b"payload")
        self.refused("session", policy.authenticate, wire, b"other", TOKEN)
        self.refused("session", policy.authenticate, wire, SESSION, "1" * 64)

    def test_non_canonical_base64_is_refused_despite_a_valid_mac(self):
        policy = self.policy()
        wire = self.envelope(b"a", payload="YR==")
        self.assertEqual(base64.b64decode("YR=="), b"a")
        self.refused("session", policy.authenticate, wire, SESSION, TOKEN)

    def test_missing_field_list_and_broken_json_are_refused(self):
        policy = self.policy()
        value = json.loads(self.envelope(b"payload"))
        del value["mac"]
        for wire in (BOOT.encode(value), BOOT.encode(list(value) + ["mac"])):
            self.refused("session", policy.authenticate, wire, SESSION, TOKEN)
        with self.assertRaises(BOOT.BootstrapRefusal):
            policy.authenticate(b"{", SESSION, TOKEN)


# ==============================
# ===== 4) Process capture =====
# ==============================


class CaptureTests(Fixture):
    def capture(self, environment, *, trust=True, timeout=5, cwd="/work", policy=None):
        policy = policy or self.policy()
        with (
            patch.object(BOOT.os, "environ", environment),
            patch.object(BOOT.os, "getcwd", return_value=cwd),
        ):
            return policy.capture(timeout, inherited_trust=trust)

    def payload(self, snapshot):
        wire = snapshot.authenticated_bytes(SESSION, TOKEN)
        return snapshot.policy.authenticate(wire, SESSION, TOKEN)

    def test_captures_only_policy_names_with_exact_payload(self):
        environment = {
            "no_proxy": "",
            "HTTPS_PROXY": "http://é",
            "SSL_CERT_DIR": "/certs",
            "UNRELATED": "secret",
        }
        snapshot = self.capture(environment, timeout=77)
        expected = {
            "environment": [
                ["HTTPS_PROXY", "http://é"],
                ["no_proxy", ""],
                ["SSL_CERT_DIR", "/certs"],
            ],
            "store": {"mode": "default", "value": "", "cwd": "/work"},
            "idle_timeout_ms": 77,
        }
        self.assertEqual(self.payload(snapshot), BOOT.encode(expected))
        self.assertEqual(snapshot.environment(), expected["environment"])

    def test_refused_trust_drops_the_anchor_variables_only(self):
        environment = {"ALL_PROXY": "a", "SSL_CERT_FILE": "f", "SSL_CERT_DIR": "d"}
        snapshot = self.capture(environment, trust=False)
        self.assertEqual(snapshot.environment(), [["ALL_PROXY", "a"]])

    def test_store_fields_for_default_and_environment_store(self):
        self.assertEqual(
            self.capture({}).store_fields(),
            {"store_mode": "default", "store_cwd": "/work", "models_path": "", "proxy_url": ""},
        )
        self.assertEqual(
            self.capture({"OLLAMA_MODELS": "rel/é"}).store_fields(),
            {
                "store_mode": "environment",
                "store_cwd": "/work",
                "models_path": "rel/é",
                "proxy_url": "",
            },
        )

    def test_idle_timeout_and_trust_types(self):
        for value in (1, 2**31 - 1):
            payload = json.loads(self.payload(self.capture({}, timeout=value)))
            self.assertEqual(payload["idle_timeout_ms"], value)
        for value in (0, -1, 2**31, True, 1.0, "1"):
            with self.subTest(timeout=value):
                self.refused("policy", self.capture, {}, timeout=value)
        for value in (0, 1, None):
            with self.subTest(trust=value):
                self.refused("policy", self.capture, {}, trust=value)

    def test_value_limit_counts_utf8_bytes(self):
        proxy = SimpleNamespace(**{**vars(PROXY), "maximum_bytes": 4})
        policy = self.policy(proxy=proxy)
        for name in ("ALL_PROXY", "OLLAMA_MODELS"):
            with self.subTest(name=name):
                self.capture({name: "éé"}, policy=policy)
                self.refused("policy", self.capture, {name: "ééa"}, policy=policy)

    def test_hostile_values_and_directories_are_refused(self):
        self.refused("policy", self.capture, {}, cwd="relative")
        self.refused("policy", self.capture, {}, cwd="/a\0b")
        self.refused("policy", self.capture, {"ALL_PROXY": "a\0"})
        self.refused("policy", self.capture, {"OLLAMA_MODELS": "a\0"})
        self.refused("policy", self.capture, {"ALL_PROXY": "\udcff"})
        with patch.object(BOOT.os, "getcwd", side_effect=FileNotFoundError):
            self.refused("policy", self.policy().capture, 1, inherited_trust=True)

    def test_payload_bound_is_inclusive(self):
        size = len(self.payload(self.capture({})))
        self.capture({}, policy=self.policy(maximum_metadata_bytes=size))
        short = self.policy(maximum_metadata_bytes=size - 1)
        self.refused("policy", self.capture, {}, policy=short)

    def test_changes_replace_remove_and_append_without_touching_the_original(self):
        original = self.capture(
            {"ALL_PROXY": "a", "HTTPS_PROXY": "h", "no_proxy": "n", "OLLAMA_MODELS": "/m"}
        )
        changed = original.with_environment(
            {"HTTPS_PROXY": "new", "no_proxy": None, "NO_PROXY": "N", "SSL_CERT_DIR": None}
        )
        self.assertEqual(
            changed.environment(), [["ALL_PROXY", "a"], ["HTTPS_PROXY", "new"], ["NO_PROXY", "N"]]
        )
        self.assertEqual(
            original.environment(), [["ALL_PROXY", "a"], ["HTTPS_PROXY", "h"], ["no_proxy", "n"]]
        )
        self.assertEqual(changed.store_fields(), original.store_fields())
        self.assertEqual(json.loads(self.payload(changed))["environment"], changed.environment())
        self.assertEqual(original.with_environment({}).environment(), original.environment())

    def test_environment_returns_a_private_copy(self):
        snapshot = self.capture({"ALL_PROXY": "a"})
        snapshot.environment()[0][1] = "mutated"
        self.assertEqual(snapshot.environment(), [["ALL_PROXY", "a"]])

    def test_changes_are_validated(self):
        snapshot = self.capture({})
        for changes in (
            [],
            (("ALL_PROXY", "a"),),
            {"UNRELATED": "a"},
            {"ALL_PROXY": 1},
            {"ALL_PROXY": "a\0"},
        ):
            with self.subTest(changes=changes):
                self.refused("policy", snapshot.with_environment, changes)

    def test_changed_values_and_payload_stay_bounded(self):
        proxy = SimpleNamespace(**{**vars(PROXY), "maximum_bytes": 4})
        snapshot = self.capture({}, policy=self.policy(proxy=proxy))
        kept = snapshot.with_environment({"ALL_PROXY": "éé"})
        self.assertEqual(kept.environment(), [["ALL_PROXY", "éé"]])
        self.refused("policy", snapshot.with_environment, {"ALL_PROXY": "ééa"})
        size = len(self.payload(self.capture({"ALL_PROXY": "abc"})))
        bounded = self.capture({}, policy=self.policy(maximum_metadata_bytes=size))
        bounded.with_environment({"ALL_PROXY": "abc"})
        self.refused("policy", bounded.with_environment, {"ALL_PROXY": "abcd"})


if __name__ == "__main__":
    unittest.main()

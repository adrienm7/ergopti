# packages/services/ai/tests/common/integration/python/test_managed_ollama_daemon_authority_mutation.py

"""Pin the binding between a private session, its alias proof and its listener."""

import importlib.util
import json
from pathlib import Path
import unittest

SOURCE = Path(__file__).resolve().parents[4] / "src" / "common" / "adapters" / "python"
SPEC = importlib.util.spec_from_file_location(
    "authority_mutation_subject", SOURCE / "managed_ollama_daemon_authority.py"
)
AUTHORITY = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(AUTHORITY)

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
PROOF = {
    "version": 1,
    "nonce": "e" * 32,
    "directory_device": "1",
    "directory_inode": "2",
    "ancestor_device": "3",
    "ancestor_inode": "4",
    "lease_device": "5",
    "lease_inode": "6",
    "binary_sha256": "c" * 64,
}
LISTENER = {
    "pid": 42,
    "uid": 501,
    "start_seconds": "100",
    "start_microseconds": "200",
    "device": "7",
    "inode": "8",
}


def authority(**listener):
    return {"source_alias": dict(PROOF), "listener": {**LISTENER, **listener}}


class Fixture(unittest.TestCase):
    def refused(self, function, *arguments):
        with self.assertRaises(AUTHORITY.AuthorityRefusal) as caught:
            function(*arguments)
        self.assertEqual(str(caught.exception), "session")


# ==================================
# ===== 1) Exact proof fields ======
# ==================================


class ValidateTests(Fixture):
    def test_returns_private_copies_of_the_admitted_proof(self):
        value = authority()
        result = AUTHORITY.validate(value, dict(SESSION), 501)
        self.assertEqual(result, value)
        self.assertIsNot(result["listener"], value["listener"])
        self.assertIsNot(result["source_alias"], value["source_alias"])

    def test_inclusive_numeric_bounds(self):
        for uid in (0, 2**32 - 1):
            AUTHORITY.validate(authority(uid=uid), SESSION, uid)
        for listener in (
            {"pid": 1},
            {"pid": 2**31 - 1},
            {"start_seconds": str(2**64 - 1)},
            {"start_microseconds": "999999"},
            {"start_seconds": "0", "start_microseconds": "0"},
        ):
            with self.subTest(listener=listener):
                AUTHORITY.validate(authority(**listener), SESSION, 501)
        AUTHORITY.validate(
            authority(device=str(2**32 - 1), inode=str(2**64 - 1)),
            {**SESSION, "device": str(2**32 - 1), "inode": str(2**64 - 1)},
            501,
        )

    def test_listener_fields_out_of_bounds(self):
        for listener in (
            {"pid": 0},
            {"pid": -1},
            {"pid": 2**31},
            {"pid": True},
            {"pid": "42"},
            {"uid": 502},
            {"uid": 501.0},
            {"start_seconds": str(2**64)},
            {"start_seconds": "01"},
            {"start_seconds": 100},
            {"start_microseconds": "1000000"},
            {"start_microseconds": "-1"},
            {"device": "9"},
            {"inode": "9"},
            {"extra": 1},
        ):
            with self.subTest(listener=listener):
                self.refused(AUTHORITY.validate, authority(**listener), SESSION, 501)

    def test_matching_session_identity_is_still_bounded(self):
        for device, inode in ((str(2**32), "8"), ("7", "0")):
            with self.subTest(device=device, inode=inode):
                session = {**SESSION, "device": device, "inode": inode}
                value = authority(device=device, inode=inode)
                self.refused(AUTHORITY.validate, value, session, 501)

    def test_expected_uid_is_a_bounded_integer(self):
        for uid, expected in ((1, True), (-1, -1), (2**32, 2**32), (501, 501.0)):
            with self.subTest(expected=expected):
                self.refused(AUTHORITY.validate, authority(uid=uid), SESSION, expected)

    def test_shape_and_binary_identity(self):
        missing = authority()
        del missing["listener"]["start_seconds"]
        foreign = authority()
        foreign["source_alias"]["binary_sha256"] = "f" * 64
        broken = authority()
        broken["source_alias"]["nonce"] = "short"
        for value in (
            {**authority(), "extra": 1},
            {"listener": LISTENER},
            list(authority()),
            {**authority(), "listener": list(LISTENER)},
            {**authority(), "listener": None},
            missing,
            foreign,
            broken,
        ):
            with self.subTest(value=value):
                self.refused(AUTHORITY.validate, value, SESSION, 501)

    def test_invalid_session_is_refused(self):
        self.refused(AUTHORITY.validate, authority(), {**SESSION, "port": "1"}, 501)


# ===============================
# ===== 2) Sealed envelopes =====
# ===============================


class RecordingPolicy:
    def __init__(self, raw=b""):
        self.raw = raw
        self.calls = []

    def seal(self, *arguments):
        self.calls.append(arguments)
        return b"sealed"

    def authenticate(self, *arguments):
        self.calls.append(arguments)
        return self.raw


class EnvelopeTests(Fixture):
    def setUp(self):
        self.session = json.dumps(SESSION).encode()

    def test_seal_hands_canonical_bytes_and_session_token_to_the_policy(self):
        policy = RecordingPolicy()
        self.assertEqual(AUTHORITY.seal(authority(), self.session, policy, 501), b"sealed")
        canonical = json.dumps(authority(), sort_keys=True, separators=(",", ":")).encode()
        self.assertEqual(policy.calls, [(canonical, self.session, SESSION["token"])])

    def test_seal_refuses_before_the_policy_sees_anything(self):
        policy = RecordingPolicy()
        self.refused(AUTHORITY.seal, authority(), b"{}", policy, 501)
        self.refused(AUTHORITY.seal, authority(), b"nope", policy, 501)
        self.refused(AUTHORITY.seal, authority(pid=0), self.session, policy, 501)
        self.assertEqual(policy.calls, [])

    def test_authenticate_validates_what_the_policy_returns(self):
        policy = RecordingPolicy(json.dumps(authority()).encode())
        result = AUTHORITY.authenticate(b"wire", self.session, policy, 501)
        self.assertEqual(result, authority())
        self.assertEqual(policy.calls, [(b"wire", self.session, SESSION["token"])])
        self.refused(AUTHORITY.authenticate, b"wire", self.session, policy, 502)

    def test_authenticate_refuses_bad_session_and_bad_payload(self):
        for session, raw in ((b"{}", b"{}"), (self.session, b"[]"), (self.session, b"{")):
            with self.subTest(session=session, raw=raw):
                self.refused(AUTHORITY.authenticate, b"wire", session, RecordingPolicy(raw), 501)


# ==============================
# ===== 3) Bound image port ====
# ==============================


class Ports:
    def __init__(self, found):
        self.found = found
        self.calls = []

    def discover(self, *arguments, **keywords):
        self.calls.append(("discover", arguments, keywords))
        return self.found

    def open_request(self, *arguments, **keywords):
        self.calls.append(("open", arguments, keywords))
        return "opened"


class BoundPortTests(Fixture):
    def bound(self, found=LISTENER):
        ports = Ports(found)
        return ports, AUTHORITY.BoundAliasPorts(ports, authority(), SESSION, 501)

    def test_discover_forwards_arguments_with_the_proof(self):
        ports, bound = self.bound(dict(LISTENER))
        self.assertEqual(bound.discover("a", "b"), LISTENER)
        self.assertEqual(ports.calls, [("discover", ("a", "b"), {"source_alias": PROOF})])

    def test_discover_refuses_another_image(self):
        _, bound = self.bound({**LISTENER, "pid": 43})
        self.refused(bound.discover)

    def test_open_request_requires_the_bound_listener_in_fifth_position(self):
        for extra in ((), ("tail",)):
            ports, bound = self.bound()
            arguments = (1, 2, 3, 4, dict(LISTENER), *extra)
            self.assertEqual(bound.open_request(*arguments), "opened")
            self.assertEqual(ports.calls, [("open", arguments, {"source_alias": PROOF})])

    def test_open_request_refuses_before_any_byte(self):
        for arguments in ((), (1, 2, 3, 4), (LISTENER, 2, 3, 4, {**LISTENER, "pid": 43})):
            with self.subTest(arguments=arguments):
                ports, bound = self.bound()
                self.refused(bound.open_request, *arguments)
                self.assertEqual(ports.calls, [])

    def test_construction_validates_the_authority(self):
        self.refused(AUTHORITY.BoundAliasPorts, Ports(None), authority(), SESSION, 502)


if __name__ == "__main__":
    unittest.main()

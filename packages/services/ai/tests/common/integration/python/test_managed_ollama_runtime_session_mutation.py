# packages/services/ai/tests/common/integration/python/test_managed_ollama_runtime_session_mutation.py

"""Private daemon session, signed requests and signed receipts.

The signatures are computed here from the wire format the Go daemon signs,
independently of the module, so a change of either payload is seen.
"""

import hashlib
import hmac
import importlib.util
import json
from pathlib import Path
import re
import unittest

SOURCE = (
    Path(__file__).resolve().parents[4]
    / "src"
    / "common"
    / "adapters"
    / "python"
    / "managed_ollama_runtime.py"
)
SPEC = importlib.util.spec_from_file_location("ollama_runtime_session_under_test", SOURCE)
RUNTIME = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(RUNTIME)
Refusal = RUNTIME.RuntimeRefusal

ADMISSION = "/api/ergopti-native-http-admission"
TOKEN = "0f" * 32
CHALLENGE = "9e" * 32
OPERATION = "7c" * 16
SESSION = {
    "version": 1,
    "token": TOKEN,
    "source_commit": "a1" * 20,
    "binary_sha256": "b2" * 32,
    "asset_sha256": "c3" * 32,
    "device": "16777220",
    "inode": "42",
    "port": "11434",
}
LISTENER = {"pid": 321, "device": "16777220", "inode": "42"}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def sign(payload):
    return hmac.new(TOKEN.encode(), payload, hashlib.sha256).hexdigest()


class RefusalCase(unittest.TestCase):
    def refuse(self, reason, function, *arguments, **options):
        with self.assertRaises(Refusal) as caught:
            function(*arguments, **options)
        self.assertEqual(str(caught.exception), reason)


class PrivateSessionTests(RefusalCase):
    """The lease file of one daemon."""

    def test_a_valid_session_is_returned_as_is_at_its_bounds(self):
        for changes in (
            {},
            {"port": "1024", "device": "0", "inode": "18446744073709551615"},
            {"port": "65535"},
        ):
            session = {**SESSION, **changes}
            self.assertIs(RUNTIME.private_session(session), session)

    def test_each_field_is_checked(self):
        cases = [
            {"version": 2},
            {"version": True},
            {"version": 1.0},
            {"extra": 1},
            {"port": "1023"},
            {"port": "65536"},
            {"port": "0"},
        ]
        for name in ("token", "source_commit", "binary_sha256", "asset_sha256"):
            valid = SESSION[name]
            cases += [
                {name: None},
                {name: valid[:-1]},
                {name: valid + "0"},
                {name: valid + "\n"},
                {name: valid.upper()},
            ]
        for name in ("device", "inode", "port"):
            cases += [{name: 2048}, {name: "02048"}, {name: "2048\n"}, {name: "-1"}, {name: ""}]
        for name in ("device", "inode"):
            cases.append({name: "18446744073709551616"})
        for changes in cases:
            with self.subTest(changes=changes):
                self.refuse("session", RUNTIME.private_session, {**SESSION, **changes})
        incomplete = dict(SESSION)
        del incomplete["port"]
        for value in (incomplete, list(SESSION), None):
            with self.subTest(value=value):
                self.refuse("session", RUNTIME.private_session, value)


class HeaderTests(RefusalCase):
    """What the daemon receives and authenticates."""

    def test_an_admission_request_is_signed_without_an_operation(self):
        headers, challenge = RUNTIME.authenticated_headers(
            SESSION, "GET", ADMISSION, challenge=CHALLENGE
        )
        payload = (
            "ERGOPTI_NATIVE_AUTH_V1\nGET\n127.0.0.1:11434\n"
            + ADMISSION
            + "\ne3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855\n\n"
            + CHALLENGE
        )
        self.assertEqual(challenge, CHALLENGE)
        self.assertEqual(
            headers,
            [
                ("Accept-Encoding", "identity"),
                ("X-Ergopti-Native-Session", sign(payload.encode())),
                ("X-Ergopti-Native-Challenge", CHALLENGE),
                (
                    "X-Ergopti-Native-Body-SHA256",
                    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
                ),
            ],
        )

    def test_a_pull_request_signs_its_body_and_its_operation(self):
        headers, _ = RUNTIME.authenticated_headers(
            SESSION, "POST", "/api/pull", b"body", OPERATION, CHALLENGE
        )
        body = digest(b"body")
        payload = "\n".join(
            (
                "ERGOPTI_NATIVE_AUTH_V1",
                "POST",
                "127.0.0.1:11434",
                "/api/pull",
                body,
                OPERATION,
                CHALLENGE,
            )
        )
        self.assertEqual(
            headers,
            [
                ("Accept-Encoding", "identity"),
                ("X-Ergopti-Native-Session", sign(payload.encode())),
                ("X-Ergopti-Native-Challenge", CHALLENGE),
                ("X-Ergopti-Native-Body-SHA256", body),
                ("Content-Type", "application/json"),
                ("X-Ergopti-Native-Operation", OPERATION),
            ],
        )

    def test_a_status_request_names_its_operation_without_a_content_type(self):
        headers, _ = RUNTIME.authenticated_headers(SESSION, "GET", ADMISSION, b"", OPERATION)
        names = [name for name, _ in headers]
        self.assertIn(("X-Ergopti-Native-Operation", OPERATION), headers)
        self.assertNotIn("Content-Type", names)

    def test_every_request_draws_its_own_challenge(self):
        challenges = {RUNTIME.authenticated_headers(SESSION, "GET", ADMISSION)[1] for _ in range(8)}
        self.assertEqual(len(challenges), 8)
        for challenge in challenges:
            self.assertIsNotNone(re.fullmatch(r"[a-f0-9]{64}", challenge))

    def test_every_other_request_is_refused(self):
        for arguments in (
            ("POST", ADMISSION, b"", OPERATION),
            ("GET", "/api/pull", b"", OPERATION),
            ("GET", "/api/tags"),
            ("GET", ADMISSION, ""),
            ("GET", ADMISSION, None),
            ("GET", ADMISSION, b"", OPERATION + "0"),
            ("GET", ADMISSION, b"", OPERATION + "\n"),
            ("GET", ADMISSION, b"", OPERATION.upper()),
            ("GET", ADMISSION, b"", ""),
            ("GET", ADMISSION, b"", 7),
            ("POST", "/api/pull", b"{}"),
            ("GET", ADMISSION, b"", None, CHALLENGE + "0"),
            ("GET", ADMISSION, b"", None, ""),
            ("GET", ADMISSION, b"", None, 7),
        ):
            with self.subTest(arguments=arguments):
                self.refuse("protocol", RUNTIME.authenticated_headers, SESSION, *arguments)

    def test_an_invalid_session_signs_nothing(self):
        self.refuse(
            "session",
            RUNTIME.authenticated_headers,
            {**SESSION, "port": "80"},
            "GET",
            ADMISSION,
        )


class ReceiptTests(RefusalCase):
    """What the daemon answers, bound to the socket that answered."""

    def document(self, operation=False, **changes):
        value = {
            "version": 1,
            "capability": "ERGOPTI_OLLAMA_NATIVE_HTTP_V1",
            "pid": 321,
            **{name: SESSION[name] for name in SESSION if name not in ("version", "token")},
            "lease_id": digest(TOKEN.encode()),
        }
        if operation:
            value.update(
                {
                    "operation_id": OPERATION,
                    "operation_state": "active",
                    "native_helpers": 0,
                    "background_downloads": 0,
                }
            )
        value.update(changes)
        return value

    def receive(self, document, operation=None, headers=None, listener=LISTENER, session=SESSION):
        payload = json.dumps(document).encode()
        if headers is None:
            headers = [("X-Ergopti-Native-Proof", self.proof(payload))]
        return RUNTIME.authenticated_receipt(
            session, headers, payload, CHALLENGE, listener, operation
        )

    def proof(self, payload):
        return sign(b"ERGOPTI_NATIVE_RESPONSE_V1\n" + CHALLENGE.encode() + b"\n" + payload)

    def test_a_signed_receipt_is_returned(self):
        document = self.document()
        self.assertEqual(self.receive(document), document)
        proof = self.proof(json.dumps(document).encode())
        headers = [("Content-Type", "x"), ("x-ergopti-NATIVE-proof", proof), ("Date", "y")]
        self.assertEqual(self.receive(document, headers=headers), document)

    def test_exactly_one_matching_proof_is_required(self):
        document = self.document()
        proof = self.proof(json.dumps(document).encode())
        name = "X-Ergopti-Native-Proof"
        for headers in (
            [],
            [("X-Other", proof)],
            [(name, proof), (name, proof)],
            [(name, "0" * 64)],
            [(name, sign(json.dumps(document).encode()))],
            [(name, proof.encode())],
            [(name, None)],
        ):
            with self.subTest(headers=headers):
                self.refuse("session", self.receive, document, headers=headers)

    def test_an_invalid_session_authenticates_nothing(self):
        # The receipt repeats the invalid port, so only the session check can refuse it.
        self.refuse(
            "session", self.receive, self.document(port="80"), session={**SESSION, "port": "80"}
        )

    def test_each_identity_field_is_checked(self):
        for changes in (
            {"version": 2},
            {"version": True},
            {"version": 1.0},
            {"capability": "OTHER"},
            {"pid": 322},
            {"extra": 1},
            {"source_commit": "a2" * 20},
            {"binary_sha256": "a2" * 32},
            {"asset_sha256": "a2" * 32},
            {"device": "1"},
            {"inode": "1"},
            {"port": "11435"},
            {"lease_id": digest(b"other")},
        ):
            with self.subTest(changes=changes):
                self.refuse("session", self.receive, self.document(**changes))

    def test_the_process_identifier_is_a_positive_31_bit_integer(self):
        for pid in (1, 2**31 - 1):
            listener = {**LISTENER, "pid": pid}
            self.assertEqual(self.receive(self.document(pid=pid), listener=listener)["pid"], pid)
        for pid in (0, -1, 2**31, True, 1.0):
            with self.subTest(pid=pid):
                self.refuse(
                    "session",
                    self.receive,
                    self.document(pid=pid),
                    listener={**LISTENER, "pid": pid},
                )

    def test_the_answering_socket_is_the_session_image(self):
        for name in ("pid", "device", "inode"):
            other = {**LISTENER, name: "1"}
            missing = {key: value for key, value in LISTENER.items() if key != name}
            for listener in (other, missing):
                with self.subTest(listener=listener):
                    self.refuse("session", self.receive, self.document(), listener=listener)

    def test_a_receipt_and_its_socket_cannot_agree_on_another_image(self):
        for name in ("device", "inode"):
            with self.subTest(name=name):
                self.refuse(
                    "session",
                    self.receive,
                    self.document(**{name: "1"}),
                    listener={**LISTENER, name: "1"},
                )

    def test_a_receipt_has_no_operation_unless_one_is_requested(self):
        payload = json.dumps(self.document()).encode()
        headers = [("X-Ergopti-Native-Proof", self.proof(payload))]
        self.assertEqual(
            RUNTIME.authenticated_receipt(SESSION, headers, payload, CHALLENGE, LISTENER),
            self.document(),
        )

    def test_each_operation_state_is_returned(self):
        for changes in (
            {},
            {"native_helpers": 1, "background_downloads": 2},
            {"operation_state": "unknown", "native_helpers": 1},
            {"operation_state": "retired"},
        ):
            with self.subTest(changes=changes):
                document = self.document(operation=True, **changes)
                self.assertEqual(self.receive(document, OPERATION), document)

    def test_each_operation_field_is_checked(self):
        for changes in (
            {"operation_id": "7d" * 16},
            {"operation_state": "finished"},
            {"native_helpers": -1},
            {"native_helpers": False},
            {"background_downloads": -1},
            {"background_downloads": 0.0},
            {"operation_state": "retired", "native_helpers": 1},
            {"operation_state": "retired", "background_downloads": 1},
        ):
            with self.subTest(changes=changes):
                self.refuse(
                    "session", self.receive, self.document(operation=True, **changes), OPERATION
                )

    def test_the_operation_fields_follow_the_request(self):
        self.refuse("session", self.receive, self.document(), OPERATION)
        self.refuse("session", self.receive, self.document(operation=True))


if __name__ == "__main__":
    unittest.main()

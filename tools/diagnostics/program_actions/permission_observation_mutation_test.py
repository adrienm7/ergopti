# tools/diagnostics/program_actions/permission_observation_mutation_test.py
"""Each decoder precondition refuses alone, with its fixed category."""

import json
import unittest
from unittest.mock import patch

from permission_observation import OPERATION, PermissionProtocol, PermissionQuery, valid_nonce
from run_signed_query_probe import Refused, SignedQuery
from test_permission_observation import packet, protocol


class Lookalike(dict):
    """A mapping that is not the closed JSON object type."""


class DecoderPreconditions(unittest.TestCase):
    def refuse(self, subject, reason, operation=OPERATION, nonce=19, identifier=None):
        with self.assertRaisesRegex(Refused, "^" + reason + "$"):
            subject.decode(operation, nonce, identifier)

    def test_nonce_domain_edges(self):
        for value in (1, 9007199254740991):
            self.assertIs(valid_nonce(value), True)
        for value in (0, -1, 9007199254740992, 1.0, True):
            self.assertIs(valid_nonce(value), False)

    def test_each_request_clause(self):
        self.refuse(protocol(), "invalid_request", operation="discover")
        value = dict(packet(), nonce=0)
        self.refuse(protocol(value), "invalid_request", nonce=0)
        self.refuse(protocol(), "invalid_request", identifier="x")

    def test_each_transport_clause(self):
        for attribute, broken in (
            ("held", False),
            ("receipt", False),
            ("status", 1),
            ("pending", True),
            ("buffer", bytearray(b"x")),
            ("payload", None),
        ):
            with self.subTest(attribute=attribute):
                subject = protocol()
                setattr(subject, attribute, broken)
                self.refuse(subject, "query_refused")

    def test_undecodable_reply(self):
        self.refuse(protocol(raw=b"{"), "invalid_reply")
        self.refuse(protocol(raw=b"\xff"), "invalid_reply")

    def test_reply_type_and_observation_clauses(self):
        subject = protocol()
        for reply in (
            Lookalike(packet()),
            dict(packet(), observation="other"),
            dict(packet(), version=True),
            dict(packet(), nonce=19.0),
            dict(packet(), osstatus=2147483648),
            dict(packet(), osstatus=-2147483649),
        ):
            with self.subTest(reply=reply), patch.object(json, "loads", return_value=reply):
                self.refuse(subject, "invalid_reply")


class QueryGate(unittest.TestCase):
    def test_protocol_type_and_delegation(self):
        query = PermissionQuery("helper", None, None)
        self.assertIs(type(query._make_protocol()), PermissionProtocol)
        with patch.object(SignedQuery, "query", return_value="sentinel") as parent:
            self.assertEqual(query.query(OPERATION, 3), "sentinel")
            parent.assert_called_once_with(OPERATION, 3, cancel_held=False)
            parent.reset_mock()
            self.assertEqual(query.observe(4), "sentinel")
            parent.assert_called_once_with(OPERATION, 4, cancel_held=False)
            parent.reset_mock()
            self.assertEqual(query.observe(4, cancel_held=True), "sentinel")
            parent.assert_called_once_with(OPERATION, 4, cancel_held=True)

    def test_refused_request_never_reaches_custody(self):
        query = PermissionQuery("helper", None, None)
        with patch.object(SignedQuery, "query") as parent:
            for arguments in (("discover", 1), (OPERATION, 0), (OPERATION, 1, "x")):
                with self.subTest(arguments=arguments):
                    with self.assertRaisesRegex(Refused, "^invalid_request$"):
                        query.query(*arguments)
        parent.assert_not_called()


if __name__ == "__main__":
    unittest.main(verbosity=2)

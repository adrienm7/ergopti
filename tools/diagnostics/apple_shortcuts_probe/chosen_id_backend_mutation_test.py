# tools/diagnostics/apple_shortcuts_probe/chosen_id_backend_mutation_test.py
"""Closed reply, choice and admission controls on a modeled query; nothing native runs."""

import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import chosen_id_backend as subject
from test_chosen_id_backend import ID1, ID2, Model

TOOL = "/usr/bin/shortcuts"
SCRIPT_TOOL = "/usr/bin/osascript"


class Lookalike(dict):
    """A mapping that is not the closed JSON object type."""


def observed(rows, operation="discover", nonce=1, **changes):
    value = {
        "version": 1,
        "nonce": nonce,
        "operation": operation,
        "status": "observed",
        "rows": rows,
        "truncated": False,
    }
    value.update(changes)
    return value


def row(**changes):
    return dict({"id": ID1, "name": "n", "accepts_input": False}, **changes)


class Refusals(unittest.TestCase):
    def refused(self, reason, call, *args):
        with self.assertRaises(subject.Refused) as raised:
            call(*args)
        self.assertEqual(str(raised.exception), reason)


class Replies(Refusals):
    def setUp(self):
        self.backend = Model()

    def answer(self, value):
        raw = value if isinstance(value, bytes) else json.dumps(value).encode()
        self.backend.capture = lambda arguments: raw
        self.backend.nonce = 0

    def query(self, value, operation="discover", identifier=None):
        self.answer(value)
        return self.backend.query(operation, identifier)

    def invalid(self, value, reason="invalid_reply", **options):
        with self.subTest(value=str(value)[:120]):
            self.refused(reason, lambda: self.query(value, **options))

    def test_argument_vector_and_tool_identity(self):
        paths = []
        self.backend.identity = lambda path=TOOL: paths.append(path)
        self.backend.query("discover")
        source = str(self.backend.query_source)
        self.assertEqual(
            self.backend.calls[-1],
            [SCRIPT_TOOL, "-l", "JavaScript", source, "discover", "1"],
        )
        self.assertEqual(paths, [SCRIPT_TOOL])

    def test_query_source_may_not_change_during_the_call(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "query.js"
            source.write_bytes(b"before")
            self.backend.query_source = source
            raw = json.dumps(observed([])).encode()
            self.backend.capture = lambda arguments: source.write_bytes(b"after") and raw
            self.refused("source_changed", self.backend.query, "discover")

    def test_reply_bounds_and_encoding(self):
        raw = json.dumps(observed([])).encode()
        self.assertEqual(self.query(raw + b" " * (65536 - len(raw)))["rows"], [])
        for value in (raw + b" " * (65537 - len(raw)), b""):
            self.invalid(value)
        for value in (b"{", b"\xff"):
            self.invalid(value)
        self.invalid(b'{"version":1,' + raw[1:])

    def test_envelope_clauses(self):
        good = observed([])
        self.answer(good)
        for value in (
            Lookalike(good),
            dict(good, version=2),
            dict(good, version=1.0),
            dict(good, nonce=2),
            dict(good, nonce=1.0),
            dict(good, operation="other"),
        ):
            self.backend.nonce = 0
            with self.subTest(value=value), patch.object(json, "loads", return_value=value):
                self.refused("invalid_reply", self.backend.query, "discover")

    def test_native_refusal_reasons_are_closed(self):
        base = {"version": 1, "nonce": 1, "operation": "discover", "status": "refused"}
        for reason in (
            "native_refused",
            "automation_permission_refused",
            "catalogue_limit",
            "missing",
        ):
            self.invalid(dict(base, reason=reason), reason=reason)
        self.invalid(dict(base, reason="other"))
        self.invalid(dict(base, reason="missing", extra=1))

    def test_observed_clauses(self):
        self.invalid(observed([], extra=1))
        self.invalid(observed([], status="other"))
        self.invalid(observed({}))
        self.invalid(observed([], truncated=0))
        rows = [row(id=f"{index:08d}-1111-1111-1111-111111111111") for index in range(65)]
        self.assertEqual(len(self.query(observed(rows[:64]))["rows"]), 64)
        self.invalid(observed(rows))

    def test_row_clauses(self):
        self.assertTrue(self.query(observed([row(name="é" * 2048)])))
        for bad in (
            list(row()),
            row(extra=1),
            row(id=1),
            row(id="x" + ID1),
            row(name=1),
            row(name="a\0b"),
            row(name="é" * 2048 + "a"),
            row(accepts_input=0),
        ):
            self.invalid(observed([bad]))
        self.answer(observed([row()]))
        with patch.object(json, "loads", return_value=observed([Lookalike(row())])):
            self.refused("invalid_reply", self.backend.query, "discover")

    def test_revalidation_needs_exactly_the_requested_row(self):
        options = {"operation": "revalidate", "identifier": ID1}
        reply = lambda rows, **changes: observed(rows, "revalidate", **changes)
        self.assertEqual(self.query(reply([row()]), **options)["rows"], [row()])
        for value in (
            reply([]),
            reply([row(), row(id=ID2)]),
            reply([row(id=ID2)]),
            reply([row()], truncated=True),
        ):
            self.invalid(value, reason="stale_discovery", **options)


class Choices(Refusals):
    def setUp(self):
        self.backend = Model()

    def key(self, index=0):
        return self.backend.discover()["choices"][index]["key"]

    def test_discovery_record(self):
        self.backend.discover()
        result = self.backend.discover()
        label = self.backend.rows[0]["name"]
        self.assertEqual(
            result,
            {
                "choices": [
                    {"key": "2:1", "label": label, "provider": "apple_shortcuts"},
                    {"key": "2:2", "label": label, "provider": "apple_shortcuts"},
                ],
                "truncated": False,
            },
        )
        self.assertEqual(self.backend.calls[0], [TOOL, "run", "--help"])

    def test_discovery_refusals(self):
        self.backend.pending.append(object())
        self.refused("cleanup_pending", self.backend.discover)
        self.assertEqual(self.backend.calls, [])
        self.backend.pending.clear()
        with patch.object(self.backend, "capture", return_value=b"usage"):
            self.refused("cli_contract_refused", self.backend.discover)
        answers = iter(["CLI1", None, "CLI2"])
        self.backend.identity = lambda path=TOOL: next(answers)
        self.refused("identity_refused", self.backend.discover)
        self.assertEqual(self.backend.choices, {})

    def test_resolve_refuses_arguments_and_unknown_keys(self):
        key = self.key()
        self.refused("unsupported_input", self.backend.resolve, key, ("x",))
        self.refused("stale_discovery", self.backend.resolve, "9:9")

    def test_replaced_tool_is_refused_by_name_before_the_query(self):
        key = self.key()
        self.backend.token = "CLI2"
        self.refused("identity_refused", self.backend.resolve, key)

    def during_query(self, act):
        original = self.backend.query

        def query(*args):
            value = original(*args)
            act()
            return value

        self.backend.query = query

    def test_resolve_rechecks_after_the_query(self):
        for reason, act in (
            ("identity_refused", lambda: setattr(self.backend, "token", "CLI2")),
            ("stale_discovery", lambda: setattr(self.backend, "generation", 99)),
            ("stale_discovery", lambda: self.backend.choices.clear()),
        ):
            with self.subTest(reason=reason):
                self.backend = Model()
                key = self.key()
                self.during_query(act)
                self.refused(reason, self.backend.resolve, key)

    def invoke_after_resolve(self, reason, act):
        """Change state inside the second admission check, between resolve and launch."""
        self.backend = Model()
        key = self.key()
        answers = []

        def admitted():
            if answers:
                act(key)
            answers.append(True)
            return True

        self.refused(reason, self.backend.invoke, key, admitted)
        self.assertEqual(self.backend.calls[-1][0], SCRIPT_TOOL)

    def test_invoke_rechecks_state_before_launch(self):
        self.invoke_after_resolve(
            "admission_refused", lambda key: setattr(self.backend, "generation", 99)
        )
        self.invoke_after_resolve(
            "identity_refused", lambda key: setattr(self.backend, "token", "CLI2")
        )
        self.invoke_after_resolve("identity_refused", lambda key: self.backend.choices.pop(key))

    def test_invoke_admission_must_be_an_exact_true_callable(self):
        key = self.key()
        for admitted in (True, lambda: 1, lambda: False):
            self.refused("admission_refused", self.backend.invoke, key, admitted)

    def test_invoke_record_and_expected_output_type(self):
        key = self.key()
        self.assertEqual(
            self.backend.invoke(key, lambda: True),
            {
                "cli_completed": True,
                "local_retired": True,
                "automation_retired": False,
                "fixture_output_verified": False,
                "reason": "service_retirement_unqualified",
            },
        )
        self.refused(
            "fixture_output_refused",
            self.backend.invoke,
            key,
            lambda: True,
            bytearray(self.backend.output),
        )

    def test_inventory_separates_installed_from_available(self):
        def identity(path):
            if path == "/usr/bin/automator":
                raise OSError()
            if path == "/usr/bin/open":
                raise subject.Refused("identity_refused")
            self.assertIn(path, (TOOL, SCRIPT_TOOL))

        self.backend.identity = identity
        unqualified = "service_retirement_unqualified"
        self.assertEqual(
            [tuple(entry.values()) for entry in self.backend.inventory()],
            [
                ("apple_shortcuts", True, False, unqualified),
                ("applescript_jxa", True, False, unqualified),
                ("automator", False, False, "tool_unavailable"),
                ("launchservices", False, False, "tool_unavailable"),
            ],
        )
        self.backend.identity = lambda path: None
        self.assertEqual(
            [entry["reason"] for entry in self.backend.inventory()[:3]], [unqualified] * 3
        )
        self.assertEqual(self.backend.inventory()[3]["reason"], "application_identity_unqualified")
        self.assertEqual(
            list(self.backend.inventory()[0]), ["id", "installed", "available", "reason"]
        )


if __name__ == "__main__":
    unittest.main()

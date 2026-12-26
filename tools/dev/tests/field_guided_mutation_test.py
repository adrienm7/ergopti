#!/usr/bin/env python3
# tools/dev/tests/field_guided_mutation_test.py
"""Mutation-killing tests for field-guided.py with a fake clock and fake probes."""

from __future__ import annotations

import contextlib
import copy
import gc
import io
import os
import re
import sqlite3
import subprocess
import tempfile
import unittest
import warnings
from pathlib import Path
from unittest import mock

from script_loading_mutation_test import DEV, load_script

SCRIPT = DEV / "field-report/field-guided.py"
MODULE = load_script(SCRIPT, "field_guided_m")

PROBE = {"id": "p", "kind": "log_count", "pattern": "x"}
STEP = {
    "id": "s1",
    "mode": "observe",
    "proves": "It works.",
    "probes": [PROBE],
    "gesture": "Do it",
    "gesture_seconds": 10,
}
SPEC_OK = {"schema": 1, "poll_seconds": 1, "steps": [STEP]}


class ValidateTests(unittest.TestCase):
    def refusal(self, spec):
        with self.assertRaises(ValueError) as caught:
            MODULE.validate(spec)
        return str(caught.exception)

    def step(self, **changes):
        step = copy.deepcopy(STEP)
        for key, value in changes.items():
            if value is None:
                del step[key]
            else:
                step[key] = value
        return {"schema": 1, "poll_seconds": 1, "steps": [step]}

    def test_accepted(self) -> None:
        MODULE.validate(SPEC_OK)
        MODULE.validate(self.step(mode="attest", probes=None))
        MODULE.validate(self.step(mode="probe", gesture=None, gesture_seconds=None))
        MODULE.validate(self.step(steady=[dict(PROBE, id="q")]))

    def test_the_envelope(self) -> None:
        head = "schema 1 with a nonempty steps list is required"
        for spec in (
            {"schema": 2, "steps": [STEP], "poll_seconds": 1},
            {"schema": 1, "steps": "x", "poll_seconds": 1},
            {"schema": 1, "steps": [], "poll_seconds": 1},
        ):
            self.assertEqual(self.refusal(spec), head)
        for poll in ("1", 0, 1.5, None):
            self.assertEqual(
                self.refusal(dict(SPEC_OK, poll_seconds=poll)),
                "poll_seconds must be a positive integer",
            )

    def test_step_identity_mode_and_proof(self) -> None:
        for sid in (None, 3, "A", "1a", "a-b"):
            spec = self.step(id=sid)
            self.assertEqual(self.refusal(spec), f"invalid or duplicate step id {sid!r}")
        twice = dict(SPEC_OK, steps=[STEP, STEP])
        self.assertEqual(self.refusal(twice), "invalid or duplicate step id 's1'")
        self.assertEqual(self.refusal(self.step(mode="x")), "s1: unknown mode")
        for proves in (None, 3, "no dot"):
            self.assertEqual(
                self.refusal(self.step(proves=proves)),
                "s1: needs one sentence of what its pass proves",
            )
        for mode in ("probe", "observe"):
            self.assertEqual(
                self.refusal(self.step(mode=mode, probes=None)),
                f"s1: a {mode} step reads at least one probe",
            )

    def test_gesture(self) -> None:
        for mode in ("observe", "attest"):
            for gesture in (None, 3, "  "):
                self.assertEqual(
                    self.refusal(self.step(mode=mode, gesture=gesture)), "s1: says no gesture"
                )
            for seconds in (None, "10", 9):
                self.assertEqual(
                    self.refusal(self.step(mode=mode, gesture_seconds=seconds)),
                    "s1: needs gesture_seconds of at least 10",
                )

    def test_steady_probes_are_validated(self) -> None:
        self.assertEqual(
            self.refusal(self.step(steady=[{"id": "q", "kind": "no"}])),
            "s1: q has an unknown probe kind",
        )

    def test_probes(self) -> None:
        def why(probe):
            with self.assertRaises((ValueError, KeyError, re.error)) as caught:
                MODULE.validate_probe("s", probe)
            return str(caught.exception)

        for pid in (None, 2, "A"):
            self.assertEqual(why({"id": pid, "kind": "log_count"}), "s: a probe has no plain id")
        self.assertEqual(why({"id": "p"}), "s: p has an unknown probe kind")
        self.assertIn("unterminated", why({"id": "p", "kind": "log_count", "pattern": "("}))
        self.assertEqual(why({"id": "p", "kind": "log_count"}), "'pattern'")
        table = "s: p names a table or kind that is not a plain name"
        sql = {"id": "p", "kind": "sqlite_count", "table": "t", "row_kind": "k"}
        MODULE.validate_probe("s", sql)
        for bad in ({"table": "T"}, {"row_kind": "k k"}):
            self.assertEqual(why(dict(sql, **bad)), table)
        for key in ("table", "row_kind"):
            probe = dict(sql)
            del probe[key]
            self.assertEqual(why(probe), table)
        path = {"id": "p", "kind": "path_access", "glob": "g", "access": "read"}
        MODULE.validate_probe("s", path)
        MODULE.validate_probe("s", dict(path, access="write"))
        for bad in ({"access": "exec"}, {"glob": 3}):
            self.assertEqual(why(dict(path, **bad)), "s: p needs a glob and read or write access")
        command = {"id": "p", "kind": "command_exit", "argv": ["a"]}
        MODULE.validate_probe("s", command)
        for argv in ("a", [], ["a", 1], None):
            self.assertEqual(why(dict(command, argv=argv)), "s: p needs an argv list")
        self.assertEqual(why(dict(command, pattern="x")), "s: p carries a pattern it does not read")
        for expect in ("nonzero", "zero"):
            MODULE.validate_probe("s", dict(command, expect=expect))
        self.assertEqual(why(dict(command, expect="one")), "s: p expects nonzero or zero")


class ProbeTests(unittest.TestCase):
    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.dir = Path(temporary.name)

    def test_log_count_counts_matching_lines(self) -> None:
        day = self.dir / "day.log"
        day.write_bytes(b"xx\nno\nx\xff\n")
        probe = {"id": "p", "kind": "log_count", "pattern": "x"}
        self.assertEqual(MODULE.read_probe(probe, {"log": str(day)}), (2, None))
        for sources in ({}, {"log": None}, {"log": str(self.dir)}):
            self.assertEqual(MODULE.read_probe(probe, sources), (None, "no_day_log"))

    def test_sqlite_count(self) -> None:
        folder = self.dir / "a ?#"
        folder.mkdir()
        database = folder / "m.sqlite"
        with contextlib.closing(sqlite3.connect(database)) as connection:
            connection.execute("CREATE TABLE t (kind TEXT)")
            connection.executemany("INSERT INTO t VALUES (?)", [("k",), ("k",), ("j",)])
            connection.commit()
        probe = {"id": "p", "kind": "sqlite_count", "table": "t", "row_kind": "k"}
        sources = {"metrics": str(database)}
        self.assertEqual(MODULE.read_probe(probe, sources), (2, None))
        self.assertEqual(
            MODULE.read_probe(dict(probe, table="absent"), sources), (None, "metrics_unreadable")
        )
        for bad in ({}, {"metrics": str(self.dir)}):
            self.assertEqual(MODULE.read_probe(probe, bad), (None, "no_metrics_database"))
        # Immutable: no lock file, and an exclusive writer does not block it.
        writer = sqlite3.connect(database, isolation_level=None)
        writer.execute("BEGIN EXCLUSIVE")
        try:
            self.assertEqual(MODULE.read_probe(probe, sources), (2, None))
        finally:
            writer.close()

    def test_path_access_counts_what_the_mode_allows(self) -> None:
        (self.dir / "one").write_text("")
        (self.dir / "two").write_text("")
        seen = []

        def access(path, mode):
            seen.append((Path(path).name, mode))
            return mode == os.R_OK or path.endswith("two")

        probe = {"id": "p", "kind": "path_access", "glob": str(self.dir / "*"), "access": "write"}
        with mock.patch.object(MODULE.os, "access", access):
            self.assertEqual(MODULE.read_probe(probe, {}), (1, None))
            self.assertEqual(MODULE.read_probe(dict(probe, access="read"), {}), (2, None))
        self.assertEqual(
            seen,
            [("one", os.W_OK), ("two", os.W_OK), ("one", os.R_OK), ("two", os.R_OK)],
        )

    def test_command_exit(self) -> None:
        probe = {"id": "p", "kind": "command_exit", "argv": ["a", "b"]}
        with mock.patch.object(
            MODULE.subprocess, "run", return_value=subprocess.CompletedProcess([], 7)
        ) as run:
            self.assertEqual(MODULE.read_probe(probe, {}), (7, None))
        run.assert_called_once_with(
            ["a", "b"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=10,
            check=False,
        )
        for error, code in (
            (FileNotFoundError(), "command_missing"),
            (subprocess.TimeoutExpired("a", 1), "command_timeout"),
        ):
            with mock.patch.object(MODULE.subprocess, "run", side_effect=error):
                self.assertEqual(MODULE.read_probe(probe, {}), (None, code))

    def test_the_database_connection_is_closed(self) -> None:
        database = self.dir / "m.sqlite"
        with contextlib.closing(sqlite3.connect(database)) as connection:
            connection.execute("CREATE TABLE t (kind TEXT)")
        probe = {"id": "p", "kind": "sqlite_count", "table": "t", "row_kind": "k"}
        with warnings.catch_warnings(record=True) as caught:
            warnings.simplefilter("always")
            MODULE.read_probe(probe, {"metrics": str(database)})
            gc.collect()
        self.assertEqual([str(w.message) for w in caught], [])

    def test_every_line_is_flushed(self) -> None:
        stream = io.StringIO()
        flushed = []
        stream.flush = lambda: flushed.append(stream.getvalue())
        with contextlib.redirect_stdout(stream):
            MODULE.log("x")
        self.assertEqual(flushed, ["[field-report] x\n"])

    def test_report_steps(self) -> None:
        self.assertEqual(
            MODULE.report_steps({"a": (3, None), "b": (None, "why")}, {"a": "pass"}),
            [
                {"id": "a", "state": "pass", "value": "3"},
                {"id": "b", "state": "info", "value": "why"},
            ],
        )


if __name__ == "__main__":
    unittest.main()

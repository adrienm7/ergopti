#!/usr/bin/env python3
# tools/diagnostics/macos/text-input/macos_tsm_refusal_report_mutation_test.py
"""Pin the annotation sentences and the command line of the TSM refusal owner."""

import contextlib
import io
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from macos_tsm_refusal_mutation_test import (
    DEADLINE,
    SOURCE,
    tsm,
)


class Annotation(unittest.TestCase):
    PREFIX = "::error::Native keyboard-source refusal: "

    def receipt(self, state, **extra):
        return {
            "state": state,
            "first_refusal": {"case": "testA"},
            "selection_timeline": None,
            "tis_session": "absent",
            "tis_record_count": None,
            **extra,
        }

    def test_no_refusal_annotates_nothing(self):
        self.assertIsNone(tsm.annotation({"state": "no_fixture_refusal"}))

    def test_stale_states_name_where_the_source_is_stale(self):
        stale = {
            "phase": "select.after",
            "offset_ms": 7,
            "wanted": "W",
            "current": "C",
            "system_layout": "L",
        }
        common = "In testA, select.after (+7ms) left W while the current source stayed C, "
        for state, tail in (
            (
                "system_current_layout_stale",
                "and the system's current layout (com.apple.HIToolbox) stayed L too: "
                "the selected list moved, the current layout did not.",
            ),
            (
                "process_current_source_stale",
                "while the system's current layout is L: only the test process's view is stale.",
            ),
            (
                "current_source_stale_unlocated",
                "and these records do not hold the system's current layout, "
                "so whether only this process is stale is not known.",
            ),
        ):
            self.assertEqual(
                tsm.annotation(self.receipt(state, stale_current=stale)),
                self.PREFIX + state + ". " + common + tail,
            )

    def test_unanswered_server_sentence(self):
        receipt = self.receipt(
            "tsm_uiserver_unanswered",
            unanswered_count=4,
            first_unanswered={"status": -1, "case": "testZ"},
        )
        self.assertEqual(
            tsm.annotation(receipt),
            self.PREFIX + "tsm_uiserver_unanswered. com.apple.tsm.uiserver (TextInputMenuAgent) "
            "did not answer (status -1, 4 messages, first in testZ) before the selection in testA "
            "was refused. An unanswered server alone does not refuse a selection and passing "
            "cohorts print it too, so this names the runner state, not a proven cause.",
        )

    def test_tis_session_adds_its_timeline_or_says_it_holds_none(self):
        base = (
            self.PREFIX + "fixture_refusal_unclassified. testA was refused without an "
            "unanswered com.apple.tsm.uiserver message."
        )
        receipt = self.receipt("fixture_refusal_unclassified")
        self.assertEqual(tsm.annotation(receipt), base)
        receipt.update(tis_session="read", tis_record_count=3)
        self.assertEqual(
            tsm.annotation(receipt), base + " The TIS session's 3 records hold none for testA."
        )
        receipt["selection_timeline"] = [
            {
                "phase": "p",
                "offset_ms": 1,
                "status": None,
                "target": None,
                "original": None,
                "current": "c",
            }
        ]
        self.assertEqual(tsm.annotation(receipt), base + " Selection timeline: p +1ms current=c")


class Main(unittest.TestCase):
    def run_main(self, transcript, folder, session=None):
        folder = Path(folder)
        (folder / "log").write_bytes(transcript.encode("utf-8") + b"\xff\n")
        (folder / "agents").write_bytes(b"phase=before x\n\xff\n")
        arguments = ["--log", str(folder / "log"), "--agents", str(folder / "agents")]
        arguments += ["--receipt", str(folder / "receipt.json")]
        if session is not None:
            arguments += ["--tis-session", str(session)]
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            code = tsm.main(arguments)
        return code, output.getvalue(), (folder / "receipt.json").read_bytes()

    def test_main_writes_a_sorted_receipt_and_prints_the_annotation(self):
        with tempfile.TemporaryDirectory() as folder, tempfile.TemporaryDirectory() as session:
            code, output, raw = self.run_main(DEADLINE, folder, session)
            self.assertEqual(code, 0)
            lines = output.splitlines()
            self.assertEqual(len(lines), 2)
            self.assertTrue(lines[0].startswith("::error::Native keyboard-source refusal: "))
            self.assertEqual(
                lines[1], "text-input refusal receipt: state=fixture_refusal_unclassified"
            )
            receipt = json.loads(raw)
            self.assertEqual(raw, (json.dumps(receipt, sort_keys=True) + "\n").encode())
            self.assertEqual(receipt["agent"], [{"phase": "before"}])
            self.assertEqual(receipt["tis_session"], "read")
            # The receipt is exclusive: a second run must not overwrite it.
            with self.assertRaises(FileExistsError):
                self.run_main(DEADLINE, folder)

    def test_main_prints_only_the_state_without_a_refusal(self):
        with tempfile.TemporaryDirectory() as folder:
            code, output, raw = self.run_main("passed", folder)
            self.assertEqual(
                (code, output), (0, "text-input refusal receipt: state=no_fixture_refusal\n")
            )
            self.assertEqual(json.loads(raw)["tis_session"], "absent")

    def test_script_runs_and_describes_itself(self):
        result = subprocess.run(
            [sys.executable, str(SOURCE), "--help"], capture_output=True, text=True, check=False
        )
        self.assertEqual(result.returncode, 0)
        self.assertIn(
            "Name the state behind a native keyboard-source refusal.",
            " ".join(result.stdout.split()),
        )

    def test_every_path_option_is_required(self):
        for missing in ("--log", "--agents", "--receipt"):
            arguments = []
            for name in ("--log", "--agents", "--receipt"):
                if name != missing:
                    arguments += [name, "x"]
            errors = io.StringIO()
            with contextlib.redirect_stderr(errors), self.assertRaises(SystemExit):
                tsm.main(arguments)
            self.assertIn("required: " + missing, errors.getvalue())


if __name__ == "__main__":
    unittest.main()

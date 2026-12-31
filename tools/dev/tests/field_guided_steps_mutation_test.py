#!/usr/bin/env python3
# tools/dev/tests/field_guided_steps_mutation_test.py
"""Mutation-killing tests for the steps and the entry of field-guided.py (fake clock)."""

from __future__ import annotations

import contextlib
import io
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from script_loading_mutation_test import DEV, load_script, run_script

SCRIPT = DEV / "field-report/field-guided.py"
MODULE = load_script(SCRIPT, "field_guided_m")

from field_guided_mutation_test import MODULE, SCRIPT, SPEC_OK, STEP  # noqa: E402


class Clock:
    """A monotonic clock that only answer_within advances."""

    def __init__(self):
        self.now = 100.0

    def __call__(self):
        return self.now


class AnswerTests(unittest.TestCase):
    def test_no_terminal_waits_the_bound(self) -> None:
        with (
            mock.patch.object(MODULE.sys, "stdin", io.StringIO("y\n")),
            mock.patch.object(MODULE.time, "sleep") as sleep,
        ):
            self.assertIsNone(MODULE.answer_within(4))
        sleep.assert_called_once_with(4)

    def tty(self, text, ready=True):
        stream = io.StringIO(text)
        stream.isatty = lambda: True
        with (
            mock.patch.object(MODULE.sys, "stdin", stream),
            mock.patch.object(
                MODULE.select, "select", return_value=([stream] if ready else [], [], [])
            ) as selected,
        ):
            answer = MODULE.answer_within(3)
        selected.assert_called_once_with([stream], [], [], 3)
        return answer

    def test_the_first_letter_of_a_typed_line(self) -> None:
        self.assertEqual(self.tty("  Yes \nmore\n"), "y")
        self.assertIsNone(self.tty("\n"))
        self.assertIsNone(self.tty("y\n", ready=False))


class StepTests(unittest.TestCase):
    def test_probe_step(self) -> None:
        step = {
            "probes": [
                {"id": "a"},
                {"id": "b", "expect": "zero"},
                {"id": "c", "expect": "zero"},
                {"id": "d"},
                {"id": "e"},
            ]
        }
        readings = {
            "a": (2, None),
            "b": (0, None),
            "c": (5, None),
            "d": (0, None),
            "e": (None, "er"),
        }
        with mock.patch.object(MODULE, "read_probe", lambda probe, _: readings[probe["id"]]):
            verdict, codes, steps = MODULE.run_probe_step(step, {})
        self.assertEqual((verdict, codes), ("fail", ["c_5", "d_0", "e_er"]))
        self.assertEqual([s["state"] for s in steps], ["pass", "pass", "fail", "fail", "fail"])
        with mock.patch.object(MODULE, "read_probe", lambda *_: (1, None)):
            verdict, codes, _ = MODULE.run_probe_step({"probes": [{"id": "a"}]}, {})
        self.assertEqual((verdict, codes), ("pass", ["probes_met"]))

    def test_announce(self) -> None:
        for mode, hint in (
            ("attest", "     Then type y (it worked), n (it did not) or s (skip), and Enter."),
            ("observe", "     The report sees it by itself; type s and Enter to skip it."),
        ):
            with contextlib.redirect_stdout(io.StringIO()) as out:
                MODULE.announce({"id": "i", "mode": mode, "gesture": "G"}, 5)
            self.assertEqual(
                out.getvalue(),
                f"\a[field-report]   👉 GUIDED i (up to 5 s): G\n[field-report] {hint}\n",
            )

    def guided(self, step, keys, readings, poll=3, bound=10):
        """Runs a guided step; readings maps id → values per read, the last repeating."""
        clock, waits, reads = Clock(), [], {pid: list(v) for pid, v in readings.items()}

        def answer(seconds):
            waits.append(seconds)
            self.assertLess(len(waits), 20, "the step never ended")
            clock.now += seconds
            return keys.pop(0) if keys else None

        def read(probe, _sources):
            values = reads[probe["id"]]
            value = values.pop(0) if len(values) > 1 else values[0]
            return (None, value) if isinstance(value, str) else (value, None)

        with (
            mock.patch.object(MODULE.time, "monotonic", clock),
            mock.patch.object(MODULE, "answer_within", answer),
            mock.patch.object(MODULE, "read_probe", read),
            contextlib.redirect_stdout(io.StringIO()) as out,
        ):
            result = MODULE.run_guided_step(step, {}, poll, bound)
        return result, waits, out.getvalue()

    def step(self, mode, steady=()):
        return {
            "id": "i",
            "mode": mode,
            "gesture": "G",
            "probes": [{"id": "p"}],
            "steady": [{"id": q} for q in steady],
        }

    def test_a_gesture_names_folders_by_id(self) -> None:
        folder = MODULE.rel("tools.test")
        self.assertEqual(
            MODULE.spelled("Run {tools.test}/a and {tools.test}/b, {tools.test}."),
            f"Run {folder}/a and {folder}/b, {{tools.test}}.",
        )
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            MODULE.announce({"id": "i", "mode": "attest", "gesture": "{tools.test}/a"}, 5)
        self.assertIn(f": {folder}/a\n", out.getvalue())

    def test_skip_reads_every_probe(self) -> None:
        for mode in ("observe", "attest"):
            (verdict, codes, steps), waits, _ = self.guided(
                self.step(mode, ["q"]), ["s"], {"p": [1], "q": [2]}
            )
            self.assertEqual((verdict, codes), ("skip", ["skipped_by_person"]))
            self.assertEqual(
                steps,
                [
                    {"id": "p", "state": "info", "value": "1"},
                    {"id": "q", "state": "info", "value": "2"},
                ],
            )
            self.assertEqual(waits, [3])

    def test_attest(self) -> None:
        for key, verdict in (("y", "pass"), ("n", "fail")):
            (result, codes, steps), _, out = self.guided(
                self.step("attest", ["q"]), [None, "x", key], {"p": [4], "q": [1]}
            )
            self.assertEqual((result, codes), (verdict, [f"attested_{verdict}"]))
            self.assertEqual(steps, [{"id": "p", "state": "info", "value": "4"}])
            self.assertEqual(out.count("Answer y, n or s."), 1)
        (result, codes, _), waits, out = self.guided(self.step("attest"), [], {"p": [0]})
        self.assertEqual((result, codes), ("needs_person", ["no_answer_10s"]))
        self.assertEqual(waits, [3, 3, 3, 1])
        self.assertNotIn("Answer y", out)
        (_, _, _), waits, _ = self.guided(self.step("attest"), [], {"p": [0]}, poll=20, bound=10)
        self.assertEqual(waits, [10])

    def test_observe_passes_when_every_probe_rose(self) -> None:
        step = self.step("observe", ["q"])
        step["probes"] = [{"id": "p"}, {"id": "r"}]
        (verdict, codes, steps), waits, _ = self.guided(
            step, [], {"p": [1, 2], "r": [0, 0, 1], "q": [5]}
        )
        self.assertEqual((verdict, codes), ("pass", ["gesture_observed"]))
        self.assertEqual([s["state"] for s in steps], ["pass", "pass", "pass"])
        self.assertEqual(len(waits), 2)

    def test_observe_fails_when_a_steady_probe_rose(self) -> None:
        (verdict, codes, steps), _, _ = self.guided(
            self.step("observe", ["q", "t"]), [], {"p": [0, 1], "q": [0, 1], "t": [0]}
        )
        self.assertEqual((verdict, codes), ("fail", ["gesture_observed", "rose_q"]))
        self.assertEqual([s["state"] for s in steps], ["pass", "fail", "pass"])

    def test_an_unreadable_baseline_counts_from_zero(self) -> None:
        (verdict, _, _), _, _ = self.guided(self.step("observe"), [], {"p": ["gone", 1]})
        self.assertEqual(verdict, "pass")
        (verdict, codes, steps), _, _ = self.guided(self.step("observe"), [], {"p": ["gone", 0]})
        self.assertEqual((verdict, codes), ("needs_person", ["gesture_not_observed_10s"]))
        self.assertEqual(steps, [{"id": "p", "state": "info", "value": "0"}])

    def test_a_probe_unreadable_at_the_deadline_fails_by_name(self) -> None:
        (verdict, codes, steps), _, _ = self.guided(self.step("observe"), [], {"p": ["gone"]})
        self.assertEqual((verdict, codes), ("fail", ["p_gone"]))
        self.assertEqual(steps, [{"id": "p", "state": "info", "value": "gone"}])

    def test_typing_during_an_observed_step_is_explained(self) -> None:
        (_, _, _), _, out = self.guided(self.step("observe"), ["y"], {"p": [0, 0, 0, 1]})
        self.assertEqual(
            out.splitlines()[2:],
            [
                "[field-report]      Nothing to type here: this step sees the gesture by itself;"
                " s skips it."
            ],
        )

    def test_the_gesture_is_announced_and_a_wrong_key_is_explained(self) -> None:
        (_, _, _), _, out = self.guided(self.step("attest"), ["x", "y"], {"p": [0]})
        self.assertEqual(
            out,
            "\a[field-report]   👉 GUIDED i (up to 10 s): G\n"
            "[field-report]      Then type y (it worked), n (it did not) or s (skip), and Enter.\n"
            "[field-report]      Answer y, n or s.\n",
        )

    def test_the_last_wait_is_what_is_left_of_the_bound(self) -> None:
        (_, _, _), waits, _ = self.guided(self.step("attest"), [], {"p": [0]}, bound=0.5)
        self.assertEqual(waits, [0.5])


class MainTests(unittest.TestCase):
    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.dir = Path(temporary.name)

    def run_main(self, spec, environment=None, extra=()):
        steps = self.dir / "steps.json"
        steps.write_text(json.dumps(spec), encoding="utf-8")
        out, err = io.StringIO(), io.StringIO()
        with (
            mock.patch.dict(os.environ, environment or {}, clear=True),
            contextlib.redirect_stdout(out),
            contextlib.redirect_stderr(err),
        ):
            status = MODULE.main(["--steps", str(steps), "--out", str(self.dir), *extra])
        return status, out.getvalue(), err.getvalue()

    def test_an_invalid_declaration(self) -> None:
        status, _, err = self.run_main({"schema": 2})
        self.assertEqual(status, 2)
        self.assertEqual(
            err,
            f"[field-report] ERROR: {self.dir / 'steps.json'}: "
            "schema 1 with a nonempty steps list is required\n",
        )
        self.assertFalse((self.dir / "field_guided").exists())

    def test_results_and_console(self) -> None:
        probe_step = {
            "id": "first",
            "mode": "probe",
            "proves": "x.",
            "probes": [{"id": "p", "kind": "log_count", "pattern": "é"}],
        }
        guided = dict(STEP, id="second")
        spec = {"schema": 1, "poll_seconds": 2, "steps": [probe_step, guided]}
        log = self.dir / "day.log"
        log.write_text("é\n", encoding="utf-8")
        calls = []

        def fake(step, sources, poll, bound):
            calls.append((step["id"], sources, poll, bound))
            return "skip", ["é", "b"], []

        (self.dir / "field_guided").mkdir()
        with (
            mock.patch.object(MODULE, "run_guided_step", fake),
            mock.patch.object(MODULE.time, "monotonic", side_effect=[1.0, 1.5, 2.0, 4.0]),
        ):
            status, out, _ = self.run_main(spec, extra=["--log", str(log), "--metrics", "m"])
        self.assertEqual(status, 0)
        sources = {"log": str(log), "metrics": "m"}
        self.assertEqual(calls, [("second", sources, 2, 10)])
        first = (self.dir / "field_guided/01_first.json").read_bytes()
        self.assertEqual(
            json.loads(first),
            {
                "schema": 1,
                "index": 1,
                "step": "first",
                "kind": "probe",
                "verdict": "pass",
                "codes": ["probes_met"],
                "elapsed_ms": 500,
                "report": {"check": "first", "steps": [{"id": "p", "state": "pass", "value": "1"}]},
            },
        )
        self.assertTrue(first.endswith(b"}\n"))
        second = (self.dir / "field_guided/02_second.json").read_text(encoding="utf-8")
        self.assertIn('"é"', second)
        document = json.loads(second)
        self.assertEqual(
            (document["index"], document["kind"], document["elapsed_ms"]), (2, "guided", 2000)
        )
        self.assertEqual(
            out,
            "[field-report] Stay at the computer: the guided steps print a gesture here (👉 GUIDED),"
            " each waits for it, and the\n"
            "[field-report] attested ones take y, n or s then Enter. Nothing done in time is recorded"
            " needs_person, never a pass.\n"
            "[field-report]   ✅ first: pass (probes_met)\n"
            "[field-report]   ⏭️ second: skip (é,b)\n",
        )

    def test_the_override_bounds_the_gesture_and_every_verdict_has_a_mark(self) -> None:
        steps = [dict(STEP, id=name) for name in ("a", "b", "c")]
        verdicts = iter(["fail", "needs_person", "other"])
        bounds = []

        def fake(step, sources, poll, bound):
            bounds.append(bound)
            return next(verdicts), ["c"], []

        with mock.patch.object(MODULE, "run_guided_step", fake):
            _, out, _ = self.run_main(
                dict(SPEC_OK, steps=steps), {"FIELD_GUIDED_SECONDS_OVERRIDE": "3"}
            )
        self.assertEqual(bounds, [3, 3, 3])
        self.assertEqual(
            out.splitlines()[2:],
            [
                "[field-report]   ❌ a: fail (c)",
                "[field-report]   🙋 b: needs_person (c)",
                "[field-report]   ⚠️ c: other (c)",
            ],
        )

    def test_help(self) -> None:
        out = io.StringIO()
        with contextlib.redirect_stdout(out), self.assertRaises(SystemExit):
            MODULE.main(["-h"])
        text = " ".join(out.getvalue().split())
        self.assertIn("Collector-side guided and probe steps. options:", text)
        self.assertIn(
            "--steps STEPS The declaration (JSON). --out OUT The report folder. --log", text
        )
        self.assertIn("--log LOG Today's day log (counted, never copied). --metrics", text)
        self.assertTrue(text.endswith("--metrics METRICS The Metrics SQLite database (read-only)."))

    def test_steps_and_out_are_required(self) -> None:
        for argv in (["--out", "x"], ["--steps", "x"]):
            with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit) as caught:
                MODULE.main(argv)
            self.assertEqual(caught.exception.code, 2)

    def test_run_as_a_script(self) -> None:
        self.assertEqual(run_script(SCRIPT)[0], 2)

    def test_the_script_passes_every_argument(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            steps = Path(temporary) / "s.json"
            steps.write_text('{"schema": 2}')
            _, _, err = run_script(SCRIPT, "--steps", str(steps), "--out", temporary)
        self.assertIn("schema 1 with a nonempty steps list is required", err)


if __name__ == "__main__":
    unittest.main()

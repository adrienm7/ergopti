#!/usr/bin/env python3
# tools/dev/tests/field_todo_summary_mutation_test.py
"""Evidence reading and verdicts of field-todo-summary.py, on synthetic results."""

from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from script_loading_mutation_test import DEV, PRODUCTS, ROOT, imports_alone, load_script

SCRIPT = DEV / "field-report/field-todo-summary.py"
MODULE = load_script(SCRIPT, "field_todo_summary_m")

ORDER = ["fail", "timeout", "needs_person", "needs_typing", "not_run", "skip", "pass"]


class DeclarationTests(unittest.TestCase):
    def test_it_finds_its_own_imports(self) -> None:
        self.assertEqual(imports_alone(SCRIPT), (0, ""))

    def test_its_own_paths_win_over_a_module_of_the_same_name(self) -> None:
        # With -P nothing of the script's folder comes first: a repo_paths
        # module the environment names must still lose to the generated one.
        code = (
            "import importlib.util, sys\n"
            "spec = importlib.util.spec_from_file_location('alone', sys.argv[1])\n"
            "spec.loader.exec_module(importlib.util.module_from_spec(spec))\n"
        )
        with tempfile.TemporaryDirectory() as decoy:
            Path(decoy, "repo_paths.py").write_text("raise SystemExit('decoy paths')\n")
            env = {k: v for k, v in os.environ.items() if not k.startswith("PYTHON")}
            env["PYTHONPATH"] = decoy
            result = subprocess.run(
                [sys.executable, "-P", "-B", "-c", code, str(SCRIPT)],
                capture_output=True,
                text=True,
                env=env,
            )
        self.assertEqual((result.returncode, result.stderr), (0, ""))

    def test_order_marks_and_root(self) -> None:
        self.assertEqual(MODULE.ORDER, ORDER)
        marks = ["❌", "⏱️", "🙋", "⌨️", "⏸️", "⏭️", "✅", "🚫"]
        self.assertEqual(MODULE.MARKS, dict(zip([*ORDER, "not_testable"], marks)))
        self.assertEqual(Path(MODULE.REPO_ROOT), ROOT)

    def test_every_target_names_existing_files(self) -> None:
        sections = {
            "macos": "To confirm on the Mac",
            "linux": "To confirm on Linux",
            "windows": "To confirm on the Windows PC",
        }
        self.assertEqual({k: v["section"] for k, v in MODULE.TARGETS.items()}, sections)
        for name, target in MODULE.TARGETS.items():
            for relative in [target["coverage"], target["doc"], *target["specs"]]:
                self.assertTrue((ROOT / relative).is_file(), relative)
                self.assertIn(name, relative)
            expected = ["field_run", "field_guided"] if name == "linux" else ["field_run"]
            self.assertEqual(target["results"], expected)

    def test_product_placeholders(self) -> None:
        name = PRODUCTS["app.display"]
        self.assertEqual(MODULE.PRODUCT_NAMES["app"], name)
        self.assertEqual(
            MODULE.fill_products({"a": ["{@app} x", 1, None], "{@app}": "{@ app}"}),
            {"a": [f"{name} x", 1, None], "{@app}": "{@ app}"},
        )
        with self.assertRaises(SystemExit) as caught:
            MODULE.fill_products("{@nope}")
        self.assertEqual(str(caught.exception), "unknown product placeholder {@nope}")

    def test_path_placeholders(self) -> None:
        folder = MODULE.rel("tools.test")
        self.assertEqual(
            MODULE.fill_products(["run {tools.test}/a.cjs, {tools.test}/b.cjs", "{tools.test}"]),
            [f"run {folder}/a.cjs, {folder}/b.cjs", "{tools.test}"],
        )
        with self.assertRaises(KeyError):
            MODULE.fill_products("{no.such.folder}/a.cjs")

    def test_specs_give_collector_steps_a_kind(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            one = Path(temporary) / "a.json"
            one.write_text('{"steps": [{"id": "a", "kind": "auto"}, {"id": "b", "mode": "probe"}]}')
            two = Path(temporary) / "b.json"
            two.write_text('{"steps": [{"id": "c", "mode": "attest"}]}')
            steps = MODULE.load_specs({"specs": [str(one), str(two)]})["steps"]
        self.assertEqual([s["kind"] for s in steps], ["auto", "probe", "guided"])


class EvidenceTests(unittest.TestCase):
    def test_leading_number(self) -> None:
        for value, number in (
            ("12.5 ms", 12.5),
            ("3", 3.0),
            (7, 7.0),
            ("cpu_ms:4.25x", 4.25),
            ("abc", None),
            (None, None),
            ("a b:1", None),
            (":1", None),
            (0, 0.0),
        ):
            self.assertEqual(MODULE.leading_number(value), number, value)

    def test_worst_follows_the_declared_order(self) -> None:
        for index, verdict in enumerate(ORDER):
            self.assertEqual(MODULE.worst(list(reversed(ORDER[index:]))), verdict)
        self.assertEqual(MODULE.worst([]), "pass")

    def test_results_and_collector_steps(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            (folder / "01_a.json").write_text('{"step": "a", "n": 1}')
            (folder / "02_a.json").write_text('{"step": "a", "n": 2}')
            (folder / "03_b.json").write_text("{")
            (folder / "04_c.json").write_text('{"step": 4}')
            (folder / "05_d.json").write_text('["step"]')
            (folder / "06_e.json").mkdir()
            (folder / "f.json").write_text('{"step": "f"}')
            self.assertEqual(MODULE.read_results(str(folder)), {"a": {"step": "a", "n": 2}})
            steps = folder / "steps.txt"
            steps.write_bytes(b"one exit=0  \ntwo\texit=12\nbad exit=x\nx three exit=1 y\n\xff\n")
            self.assertEqual(MODULE.read_collector_steps(str(steps)), {"one": 0, "two": 12})
        for absent in (None, "", "/nonexistent-results"):
            self.assertEqual(MODULE.read_results(absent), {})
            self.assertEqual(MODULE.read_collector_steps(absent), {})


class JudgeTests(unittest.TestCase):
    def judge(self, check, result=None, spec=None, collector=None, installed=False):
        results = {} if result is None else {"s": result}
        return MODULE.judge_check(
            dict({"step": "s"}, **check) if "collector" not in check else check,
            {} if spec is None else {"s": spec},
            results,
            collector or {},
            installed,
        )

    def test_collector_checks(self) -> None:
        check = {"collector": "c"}
        self.assertEqual(self.judge(check), ("not_run", "c:absent_from_steps"))
        self.assertEqual(self.judge(check, collector={"c": 0}), ("pass", "c:exit_0"))
        self.assertEqual(self.judge(check, collector={"c": 2}), ("fail", "c:exit_2"))

    def test_an_absent_step_says_why(self) -> None:
        self.assertEqual(self.judge({}), ("not_run", "s:undeclared_step"))
        self.assertEqual(self.judge({}, spec={"id": "s"}), ("not_run", "s:absent_from_run"))
        signed = {"signed_app": True}
        self.assertEqual(self.judge({}, spec=signed), ("not_run", "s:needs_installed_run"))
        self.assertEqual(
            self.judge({}, spec=signed, installed=True), ("not_run", "s:absent_from_run")
        )

    def test_the_step_verdict(self) -> None:
        self.assertEqual(self.judge({}, {}), ("fail", "s:fail"))
        self.assertEqual(self.judge({}, {"verdict": "pass"}), ("pass", "s:pass"))
        self.assertEqual(
            self.judge({}, {"verdict": "skip", "codes": [1, "b", "c", "d"]}),
            ("skip", "s:skip(1,b,c)"),
        )
        self.assertEqual(self.judge({}, {"verdict": "odd", "codes": None}), ("fail", "s:odd"))
        self.assertEqual(
            self.judge({"max": 1, "field": "f"}, {"verdict": "not_run"}), ("not_run", "s:not_run")
        )

    def test_a_field_against_its_bounds(self) -> None:
        def field(value, **bounds):
            result = {"verdict": "pass", "report": {"f": value}}
            return self.judge(dict(field="f", **bounds), result)

        self.assertEqual(field("5 ms", max=5, min=5), ("pass", "s:pass f=5 ms"))
        self.assertEqual(field("6", max=5), ("fail", "s:pass f=6>5"))
        self.assertEqual(field("4", min=5), ("fail", "s:pass f=4<5"))
        self.assertEqual(field("0"), ("pass", "s:pass f=0"))
        self.assertEqual(field("x"), ("fail", "s:pass f:missing"))
        self.assertEqual(
            self.judge({"field": "f"}, {"verdict": "pass", "report": "text"}),
            ("fail", "s:pass f:missing"),
        )
        self.assertEqual(
            self.judge({"field": "f"}, {"verdict": "fail", "report": {"f": 1}}),
            ("fail", "s:fail f=1"),
        )

    def test_report_steps(self) -> None:
        items = [
            {"id": "ok", "state": "pass", "value": "3"},
            {"id": "bad", "state": "fail"},
            {"id": "skipped", "state": "skip", "value": 0},
            {"id": "big", "state": "info", "value": "9"},
            {"id": "none", "state": "info"},
            "junk",
        ]
        result = {"verdict": "pass", "report": {"steps": items}}

        def report(*ids, **bounds):
            return self.judge(dict(report=list(ids), **bounds), result)

        self.assertEqual(report("ok"), ("pass", "s[ok=pass:3]"))
        self.assertEqual(report("bad", "ok"), ("fail", "s[bad=fail ok=pass:3]"))
        self.assertEqual(
            report("skipped", "ok", max=-1), ("fail", "s[skipped=skip:0 ok=pass:3>-1]")
        )
        self.assertEqual(report("skipped"), ("skip", "s[skipped=skip:0]"))
        self.assertEqual(report("gone"), ("fail", "s[gone=missing]"))
        self.assertEqual(report("big", max=8), ("fail", "s[big=info:9>8]"))
        self.assertEqual(report("big", min=10), ("fail", "s[big=info:9<10]"))
        self.assertEqual(report("big", max=9), ("pass", "s[big=info:9]"))
        self.assertEqual(report("none", max=9), ("fail", "s[none=infounreadable]"))
        self.assertEqual(report("none"), ("pass", "s[none=info]"))
        self.assertEqual(self.judge({"report": []}, result), ("pass", "s:pass"))
        self.assertEqual(
            self.judge({"report": ["a"]}, {"verdict": "pass", "report": {}}),
            ("fail", "s[a=missing]"),
        )

    def test_points(self) -> None:
        coverage = {
            "points": [
                {
                    "id": "p1",
                    "title": "T1",
                    "condition": "c",
                    "checks": [{"collector": "ok"}, {"collector": "ko"}],
                },
                {"id": "p2", "title": "T2", "checks": [], "not_testable": "why"},
                {"id": "p3", "title": "T3", "checks": [{"step": "s"}]},
            ]
        }
        spec = {"steps": [{"id": "s", "signed_app": True}]}
        self.assertEqual(
            MODULE.summarize(coverage, spec, {}, {"ok": 0, "ko": 1}, False),
            [
                {
                    "id": "p1",
                    "title": "T1",
                    "verdict": "fail",
                    "evidence": ["ok:exit_0", "ko:exit_1"],
                    "condition": "c",
                    "not_testable": None,
                },
                {
                    "id": "p2",
                    "title": "T2",
                    "verdict": "not_testable",
                    "evidence": [],
                    "condition": None,
                    "not_testable": "why",
                },
                {
                    "id": "p3",
                    "title": "T3",
                    "verdict": "not_run",
                    "evidence": ["s:needs_installed_run"],
                    "condition": None,
                    "not_testable": None,
                },
            ],
        )


if __name__ == "__main__":
    unittest.main()

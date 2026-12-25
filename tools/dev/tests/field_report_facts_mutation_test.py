#!/usr/bin/env python3
# tools/dev/tests/field_report_facts_mutation_test.py
"""Facts, instances and CPU windows of field-report-facts.py, on synthetic reports."""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

from script_loading_mutation_test import DEV, load_script

SCRIPT = DEV / "field-report/field-report-facts.py"
MODULE = load_script(SCRIPT, "field_report_facts_m")


def fact(kind, **fields):
    return (kind, {key: str(value) for key, value in fields.items()}, "src")


def instance(phase, t, role, pid, **more):
    return fact("instance", phase=phase, t=t, role=role, pid=pid, started=f"s{pid}", **more)


class ParseTests(unittest.TestCase):
    def test_constants(self) -> None:
        self.assertEqual(MODULE.SCHEMA, 1)
        self.assertEqual(
            (MODULE.ENV_JSON, MODULE.TIMELINE_TXT, MODULE.TIMELINE_JSON, MODULE.STEP_TIMES),
            ("env.json", "timeline.txt", "timeline.json", "step_times.tsv"),
        )
        self.assertEqual(
            MODULE.FACT_TYPES,
            ("env", "instance", "sample", "remapper", "permission", "device", "layout", "cpu"),
        )
        self.assertEqual(MODULE.IDLE_STEPS, ("field_idle_cost", "idle_cost"))
        self.assertEqual(
            (MODULE.SLOWEST_SHOWN, MODULE.LINE_CHARS, MODULE.DRIVER_LINES_KEPT), (15, 200, 200)
        )

    def test_a_fact_line(self) -> None:
        self.assertEqual(
            MODULE.parse_fact("fact\tenv\t a = b=c \tnoequals\t=v\tk="),
            ("env", {"a": "b=c", "k": ""}),
        )
        self.assertEqual(MODULE.parse_fact("fact\tcpu"), ("cpu", {}))
        for line in ("fact\tother\ta=1", "fact env", " fact\tenv", "fact\t"):
            self.assertIsNone(MODULE.parse_fact(line), line)

    def test_only_step_outputs_are_read(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            for name in (
                "b.txt",
                "a.txt",
                "3_system/c.txt",
                "1_logs/d.txt",
                "field_run_attempt_2/e.txt",
            ):
                path = folder / name
                path.parent.mkdir(exist_ok=True)
                path.write_bytes(b"noise\n\xff\r\nfact\tenv\tn=" + path.stem.encode() + b"X\r\n")
            (folder / "f.log").write_text("fact\tenv\tn=f\n")
            self.assertEqual(
                MODULE.read_facts(folder),
                [("env", {"n": f"{s}X"}, s) for s in ("c", "a", "b")],
            )

    def test_number_and_instance_key(self) -> None:
        self.assertEqual(MODULE.number("2.5"), 2.5)
        self.assertEqual(MODULE.number(None, 7), 7)
        self.assertIsNone(MODULE.number("x"))
        self.assertEqual(MODULE.instance_key({"pid": "4", "started": "9"}), "4@9")
        self.assertEqual(MODULE.instance_key({}), "?@?")


class InstanceTests(unittest.TestCase):
    def test_nothing(self) -> None:
        self.assertEqual(
            MODULE.summarise_instances([fact("env", a=1)]),
            {
                "phases": {},
                "samples": 0,
                "max_drivers": 0,
                "max_drivers_at": {"phase": None, "t": None},
                "overlapping_drivers": [],
                "drivers_seen": [],
                "driver_origins": [],
                "driver_restarts": 0,
            },
        )

    def test_one_driver_with_its_engine(self) -> None:
        driver = instance("start", 1, "driver", 1, origin="release")
        engine = instance("start", 1, "engine", 2, origin="engine-origin")
        other = fact("instance", role="tool", pid=3, phase="start", t=1)
        result = MODULE.summarise_instances([driver, engine, other])
        self.assertEqual(result["max_drivers"], 1)
        self.assertEqual(result["overlapping_drivers"], [])
        self.assertEqual(result["drivers_seen"], [driver[1]])
        self.assertEqual(result["driver_origins"], ["engine-origin", "release"])
        self.assertEqual(result["phases"], {"start": [driver[1], engine[1], other[1]]})

    def test_engines_without_launchers_count_as_drivers(self) -> None:
        engines = [instance("end", 5, "engine", pid) for pid in (1, 2)]
        launcher = instance("end", 5, "driver", 3, origin="dev")
        result = MODULE.summarise_instances([*engines, launcher])
        self.assertEqual(result["max_drivers"], 2)
        self.assertEqual(result["max_drivers_at"], {"phase": "end", "t": "5"})
        self.assertEqual(result["overlapping_drivers"], [engines[0][1], engines[1][1]])
        # A launcher was seen: it is the list of drivers, its origin with the engines'.
        self.assertEqual(result["drivers_seen"], [launcher[1]])
        self.assertEqual(result["driver_origins"], ["?", "dev"])

    def test_engines_alone(self) -> None:
        engine = instance("a", 1, "engine", 1, origin="o")
        result = MODULE.summarise_instances([engine])
        self.assertEqual((result["max_drivers"], result["drivers_seen"]), (1, [engine[1]]))
        self.assertEqual(result["driver_origins"], ["o"])

    def test_the_first_largest_snapshot_in_time_order_is_reported(self) -> None:
        late = [instance("late", 2, "driver", pid) for pid in (3, 4)]
        early = [instance("early", 1, "driver", pid) for pid in (1, 2)]
        result = MODULE.summarise_instances(late + early)
        self.assertEqual(result["max_drivers_at"], {"phase": "early", "t": "1"})
        # Four pids, never more than two at once: two restarts.
        self.assertEqual(result["driver_restarts"], 2)

    def test_restarts_and_samples(self) -> None:
        facts = [
            fact("sample", phase="sample", t=1),
            fact("sample", phase="sample", t=1),
            fact("sample", phase="sample", t=2),
            fact("sample", phase="start", t=3),
            fact("sample", phase="start", t=4),
            fact("sample"),
            instance("sample", 1, "driver", 1),
            instance("sample", 2, "driver", 2),
            instance("sample", 1, "engine", 5),
        ]
        result = MODULE.summarise_instances(facts)
        self.assertEqual(result["samples"], 2)
        self.assertEqual(result["phases"], {})
        self.assertEqual(result["driver_restarts"], 1)
        self.assertEqual(len(result["drivers_seen"]), 2)

    def test_as_many_engines_as_launchers_report_the_launchers(self) -> None:
        launchers = [instance("a", 1, "driver", pid) for pid in (1, 2)]
        engines = [instance("a", 1, "engine", pid) for pid in (3, 4)]
        result = MODULE.summarise_instances(launchers + engines)
        self.assertEqual(result["overlapping_drivers"], [row[1] for row in launchers])

    def test_a_snapshot_without_phase_or_time(self) -> None:
        rows = [fact("instance", role="driver", pid=pid, started=1) for pid in (1, 2)]
        result = MODULE.summarise_instances(rows)
        self.assertEqual(result["phases"], {"?": [rows[0][1], rows[1][1]]})
        self.assertEqual(result["max_drivers_at"], {"phase": "?", "t": "?"})


class CpuTests(unittest.TestCase):
    def test_samples_are_grouped_and_sorted(self) -> None:
        facts = [
            instance("p", 20, "driver", 1, cpu_s=0.5),
            instance("p", 10, "driver", 1, cpu_s=1),
            instance("p", "x", "driver", 1, cpu_s=1),
            instance("p", 30, "driver", 1),
            fact("cpu", t=1, cpu_s=1),
        ]
        series = MODULE.cpu_samples(facts)
        self.assertEqual(list(series), ["1@s1"])
        self.assertEqual([(t, c) for t, c, _ in series["1@s1"]], [(10.0, 1.0), (20.0, 0.5)])

    def test_the_window_is_bounded_by_the_nearest_outer_samples(self) -> None:
        def row(name, *points):
            fields = {"name": name, "pid": "7", "role": "driver"}
            return [(t, cpu, fields) for t, cpu in points]

        series = {
            "a": row("a", (0, 0.0), (10, 1.0), (15, 2.0), (20, 1.5), (30, 9.0)),
            "b": row("b", (10, 1.0), (20, 4.0)),
            "late": row("late", (11, 0.0), (20, 1.0)),
            "short": row("short", (10, 0.0), (19, 1.0)),
            "reset": row("reset", (9, 5.0), (21, 1.0)),
        }
        self.assertEqual(
            MODULE.window_cpu(series, 10, 20),
            [
                {
                    "name": "b",
                    "pid": "7",
                    "role": "driver",
                    "cpu_ms": 3000,
                    "span_ms": 10000,
                    "percent": 30.0,
                },
                {
                    "name": "a",
                    "pid": "7",
                    "role": "driver",
                    "cpu_ms": 500,
                    "span_ms": 10000,
                    "percent": 5.0,
                },
                {
                    "name": "reset",
                    "pid": "7",
                    "role": "driver",
                    "cpu_ms": 0,
                    "span_ms": 12000,
                    "percent": 0.0,
                },
            ],
        )
        same = {"z": [(10, 1.0, {}), (10, 2.0, {})]}
        self.assertEqual(MODULE.window_cpu(same, 10, 10), [])
        tiny = {"z": [(0, 0.0, {}), (3, 1.0, {})]}
        self.assertEqual(
            MODULE.window_cpu(tiny, 1, 2),
            [
                {
                    "name": "?",
                    "pid": "?",
                    "role": "?",
                    "cpu_ms": 1000,
                    "span_ms": 3000,
                    "percent": 33.33,
                }
            ],
        )
        short = {"z": [(0, 0.0, {}), (0.5, 0.25, {})]}
        self.assertEqual(MODULE.window_cpu(short, 0, 0.5)[0]["percent"], 50.0)


if __name__ == "__main__":
    unittest.main()

#!/usr/bin/env python3
# tools/dev/field-report/field_log_analyse_render_cases_test.py
"""The whole analysis.md and console summary of one synthetic report."""

from __future__ import annotations

import json
import unittest

from field_log_analyse_cases_test import RunCase, load_analyzer

MODULE = load_analyzer()

BUDGET_TEXT = {
    "constants.toml": "[budgets]\nboot_total_ms = 1000\ndriver_reload_ms = 2000\nmenu_rebuild_ms = 50\n"
    "llm_local_request_ms = 500\nllm_remote_request_ms = 900\nprediction_display_ms = 300\n"
    "[logger]\nhotpath_slow_ms = 8\n",
    "main_thread_hold.lua": "  COUNT_MS = 250\n",
    "preferences.lua": "local SLOW_SAVE_REPORT_MS = 100\n",
    "ingest_trace.lua": "M.REPORT_THRESHOLD_MS = 200\n",
    "hotpath_profiler.ahk": '_HOTPATH_SLOW_MS_BY_SEGMENT := Map(\n\t"Menu.Show", 30,\n\t"a:b", 40,\n)\n',
    "session.lua": "M.IDLE_CPU_PERCENT_MAX = 2\n",
}


def build_repo(M, repo):
    sources = [row[1] for row in M.BUDGETS] + [M.WINDOWS_SEGMENT_BUDGETS[0], M.IDLE_BUDGET[0]]
    for relative in sources:
        path = repo / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(BUDGET_TEXT[path.name], encoding="utf-8")


def rec(clock, body, level="INFO", module="m"):
    return f"2026-01-02 {clock} [{level}] [{module}] {body}"


LOG = [
    "===== 2026-01-02 08:00:00 v1 App session opened =====",
    rec("08:00:01", "Boot timing started."),
    rec("08:00:02", "Boot complete in 1500 ms"),
    rec("08:00:03", "Menu tree rebuilt in 20 ms. Slowest: files=12 ms, apps=3.5 ms."),
    rec("08:00:04", "Slow preferences save 100 ms"),
    rec(
        "08:00:05",
        "Slow Hotstring.run: 12 ms own, 14 ms total, parent x (0 similar since the last line).",
    ),
    rec(
        "08:00:06",
        "Slow Tooltip.draw: 9 ms own, 14 ms total, parent x (0 similar since the last line).",
    ),
    rec("08:00:07", "Slow other: 7 ms own, 14 ms total, parent x (0 similar since the last line)."),
    rec("08:00:08", "Main-thread hold of 260 ms in an hs.timer.doAfter callback (refresh)"),
    rec("08:00:09", "seen 50 ms or more late (max 80 ms)"),
    rec(
        "08:00:10",
        "Phase summary [boot] over 60 s: a n=2 mean=3 max=5 total=6  |  #skips=4 | noise.",
    ),
    rec("08:00:11", "Phase summary [boot] over 60 s: a n=1 mean=9 max=9 total=9."),
    rec("08:00:12", "Latency 'menu:x': count=2, mean=1.5 ms, min=1 ms, max=2 ms, slow=0"),
    rec("08:00:13", "Reload requested by the user"),
    rec("08:00:14.000", "x"),
    rec("08:00:15", "Boot complete in 100 ms"),
    rec("08:01:00", "Cannot open 'a|b' file", "ERROR", "io"),
    rec("08:01:01", "Cannot open 'c' file", "ERROR", "io"),
    rec("08:01:02", "Cannot open 'd' file", "ERROR", "io"),
    rec("08:01:02", "\u2191 6 identical lines suppressed", "ERROR", "io"),
    rec("08:01:03", "disk slow", "WARNING", "io"),
    rec("08:01:03", "disk slow", "WARNING", "io"),
    rec("08:01:04", "traceback follows", "ERROR", "boot"),
    "  at line 3",
    rec("08:01:05", "Karabiner lease failed", "WARNING", "karabiner"),
    rec("08:01:06", "check=idle_cost verdict=pass"),
    rec("08:01:07", "check=idle_cost verdict=fail"),
]


def build_report(out):
    log = out / "a.log"
    log.write_text("\n".join(LOG) + "\n", encoding="utf-8")
    (out / "probe.txt").write_text("check=net verdict=skip\n", encoding="utf-8")
    previous = out.parent / "linux-2026-01-01_000000"
    previous.mkdir()
    (previous / "analysis.json").write_text(
        json.dumps({"error_keys": ["WARNING|io|disk slow"]}), encoding="utf-8"
    )
    env = {
        "environment": {"os": "Linux", "desktop": "GNOME"},
        "instances": {
            "max_drivers": 1,
            "max_drivers_at": {"phase": "start"},
            "samples": 3,
            "driver_restarts": 1,
            "drivers_seen": [
                {"name": "d|x", "pid": 4, "origin": "release", "version": "1.0", "path": "p"}
            ],
        },
        "remappers": [
            {"name": "keyd", "version": "2", "running": "yes", "conflict": "yes", "detail": "grab"},
            {"name": "ibus", "running": "yes", "conflict": "no", "detail": "input method"},
            {"name": "off", "running": "no"},
        ],
        "permissions": [
            {"name": "input", "state": "denied", "subject": "daemon", "detail": "group"},
            {"name": "uinput", "state": "granted", "subject": "daemon"},
        ],
        "cpu": [
            {"name": "d", "window": "idle", "percent": "1.5", "cpu_ms": 15},
            {"name": "other", "window": "busy", "percent": "90"},
        ],
        "idle_window_cpu": {"step": "idle_cost", "processes": [{"name": "hot", "percent": 3.0}]},
    }
    (out / "env.json").write_text(json.dumps(env), encoding="utf-8")
    timeline = {
        "slowest": [
            {
                "duration_s": 9,
                "source": "collector",
                "name": "a|b",
                "status": "0",
                "budget_s": 5,
                "over": True,
            },
            {
                "duration_s": 1,
                "source": "field_run",
                "name": "c",
                "status": "pass",
                "budget_s": None,
                "over": False,
            },
        ],
        "over_budget": [
            {"source": "collector", "name": "a", "duration_s": 9, "budget_s": 5, "status": "0"},
            {"source": "driver", "name": "line"},
        ],
    }
    (out / "timeline.json").write_text(json.dumps(timeline), encoding="utf-8")
    return [log]


CONSOLE = """[field-report] !! foreign_remapper: another remapper is active: keyd 2
[field-report] !! permission: input is denied for daemon
[field-report] !! idle_cpu: hot spent 3.0 % CPU while idle (field_idle_cost window), over the 2 % budget
[field-report]   ❌ check idle_cost: fail
[field-report]   ⏭️ check net: skip
[field-report] Check verdicts summary: ✅ 0 pass, ❌ 1 fail, ⏭️ 1 skip, ⌨️ 0 needs_typing, ⚠️ 0 other.
[field-report] Log analysis: 2 error group(s), 2 warning group(s), 6 measure(s) over budget; see analysis.md.
[field-report]   fix first #1: another remapper is active: keyd 2 (foreign_remapper x1)
[field-report]   fix first #2: input is denied for daemon (permission x1)
[field-report]   fix first #3: hot spent 3.0 % CPU while idle (field_idle_cost window), over the 2 % budget (idle_cpu x1)
"""

MARKDOWN = """# Field log analysis

Logs: a.log (27 lines, 24 records, 2 continuation lines); span 2026-01-02 08:00:01 to 2026-01-02 08:01:07.
Previous report compared: linux-2026-01-01_000000.

## What to fix first

| # | Score | Kind | What | Count | Detail |
|---|---|---|---|---|---|
| 1 | 200 | foreign_remapper | another remapper is active: keyd 2 | 1 | grab |
| 2 | 150 | permission | input is denied for daemon | 1 | group |
| 3 | 100 | idle_cpu | hot spent 3.0 % CPU while idle (field_idle_cost window), over the 2 % budget | 1 | ? ms of CPU over ? ms; budget from <IDLE> |
| 4 | 45 | error | [io] Cannot open '<*>' file | 9 | 2026-01-02 08:01:00 [ERROR] [io] Cannot open 'a\\|b' file |
| 5 | 40 | driver_restart | the driver process changed 1 time(s) during the collection | 1 | d\\|x pid 4 (release, 1.0) p |
| 6 | 10 | crash | crash lines | 1 | 2026-01-02 08:01:04 [ERROR] [boot] traceback follows |
| 7 | 5 | error | [boot] traceback follows | 1 | 2026-01-02 08:01:04 [ERROR] [boot] traceback follows |
| 8 | 3 | slow | boot.total over its 1000 ms budget | 1 | max 1500 ms at 2026-01-02 08:00:02 |
| 9 | 3 | slow_step | collector step a over its budget | 1 | 9 s (budget 5 s), 0 |
| 10 | 3 | slow | hotpath:Hotstring.run over its 8 ms budget | 1 | max 12 ms at 2026-01-02 08:00:05 |

Score: crash x10, error x5, measure over budget x3, warning x1, times the occurrences. Machine findings score fixed: two drivers at once 1000, another remapper 200, a permission 150, idle CPU over budget 100, a driver restart 40.

## Machine and instances

desktop: GNOME; os: Linux.

Ergopti drivers at most at once: 1 (start phase); driver processes seen: 1; restarts: 1; sampler snapshots: 3.
- d\\|x pid 4 (release, 1.0) p

Other remappers, text expanders and input methods running:
- keyd 2 (conflicts)
- ibus (no conflict: input method)

Permissions:
- input: denied (daemon) — group
- uinput: granted (daemon)

Idle CPU per process (budget 2 %, <IDLE>):
- d (idle window): 15 ms, 1.5 %
- hot (idle_cost window): ? ms, 3.0 %

No DEBUG record in the logs: the log level hid them (Debug > Log level > DEBUG before the next run).

## Slowest steps

| # | Seconds | Source | Step | Status | Budget |
|---|---|---|---|---|---|
| 1 | 9 | collector | a\\|b | 0 | 5 ❌ over |
| 2 | 1 | field_run | c | pass | — |

2 step(s) over their budget; every step is in timeline.txt.

## Check verdicts

- ❌ idle_cost: fail (2026-01-02 08:01:07, last of 2 runs, 1 failed)
- ⏭️ net: skip (probe)

Check verdicts summary: ✅ 0 pass, ❌ 1 fail, ⏭️ 1 skip, ⌨️ 0 needs_typing, ⚠️ 0 other.

## Errors and warnings

2 error group(s), 2 warning group(s); 13 occurrence(s); 3 new since the previous report.

| Level | Module | Template | Count | First | Last | New |
|---|---|---|---|---|---|---|
| ERROR | io | Cannot open '<*>' file | 9 | 2026-01-02 08:01:00 | 2026-01-02 08:01:02 | new |
| ERROR | boot | traceback follows | 1 | 2026-01-02 08:01:04 | 2026-01-02 08:01:04 | new |
| WARNING | io | disk slow | 2 | 2026-01-02 08:01:03 | 2026-01-02 08:01:03 |  |
| WARNING | karabiner | Karabiner lease failed | 1 | 2026-01-02 08:01:05 | 2026-01-02 08:01:05 | new |

<details><summary>One example line per group</summary>

```
2026-01-02 08:01:00 [ERROR] [io] Cannot open 'a|b' file
```
```
2026-01-02 08:01:04 [ERROR] [boot] traceback follows
```
```
2026-01-02 08:01:03 [WARNING] [io] disk slow
```
```
2026-01-02 08:01:05 [WARNING] [karabiner] Karabiner lease failed
```

</details>

## Performance

Budgets are the values the code declares (source named per row); a measure without one says so. Hot-path lines are only written for a slow occurrence, so their p50 is the median of the slow ones; the phase summaries and the Windows latency lines give the whole distribution (mean and max).

### Boot

| Measure | Count | p50 | p95 | Mean | Max | Budget | Verdict |
|---|---|---|---|---|---|---|---|
| boot.total | 2 | 100 | 1500 | 800 | 1500 | 1000 ms (<TIMINGS>) | ❌ over (1) |

Worst occurrences:

- boot.total: 1500 ms at 2026-01-02 08:00:02, 100 ms at 2026-01-02 08:00:15

### Reload

| Measure | Count | p50 | p95 | Mean | Max | Budget | Verdict |
|---|---|---|---|---|---|---|---|
| reload.request_to_boot | 1 | 2000 | 2000 | 2000 | 2000 | 2000 ms (<TIMINGS>) | ✅ within |

### Menus

| Measure | Count | p50 | p95 | Mean | Max | Budget | Verdict |
|---|---|---|---|---|---|---|---|
| menu.rebuild | 1 | 20 | 20 | 20 | 20 | 50 ms (<TIMINGS>) | ✅ within |
| latency:menu:x | 2 | — | — | 1.5 | 2 | 8 ms (<TIMINGS>) | ✅ within |
| menu.submenu:files | 1 | 12 | 12 | 12 | 12 | no budget declared | — |
| menu.submenu:apps | 1 | 3.5 | 3.5 | 3.5 | 3.5 | no budget declared | — |

### Main thread

| Measure | Count | p50 | p95 | Mean | Max | Budget | Verdict |
|---|---|---|---|---|---|---|---|
| main_thread.hold | 1 | 260 | 260 | 260 | 260 | 250 ms (<MAIN_THREAD>) | ❌ over (1) |

### Hotstrings

| Measure | Count | p50 | p95 | Mean | Max | Budget | Verdict |
|---|---|---|---|---|---|---|---|
| hotpath:Hotstring.run | 1 | 12 | 12 | 12 | 12 | 8 ms (<TIMINGS>) | ❌ over (1) |

### Tooltip and prediction

| Measure | Count | p50 | p95 | Mean | Max | Budget | Verdict |
|---|---|---|---|---|---|---|---|
| hotpath:Tooltip.draw | 1 | 9 | 9 | 9 | 9 | 8 ms (<TIMINGS>) | ❌ over (1) |

### Storage

| Measure | Count | p50 | p95 | Mean | Max | Budget | Verdict |
|---|---|---|---|---|---|---|---|
| preferences.save | 1 | 100 | 100 | 100 | 100 | 100 ms (<PREFERENCES>) | ❌ over (1) |

### Input

| Measure | Count | p50 | p95 | Mean | Max | Budget | Verdict |
|---|---|---|---|---|---|---|---|
| input.late_key_event | 1 | 80 | 80 | 80 | 80 | 50 ms (stated in the log line) | ❌ over (1) |

### Other hot-path segments

| Measure | Count | p50 | p95 | Mean | Max | Budget | Verdict |
|---|---|---|---|---|---|---|---|
| hotpath:other | 1 | 7 | 7 | 7 | 7 | 8 ms (<TIMINGS>) | ✅ within |

### Phase summaries

| Measure | Count | p50 | p95 | Mean | Max | Budget | Verdict |
|---|---|---|---|---|---|---|---|
| phase:boot.a | 3 | — | — | 5 | 9 | no budget declared | — |

### Counters

- counter:boot.skips: 4

## Lifecycle

| Event | Count | First | Last |
|---|---|---|---|
| start | 1 | 2026-01-02 08:00:00 | 2026-01-02 08:00:00 |
| crash | 1 | 2026-01-02 08:01:04 | 2026-01-02 08:01:04 |
| reload | 1 | 2026-01-02 08:00:13 | 2026-01-02 08:00:13 |
| karabiner_lease_failure | 1 | 2026-01-02 08:01:05 | 2026-01-02 08:01:05 |

<details><summary>First lines of each event</summary>

**start**

```
===== 2026-01-02 08:00:00 v1 App session opened =====
```

**crash**

```
2026-01-02 08:01:04 [ERROR] [boot] traceback follows
```

**reload**

```
2026-01-02 08:00:13 [INFO] [m] Reload requested by the user
```

**karabiner_lease_failure**

```
2026-01-02 08:01:05 [WARNING] [karabiner] Karabiner lease failed
```

</details>
"""


class RenderedReportTests(RunCase):
    def setUp(self) -> None:
        super().setUp()
        self.repo = self.root / "repo"
        build_repo(MODULE, self.repo)
        self.logs = build_report(self.out)

    def expected(self, text):
        paths = {
            "<TIMINGS>": MODULE.TIMINGS,
            "<MAIN_THREAD>": MODULE.BUDGETS[-3][1],
            "<PREFERENCES>": MODULE.BUDGETS[-2][1],
            "<IDLE>": MODULE.IDLE_BUDGET[0],
        }
        for placeholder, path in paths.items():
            text = text.replace(placeholder, path)
        return text

    def test_the_report_and_the_console_say_what_the_logs_hold(self) -> None:
        console, markdown, document = self.analyse(*self.logs, repo=self.repo)
        self.assertEqual(markdown, self.expected(MARKDOWN))
        self.assertEqual(console, self.expected(CONSOLE))
        self.assertEqual(document["schema"], 1)
        self.assertEqual(document["logs"], ["a.log"])
        self.assertEqual(document["machine"]["debug_records"], 0)


if __name__ == "__main__":
    unittest.main()

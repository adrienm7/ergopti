---
name: read-field-report
description: Read a field report a real Windows PC, Mac or Linux machine pushed, turn its verdicts into ticked hardware checks and root-caused fixes. Use when a field/<os>-… branch or a docs/field-reports folder arrives, for "lis le field report", "analyse le rapport terrain", "le field report du Mac est poussé", "read the field report", "what did the field run find".
---

# Reading a field report

Some behaviour only a real machine shows (real keys, a UAC prompt, a signed
app, a desktop session). The maintainer runs one collector there; it runs the
driver's field run, gathers the logs and pushes one report. The report
decides the open « To confirm » lines of `TODO-tests-<os>.md`, each tagged
`<!-- field-point: <id> -->`.

| OS      | Collector                                                                      | Coverage map                                                          |
| ------- | ------------------------------------------------------------------------------ | --------------------------------------------------------------------- |
| Windows | `tools/dev/field-report/collect-windows-field-report.ps1`                      | `apps/ergoptia/src/windows/diagnostics/data/field_todo_coverage.json` |
| macOS   | `bash tools/dev/field-report/collect-macos-field-report.sh --installed --push` | `apps/ergoptia/src/macos/diagnostics/data/field_todo_coverage.json`   |
| Linux   | `tools/dev/field-report/collect-linux-field-report.sh`                         | `apps/ergoptia/src/linux/diagnostics/data/field_todo_coverage.json`   |

Per-OS detail: `docs/tooling/windows-field-report-coverage.md`,
`docs/tooling/macos-field-report-coverage.md` (with the verdict legend) and
`docs/tooling/linux-field-report-coverage.md`.

## 1. Find the report and its base

The collector pushes `field/<os>-<date>-<branch>` and commits one folder under
docs/field-reports/ there (the folder exists only on field branches). Fetch that branch and read, in this order:

1. `base.txt`: the commit the run tested. Every conclusion is about that
   commit, not the tip of `dev`; check whether a later commit already
   changed the code a failure points at.
2. `todo_summary.md` (and `.json`): one verdict per field point.
3. `analysis.md`: errors grouped by template, measured durations against
   their declared budgets, lifecycle events.

## 2. Act on each verdict

- `pass`: tick the line, unless the coverage table names a remainder a person
  still checks; then keep the line and narrow it to that remainder.
- `fail` or `timeout`: read the step result in `field_run/` (codes, report,
  log window) and the step's memory entry (for macOS
  `project-macos-field-run-step-details`). Treat it as a bug report: skill
  `ship-fix`, root cause, regression test, the other two OS checked.
- `needs_person`, `skip`, `not_run`: no verdict; say what the next run needs
  (a gesture within the bound, the installed app, a VPN, Metrics on).
- `not_testable`: unchanged; the reason says what decides it.

## 3. Read logs honestly

- Date every event from the line's own timestamp: a log file's name records
  when the driver started, not when the entry was written.
- The report is already scrubbed (`tools/dev/field-report/field-report-redact.py`); never
  copy a personal path, name or address out of it anyway.
- Absence is a claim too: say where you looked before saying a line is not
  there (skill `adversarial-audit`, "The evidence rule").

## 4. Report

Give the maintainer one line per field point (verdict, action taken or
owed), the fixes committed with their regression tests, and the points the
next run must cover. A new open « To confirm » line needs its tag and a
coverage entry in the same change, or the coverage gate fails
(`tools/test/test-field-todo-summary.cjs`).

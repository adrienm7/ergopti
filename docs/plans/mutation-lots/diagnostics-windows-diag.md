# Mutation lot diagnostics-windows-diag: handover

Branch `mutation/diagnostics-windows-diag-fin`. Scope:
`{ergoptia.windows}/diagnostics/**/*.ahk` (17,467 mutants in 33 files), split
from the lot `diagnostics-windows`. Lane `windows`, configuration
`tools/mutation/modules/diagnostics-windows-diag.mutation.json`; no file of the
folder is mounted from elsewhere.

## Command

One file at a time, on a Linux host with the Wine gate environment, as a
non-root user:

```
node tools/mutation/run.cjs tools/mutation/modules/diagnostics-windows-diag.mutation.json --file=<path> --workers=6 --quick --mutant-budget=60 --rejudge-unnamed --report=<report.json>
```

The final run drops `--file`, `--quick` and `--mutant-budget` and adds
`--check-equivalents`.

## Bugs found and fixed

- A NUL character hid the text after it from the redaction, and an exported or
  attached log lost its lines after one. Windows only: AutoHotkey's `InStr`,
  `StrReplace` and `StrSplit` stop at a NUL, the Lua drivers read on.
- A pause that stopped the send comparison's window was told as a lost focus;
  the hook check beside it already said "paused". Windows only: the other
  drivers have no such probe.

## To try on a real machine

Nobody can observe these under Wine, and none of them was tried.

- `ui/log_export.ahk`, the listing of a folder: a file that is a symbolic link
  must be left out of the archive. Wine's `CreateSymbolicLinkW` answers success
  and creates nothing.
- `engine/reports/snapshot.ahk`, `elevated=false` in the boot line: Wine always
  runs elevated. The existing test decides it as soon as the suite runs in a
  Windows session that is not elevated.

## Under way

- The repaired mutation tool, which also lists the statements it left out
  before, was taken from the maintainer's tool branch.
- `ui/error_dialog.ahk`, `input_probe`, `field_run` and `redact` were measured
  over that longer list and have their tests; `error_dialog` is measured again
  with a larger budget, since the first one left mutants not judged.
- Then a second pass over every file: the tests added since its first measure
  are not counted in its score yet, nor are the 208 mutants the repaired tool
  adds to this folder.
- The equivalents of the files listed as measured were read by a second reader
  told to refute them, those added later were not.

## Pitfalls

- A mutant that skips a test's replacement of
  `HealthCheck_PerformAction` opens the real browser on a prefilled GitHub issue
  (nothing is sent). `BROWSER=/bin/true` before a measure keeps it closed.

- The first measure of a file whose functions run in nearly every test
  (`error_report.ahk`, `snapshot.ahk`) spends about twenty minutes trying some
  ten thousand tests in one process. The next measure keeps what it learned.
- Tests that need a built-in function to answer or refuse run in a child:
  `tests/fixtures/platform_child_*.ahk`, about five seconds for a dozen
  scenarios.
- What only a released build does (`A_IsCompiled`) is tested under Wine too:
  `tests/support/core/compiled_child.ahk` embeds a fixture in a copy of the
  interpreter, as a compiler does.
- `ExitApp`, `Critical("")` and a call of a value that is no function inside a
  `try` were each tried under Wine before a reason was written on them.

## Scores

The open mutants are in `diagnostics-windows-diag.survivors.tsv`; a file counts
as open until it was measured again after its new tests.

| File, below `{ergoptia.windows}/diagnostics/` | Score        | Mutants | Open |
| --------------------------------------------- | ------------ | ------- | ---- |
| `ui/error_dialog.ahk`                         | not measured |         |      |
| `engine/log_export.ahk`                       | not measured |         |      |
| `adapters/log_export_files.ahk`               | not measured |         |      |
| `ui/log_export.ahk`                           | not measured |         |      |
| `engine/reports/issue_report.ahk`             | not measured |         |      |
| `engine/reports/error_policy.ahk`             | not measured |         |      |
| `engine/reports/error_report.ahk`             | not measured |         |      |
| `engine/reports/error_net.ahk`                | not measured |         |      |
| `engine/reports/crash_reporter.ahk`           | not measured |         |      |
| `engine/reports/snapshot.ahk`                 | not measured |         |      |
| `adapters/crash_report_worker.ahk`            | not measured |         |      |
| `ui/healthcheck/day_log.ahk`                  | not measured |         |      |
| `ui/healthcheck/report.ahk`                   | not measured |         |      |
| `ui/healthcheck/actions.ahk`                  | not measured |         |      |
| `ui/healthcheck/configuration.ahk`            | not measured |         |      |
| `ui/healthcheck/helpers.ahk`                  | not measured |         |      |
| `ui/healthcheck/collection.ahk`               | not measured |         |      |
| `ui/healthcheck/probes.ahk`                   | not measured |         |      |
| `ui/healthcheck/core.ahk`                     | not measured |         |      |
| `ui/field_check/field_report.ahk`             | not measured |         |      |
| `ui/field_check/network_check.ahk`            | not measured |         |      |
| `engine/field_run/startup_smoke.ahk`          | not measured |         |      |
| `engine/test_progress.ahk`                    | not measured |         |      |
| `adapters/control.ahk`                        | not measured |         |      |
| `adapters/console_window.ahk`                 | not measured |         |      |
| `ui/console_window.ahk`                       | not measured |         |      |
| `ui/report_shortcut.ahk`                      | not measured |         |      |
| `ui/log_openers.ahk`                          | not measured |         |      |
| `engine/reports/issue_link.ahk`               | not measured |         |      |
| `engine/reports/redact.ahk`                   | not measured |         |      |
| `engine/field_run/field_run.ahk`              | not measured |         |      |
| `engine/field_run/input_probe.ahk`            | not measured |         |      |

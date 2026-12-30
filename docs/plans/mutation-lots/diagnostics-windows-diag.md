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

- Every file was measured over the list of the repaired mutation tool, which
  also lists the statements it left out before, with 60 seconds a mutant.
- What was still open has a test or a reason since. The scores below are those
  before these last tests, and mutants not judged in 60 seconds stay open.
- The final run, without a budget and with `--check-equivalents`, comes next.
- A second reader told to refute them read every equivalent of the list.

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

- A test that replaces text in the shipped source, or strips its `#Include`
  lines, is refused by the woven source of the mutation tool and slows every
  mutant down: strip only the driver's own includes (`%A_LineFile%`).
- `test_input_probe_runs_behaviour.ahk` keeps the answer of its one child. Were it
  accepted in a batch, that answer would serve for every mutant after the first.

## Scores

The open mutants are in `diagnostics-windows-diag.survivors.tsv`; a file counts
as open until it was measured again after its new tests.

| File, below `{ergoptia.windows}/diagnostics/` | Score        | Mutants | Open |
| --------------------------------------------- | ------------ | ------- | ---- |
| `engine/log_export.ahk`                       | 100.00 %     | 291     | 0    |
| `adapters/log_export_files.ahk`               | 100.00 %     | 17      | 0    |
| `ui/log_export.ahk`                           | 99.52 %      | 217     | 1    |
| `engine/reports/snapshot.ahk`                 | 99.85 %      | 700     | 1    |
| `engine/reports/issue_report.ahk`             | 100.00 %     | 148     | 0    |
| `engine/reports/error_report.ahk`             | 100.00 %     | 72      | 0    |
| `ui/healthcheck/report.ahk`                   | 99.94 %      | 1719    | 1    |
| `ui/healthcheck/actions.ahk`                  | 100.00 %     | 446     | 0    |
| `ui/healthcheck/collection.ahk`               | 100.00 %     | 802     | 0    |
| `ui/healthcheck/configuration.ahk`            | 99.15 %      | 362     | 3    |
| `ui/healthcheck/probes.ahk`                   | 100.00 %     | 793     | 0    |
| `ui/healthcheck/day_log.ahk`                  | 100.00 %     | 358     | 0    |
| `ui/field_check/field_report.ahk`             | 100.00 %     | 1112    | 0    |
| `ui/field_check/network_check.ahk`            | 100.00 %     | 549     | 0    |
| `engine/field_run/field_run.ahk`              | 100.00 %     | 1566    | 0    |
| `engine/field_run/startup_smoke.ahk`          | 100.00 %     | 147     | 0    |
| `engine/test_progress.ahk`                    | 100.00 %     | 106     | 0    |
| `adapters/control.ahk`                        | 100.00 %     | 65      | 0    |
| `adapters/console_window.ahk`                 | 100.00 %     | 22      | 0    |
| `ui/console_window.ahk`                       | 100.00 %     | 76      | 0    |
| `ui/report_shortcut.ahk`                      | 100.00 %     | 35      | 0    |
| `ui/log_openers.ahk`                          | 100.00 %     | 47      | 0    |
| `engine/reports/issue_link.ahk`               | 100.00 %     | 462     | 0    |
| `engine/reports/error_net.ahk`                | 100.00 %     | 467     | 0    |
| `engine/reports/crash_reporter.ahk`           | 100.00 %     | 580     | 0    |
| `engine/reports/redact.ahk`                   | not measured |         |      |
| `adapters/crash_report_worker.ahk`            | not measured |         |      |
| `engine/reports/error_policy.ahk`             | not measured |         |      |
| `ui/healthcheck/helpers.ahk`                  | not measured |         |      |
| `engine/field_run/input_probe.ahk`            | not measured |         |      |
| `ui/healthcheck/core.ahk`                     | not measured |         |      |
| `ui/error_dialog.ahk`                         | not measured |         |      |

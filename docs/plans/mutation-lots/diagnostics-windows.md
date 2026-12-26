# Mutation lot diagnostics-windows: handover

Branch `mutation/diagnostics-windows`. Scope: `{ergoptia.windows}/diagnostics/**/*.ahk`
and `{ergoptia.windows}/platform/**/*.ahk` (28,103 mutants). Lane `windows`,
configuration `tools/mutation/modules/diagnostics-windows.mutation.json`.

## Command

The measure that gave the figures below, on a Linux host with the Wine gate
environment, run as a non-root user:

```
node tools/mutation/run.cjs tools/mutation/modules/diagnostics-windows.mutation.json --workers=3 --shard=1/16 --mutant-budget=10 --report=<report.json>
```

The final run of the module drops `--shard` and `--mutant-budget` and adds
`--check-equivalents`.

## State

- **No file has a full run.** The only figure is one sample of 1 mutant in 16.
- Sample score: **85.2 %** of 1,757 sampled mutants: 1,388 killed, 5 timed out,
  221 survived, 21 uncovered, 4 invalid, 118 not judged (mutant budget).
- Tests added after that sample were applied by hand to the text sender only:
  seven of its survivors are marked `killed-by-later-test`.
- `diagnostics-windows.survivors.tsv` lists the sample's survivors. `state` is
  `survived` or `uncovered` (open), `equivalent-recorded` (reason in the
  configuration), `killed-by-later-test`, or `code-removed`. Line numbers are
  those of the sampled sources; the dev merge made after the sample may have
  moved them. The 118 not judged mutants are not listed by the report.
- 17 equivalents are recorded (password detector, diagnostics collectors, text
  sender).
- Real hosted Windows was never used: everything ran under Wine.
- Last check under Wine, after the last dev merge (`80fe7b4890`): the pre-push
  gate passed, with one metrics test (`test_transfer_steps`) red in the batch and
  green alone; the files its budget left then gave 15,089 passed, 0 failed, 249
  listed as impossible, 14 not executed.

## Decisions taken

- No guard in safety, privacy, history, capture, update or write code leaves
  because no test reaches it.
- `CommitOk` and `JournalOk` of the text sender result were removed: nothing in
  the driver or its tests read them.
- An equivalent is recorded only after the mutant was applied and the tests of
  its file still passed.
- A missing rival key in the input probe counts as lost, as macOS and Linux
  count it.

## Pitfalls

- Verdicts cached before a test was added overstate what is open: of 39 cached
  survivors of the password detector, 28 were already caught.
- A hand check (apply one survivor in a private copy, run only the file's tests
  with `--driver=<windows folder>`) is far faster than the tool while writing
  tests. The copy mirrors the whole repository by links with a real copy of
  `apps/ergoptia/src`; refresh its whole `tests` folder, fixtures included, and
  make sure the unmutated copy passes, or every mutant looks killed.
- A run that is killed can leave a write-only fixture folder under
  `~/.cache/ergopti-wine/sessions`; the next run then fails on `EACCES` until the
  folder is made readable and removed.
- A mutation run beside the pre-push gates skews both.
- When `tools/data/check-scans.json` conflicts in a merge, keep dev's copy and
  run `npm run record:check-scans`; the other side loses records and the gates
  refuse the push.
- The pre-push AHK gate stops at its time budget and still passes. Run the files
  it names with `node tools/test/run-ahk-wine-suite.cjs --files=<list> --with-meta --budget=5400`.
- `.mutation-cache` of this session is not pushed: the next run starts cold.

## Product work left

- `CrashReport_Build`, `CrashReport_Save` and `CrashReport_PromptUser` look left
  over. They were neither wired nor deleted: decide which.
- Survivors in `platform/focus` and the healthcheck that need a real Windows
  session (registry, devices, WebView2) were not settled.

## Scores

Sample of 1 in 16, per file, worst first by open survivors. The score counts
only the judged mutants of the sample.

| File                                                                | Sample score   | Open survivors | Not judged |
| ------------------------------------------------------------------- | -------------- | -------------- | ---------- |
| `{ergoptia.windows}/platform/system/control.ahk`                    | 68.97 % of 58  | 18             | 0          |
| `{ergoptia.windows}/platform/input/hotkey_registrar.ahk`            | 84.00 % of 100 | 16             | 0          |
| `{ergoptia.windows}/diagnostics/ui/healthcheck/probes.ahk`          | 70.00 % of 50  | 15             | 0          |
| `{ergoptia.windows}/diagnostics/ui/field_check/field_report.ahk`    | 78.79 % of 66  | 14             | 0          |
| `{ergoptia.windows}/diagnostics/ui/healthcheck/core.ahk`            | 82.93 % of 82  | 14             | 0          |
| `{ergoptia.windows}/diagnostics/engine/field_run/field_run.ahk`     | 86.46 % of 96  | 13             | 0          |
| `{ergoptia.windows}/diagnostics/adapters/crash_report_worker.ahk`   | 76.60 % of 47  | 11             | 0          |
| `{ergoptia.windows}/platform/input/keyboard_hook_guard.ahk`         | 73.81 % of 42  | 11             | 0          |
| `{ergoptia.windows}/diagnostics/ui/healthcheck/report.ahk`          | 90.38 % of 104 | 10             | 0          |
| `{ergoptia.windows}/diagnostics/engine/reports/error_net.ahk`       | 68.97 % of 29  | 9              | 0          |
| `{ergoptia.windows}/diagnostics/ui/healthcheck/collection.ahk`      | 81.63 % of 49  | 9              | 0          |
| `{ergoptia.windows}/platform/input/text_sender.ahk`                 | 68.66 % of 67  | 9              | 0          |
| `{ergoptia.windows}/platform/input/key_state.ahk`                   | 85.71 % of 56  | 8              | 0          |
| `{ergoptia.windows}/diagnostics/engine/reports/snapshot.ahk`        | 82.50 % of 40  | 7              | 0          |
| `{ergoptia.windows}/diagnostics/ui/field_check/network_check.ahk`   | 82.86 % of 35  | 6              | 0          |
| `{ergoptia.windows}/platform/input/hook_dispatcher.ahk`             | 80.65 % of 31  | 6              | 0          |
| `{ergoptia.windows}/platform/system/raw_input.ahk`                  | 68.42 % of 19  | 6              | 0          |
| `{ergoptia.windows}/platform/focus/window_manager.ahk`              | 68.75 % of 16  | 5              | 0          |
| `{ergoptia.windows}/diagnostics/engine/reports/crash_reporter.ahk`  | 88.89 % of 36  | 4              | 0          |
| `{ergoptia.windows}/diagnostics/engine/reports/issue_link.ahk`      | 86.21 % of 29  | 4              | 0          |
| `{ergoptia.windows}/diagnostics/ui/healthcheck/day_log.ahk`         | 81.82 % of 22  | 4              | 0          |
| `{ergoptia.windows}/platform/focus/secure_field_detector.ahk`       | 90.24 % of 41  | 4              | 0          |
| `{ergoptia.windows}/diagnostics/engine/field_run/startup_smoke.ahk` | 70.00 % of 10  | 3              | 0          |
| `{ergoptia.windows}/diagnostics/engine/reports/redact.ahk`          | 94.23 % of 52  | 3              | 0          |
| `{ergoptia.windows}/diagnostics/engine/log_export.ahk`              | 88.89 % of 18  | 2              | 0          |
| `{ergoptia.windows}/diagnostics/ui/error_dialog.ahk`                | 93.75 % of 32  | 2              | 0          |
| `{ergoptia.windows}/diagnostics/ui/log_export.ahk`                  | 85.71 % of 14  | 2              | 0          |
| `{ergoptia.windows}/platform/focus/window_info.ahk`                 | 92.31 % of 26  | 2              | 0          |
| `{ergoptia.windows}/platform/system/accessibility.ahk`              | 84.62 % of 13  | 2              | 0          |
| `{ergoptia.windows}/platform/system/second_launch.ahk`              | 89.47 % of 19  | 2              | 0          |
| `{ergoptia.windows}/platform/system/vision/screen_vision.ahk`       | 93.75 % of 32  | 2              | 0          |
| `{ergoptia.windows}/diagnostics/adapters/control.ahk`               | 75.00 % of 4   | 1              | 0          |
| `{ergoptia.windows}/diagnostics/adapters/log_export_files.ahk`      | 0.00 % of 1    | 1              | 0          |
| `{ergoptia.windows}/diagnostics/ui/healthcheck/actions.ahk`         | 96.30 % of 27  | 1              | 0          |
| `{ergoptia.windows}/diagnostics/ui/healthcheck/helpers.ahk`         | 97.73 % of 44  | 1              | 0          |
| `{ergoptia.windows}/platform/input/key_names.ahk`                   | 92.31 % of 13  | 1              | 0          |
| `{ergoptia.windows}/platform/input/keyboard_hook.ahk`               | 94.74 % of 19  | 1              | 0          |
| `{ergoptia.windows}/platform/system/game_chat_ports.ahk`            | 87.50 % of 8   | 1              | 0          |
| `{ergoptia.windows}/diagnostics/adapters/console_window.ahk`        | 100.00 % of 2  | 0              | 0          |
| `{ergoptia.windows}/diagnostics/engine/field_run/input_probe.ahk`   | 100.00 % of 75 | 0              | 0          |
| `{ergoptia.windows}/diagnostics/engine/reports/error_policy.ahk`    | 100.00 % of 6  | 0              | 0          |
| `{ergoptia.windows}/diagnostics/engine/reports/error_report.ahk`    | 100.00 % of 5  | 0              | 0          |
| `{ergoptia.windows}/diagnostics/engine/reports/issue_report.ahk`    | 100.00 % of 8  | 0              | 0          |
| `{ergoptia.windows}/diagnostics/engine/test_progress.ahk`           | 100.00 % of 7  | 0              | 0          |
| `{ergoptia.windows}/diagnostics/ui/console_window.ahk`              | 100.00 % of 5  | 0              | 0          |
| `{ergoptia.windows}/diagnostics/ui/healthcheck/configuration.ahk`   | 100.00 % of 21 | 0              | 0          |
| `{ergoptia.windows}/diagnostics/ui/log_openers.ahk`                 | 100.00 % of 1  | 0              | 0          |
| `{ergoptia.windows}/diagnostics/ui/report_shortcut.ahk`             | 100.00 % of 2  | 0              | 0          |
| `{ergoptia.windows}/platform/input/probe_native.ahk`                | 100.00 % of 3  | 0              | 0          |
| `{ergoptia.windows}/platform/input/recording_field.ahk`             | 100.00 % of 2  | 0              | 0          |
| `{ergoptia.windows}/platform/system/app_identity.ahk`               | 100.00 % of 4  | 0              | 0          |
| `{ergoptia.windows}/platform/system/locale.ahk`                     | 100.00 % of 2  | 0              | 0          |
| `{ergoptia.windows}/platform/system/notifier.ahk`                   | 100.00 % of 8  | 0              | 0          |
| `{ergoptia.windows}/platform/system/raw_input_hub.ahk`              | 100.00 % of 6  | 0              | 0          |
| `{ergoptia.windows}/platform/system/screen_capture.ahk`             | 100.00 % of 19 | 0              | 0          |
| `{ergoptia.windows}/platform/system/time_zone.ahk`                  | 100.00 % of 3  | 0              | 0          |
| `{ergoptia.windows}/platform/system/vision/region_select.ahk`       | 100.00 % of 9  | 0              | 0          |

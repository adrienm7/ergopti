# Mutation lot core-windows: handover

Branch `mutation/core-windows`. Scope of this session: `{ergoptia.windows}/core/text`,
`core/fs` and `core/lifecycle` (24,159 mutants). The rest of `core` (ui, logger,
network, crypto, events, i18n, timing) is the lot of `mutation/core-windows-b`;
`core/process` and the clipboard belong to neither. Lane `windows`, configuration
`tools/mutation/modules/core-windows.mutation.json`, shared by both branches.

## Command

    node tools/mutation/run.cjs tools/mutation/modules/core-windows.mutation.json --quick \
      --workers=4 --mutant-budget=30 \
      '--file=apps/ergoptia/src/windows/core/{text,fs,lifecycle}/**' --report=<file>.json

The last run of the lot, without a budget and with `--check-equivalents`, has not been done.

## State

Of the 24,159 mutants, read from the verdict cache with the tests of this branch:

- 19,264 killed, each by a test that is still the same;
- 517 listed as equivalent, each with its reason, not yet confirmed by a
  `--check-equivalents` run;
- 14 survived the last run and were then killed by a new test, checked one by one;
- 882 killed before the last merge of `dev`, by tests that changed since: to confirm;
- 3,482 without a verdict: the run was stopped, or they passed their 30 s.
  `core/lifecycle/engine/lifecycle.ahk` (1,738) and `core/lifecycle/engine/boot.ahk` (94) have
  no verdict at all.

6 of the 45 files have no mutant left to judge or confirm. No survivor of a finished
judgment is left without a test or a reason. `core-windows.survivors.tsv` lists the mutants of the
last three kinds under `killed-by-later-test`, `killed-before` and `not-judged`. A text of more than 160
characters is cut there and ends with « … ».

The branch holds `dev` 13354d2a44 and the tool of 7d6e0e2101. It does not hold the `dev` that
moved the tests beside their modules (80fe7b4890): the merge is to be done, with
`-c merge.directoryRenames=true -c merge.renameLimit=0`. The newest tool is on `mutation/tool-ahk`.

## Decisions taken

- No check that protects what the user saved, their privacy or their history leaves the code
  because no test reaches it. The checks of the settings writer stay in place.
- A real fault has its own commit with a test that failed before the fix.
- Tests go in new files, or in files this lot created.
- A mutant listed as equivalent says what makes it one: the caller, the next line or the type.

## Traps

- An equivalent without `occurrence` covers every mutant of the file spelled the same. Several
  reasons say « the other one is killed »: give those entries the occurrence that survived, or the
  final run accepts a real survivor silently.
- Many tests come from a fixture (`tests/fixtures/core/**/*_body.ahk`) that plays stories over
  stand-ins; the rows of the test are its report. Change the fixture, run it, and read each new
  row before it becomes the expected one.
- In a fixture, a global set inside a function needs `global`: without it a story passes and
  checks nothing. It happened once.
- AutoHotkey gives a replaced `DllCall` the address of a system function, not its name.
- Under Wine, `unit/ai/api/test_test_entry.ahk` fails 6 tests when run alone, on `dev` too.
  `windows-proxy-override-e2e` needs the C# compiler of Windows.
- Four mutants of the bundle sweep (linked folders) can only be killed on Windows.

## Product work left

Not faults the tests hide, but choices or leftovers seen on the way:

- a path written with single backslashes in `paths.toml` is misread, and `info` is accepted for
  `INFO` in an enumeration;
- the generated `paths.toml` still names the former product in its header;
- the header of `core/text/engine/json.ahk` is wrong about the order of a `Map`;
- if a dialog raises during the removal of the application, the removal stays in the phase
  « Confirming »; if the question of a reload raises, it stays « taking »;
- `ReloadTerminalHandoffActive` counts records its comment says it does not.

## Verdict cache

The `.mutation-cache` of this session (about 510 MB) is not pushed.

## Files

The proven score counts only the mutants killed by today's tests, over all but the equivalents.

| File below `{ergoptia.windows}`                         | Mutants | Killed | Equivalent | Killed by a later test | Killed before the merge | Not judged | Proven score |
| ------------------------------------------------------- | ------- | ------ | ---------- | ---------------------- | ----------------------- | ---------- | ------------ |
| `core/fs/adapters/drive_type.ahk`                       | 11      | 11     | 0          | 0                      | 0                       | 0          | 100.00 %     |
| `core/fs/adapters/file_publication.ahk`                 | 215     | 200    | 13         | 0                      | 0                       | 2          | 99.01 %      |
| `core/fs/adapters/file_system.ahk`                      | 3155    | 2559   | 158        | 0                      | 326                     | 112        | 85.39 %      |
| `core/fs/adapters/ports.ahk`                            | 45      | 44     | 1          | 0                      | 0                       | 0          | 100.00 %     |
| `core/fs/adapters/sqlite_copy_on_write.ahk`             | 343     | 325    | 5          | 0                      | 1                       | 12         | 96.15 %      |
| `core/fs/adapters/sqlite_native.ahk`                    | 10      | 10     | 0          | 0                      | 0                       | 0          | 100.00 %     |
| `core/fs/adapters/storage.ahk`                          | 380     | 356    | 3          | 0                      | 0                       | 21         | 94.43 %      |
| `core/fs/engine/app_folders.ahk`                        | 21      | 21     | 0          | 0                      | 0                       | 0          | 100.00 %     |
| `core/fs/engine/sqlite3.ahk`                            | 740     | 687    | 8          | 0                      | 11                      | 34         | 93.85 %      |
| `core/lifecycle/driver_control.ahk`                     | 56      | 54     | 2          | 0                      | 0                       | 0          | 100.00 %     |
| `core/lifecycle/engine/boot.ahk`                        | 94      | 0      | 0          | 0                      | 0                       | 94         | -            |
| `core/lifecycle/engine/boot_hotkey_window.ahk`          | 56      | 56     | 0          | 0                      | 0                       | 0          | 100.00 %     |
| `core/lifecycle/engine/bundle.ahk`                      | 496     | 464    | 15         | 0                      | 4                       | 13         | 96.47 %      |
| `core/lifecycle/engine/bundle_receipt.ahk`              | 137     | 129    | 2          | 0                      | 0                       | 6          | 95.56 %      |
| `core/lifecycle/engine/dev_source.ahk`                  | 348     | 316    | 4          | 0                      | 2                       | 26         | 91.86 %      |
| `core/lifecycle/engine/driver_control.ahk`              | 1056    | 1015   | 34         | 0                      | 3                       | 4          | 99.32 %      |
| `core/lifecycle/engine/legacy_exe_rename.ahk`           | 318     | 301    | 3          | 0                      | 0                       | 14         | 95.56 %      |
| `core/lifecycle/engine/lifecycle.ahk`                   | 1738    | 0      | 0          | 0                      | 0                       | 1738       | -            |
| `core/lifecycle/engine/master_gates.ahk`                | 416     | 396    | 8          | 0                      | 0                       | 12         | 97.06 %      |
| `core/lifecycle/engine/reload/deferral.ahk`             | 63      | 53     | 3          | 0                      | 0                       | 7          | 88.33 %      |
| `core/lifecycle/engine/reload/handover.ahk`             | 202     | 191    | 2          | 0                      | 3                       | 6          | 95.50 %      |
| `core/lifecycle/engine/reload/prepared_files.ahk`       | 101     | 91     | 0          | 0                      | 0                       | 10         | 90.10 %      |
| `core/lifecycle/engine/reload/second_launch.ahk`        | 176     | 172    | 1          | 0                      | 0                       | 3          | 98.29 %      |
| `core/lifecycle/engine/reload/single_instance_gate.ahk` | 30      | 19     | 0          | 0                      | 0                       | 11         | 63.33 %      |
| `core/lifecycle/engine/reload/successor.ahk`            | 110     | 99     | 2          | 0                      | 7                       | 2          | 91.67 %      |
| `core/lifecycle/engine/reload/suspend_handoff.ahk`      | 304     | 291    | 3          | 0                      | 0                       | 10         | 96.68 %      |
| `core/lifecycle/engine/reload/take_over.ahk`            | 106     | 104    | 0          | 0                      | 0                       | 2          | 98.11 %      |
| `core/lifecycle/engine/reload/terminal_handoff.ahk`     | 1302    | 955    | 45         | 0                      | 239                     | 63         | 75.97 %      |
| `core/lifecycle/engine/shutdown/key_release.ahk`        | 93      | 92     | 0          | 0                      | 0                       | 1          | 98.92 %      |
| `core/lifecycle/engine/shutdown/quit_admission.ahk`     | 234     | 213    | 2          | 3                      | 0                       | 16         | 93.10 %      |
| `core/lifecycle/engine/shutdown/quit_confirmation.ahk`  | 84      | 76     | 0          | 0                      | 3                       | 5          | 90.48 %      |
| `core/lifecycle/engine/shutdown/uninstall.ahk`          | 415     | 369    | 15         | 0                      | 13                      | 18         | 92.25 %      |
| `core/lifecycle/engine/transition.ahk`                  | 198     | 132    | 0          | 0                      | 0                       | 66         | 66.67 %      |
| `core/lifecycle/engine/value_check.ahk`                 | 521     | 502    | 1          | 3                      | 0                       | 15         | 97.12 %      |
| `core/text/engine/json.ahk`                             | 1534    | 1254   | 30         | 0                      | 56                      | 194        | 83.38 %      |
| `core/text/engine/number.ahk`                           | 135     | 128    | 0          | 0                      | 1                       | 6          | 94.81 %      |
| `core/text/engine/source_text_codec.ahk`                | 204     | 175    | 0          | 4                      | 0                       | 25         | 87.75 %      |
| `core/text/engine/toml/config_loader.ahk`               | 1287    | 1137   | 15         | 0                      | 24                      | 111        | 89.39 %      |
| `core/text/engine/toml/config_snapshot.ahk`             | 647     | 473    | 13         | 0                      | 21                      | 140        | 74.61 %      |
| `core/text/engine/toml/document.ahk`                    | 2817    | 2419   | 63         | 0                      | 24                      | 311        | 87.84 %      |
| `core/text/engine/toml/helpers.ahk`                     | 1614    | 1353   | 22         | 0                      | 54                      | 185        | 84.99 %      |
| `core/text/engine/toml/inline_tables.ahk`               | 237     | 224    | 0          | 0                      | 0                       | 13         | 94.51 %      |
| `core/text/engine/toml/loader.ahk`                      | 1509    | 1240   | 27         | 4                      | 90                      | 148        | 83.94 %      |
| `core/text/engine/toml/refusals.ahk`                    | 54      | 47     | 0          | 0                      | 0                       | 7          | 87.04 %      |
| `core/text/engine/utils.ahk`                            | 547     | 511    | 17         | 0                      | 0                       | 19         | 96.42 %      |

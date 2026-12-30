# Mutation lot updater-windows: handover

Branch `mutation/updater-windows-fin`, on `dev` at `acfc93334a`. Scope:
`packages/services/updater/src/windows`, what `apps/ergoptia/src/windows/updater`
holds that is not a mounted copy, and `apps/ergoptia/src/windows/core/process`.
19 files. Lane `windows` (AutoHotkey under Wine), configurations
`tools/mutation/modules/updater-windows.mutation.json` and
`tools/mutation/modules/process-windows.mutation.json`.

## Command

```
node tools/mutation/run.cjs tools/mutation/modules/updater-windows.mutation.json \
  --file=<path of the source> --check-equivalents --rejudge-unnamed --workers=4 \
  --report=<file.json>
```

Without `--check-equivalents` the recorded equivalents are left out. No budget
for a final verdict.

## State on 29 December

Final runs of this branch, before the pause change below: `self_update`
(3,604 mutants, no survivor), `core` (3,600, one survivor since killed),
`update_check` (883, none), `session` (205, none), `release_install` (542, two
survivors whose code is gone), Versions window `changelog/init` (1,217, one
survivor recorded as an equivalent). The 81 timeouts of these files were planted
one by one with 200 s to answer: each test fails or never ends, none passes.

## To do

1. Measure again the files the pause change edited: `core`, `self_update`,
   `update_check`, `asset_signature`, `release_install`, `changelog`.
2. `lifecycle`, then `shell_runner` to its end.
3. A last run of the others: `curl_capture`, `download_window/init`,
   `config_backup`, `schedule`, `channels`, `minimum_system`, `uia_worker`,
   `program_providers`, `system_programs`.
4. A second reader for each equivalent recorded since: `changelog/init` line 190.

`updater-windows.survivors.tsv` still describes the runs before this branch; it
is written again with the last measures.

## An update during a pause

Decision of the maintainer: what the user asks for during a pause is done, on the
three systems. On Windows since `feat(updater): install during a pause`: an
install starts, goes on when a pause begins, and the new version starts paused.

To try on a real machine: an install during a pause from the menu row, the check
window, the Versions window and the prompt; a pause in the middle of a download;
the new version coming back paused, and the chord that resumes; a manual check
during a pause; an install that fails during a pause.

Known limits, read in the code and not tried: a failure during a pause is told in
a message box, since the window with Retry waits for the resume; the progress
window (`UpdateDownloadProgressWindow`, AI lot) holds its percentage and its
Cancel until the resume.

## Decisions taken

- No shipped code of the updater or of `core/process` is removed or simplified
  for a mutant (coordinator's rule): a survivor gets a test or a recorded reason.
- An equivalent names exactly one mutant (`occurrence` when lines look alike),
  with a reason written after a real input was tried.
- One product repair since: `98c50811e6`, a job task whose program cannot start
  logged a false first error about its output.
- `test_download_reentrancy_guard` was unstable because another test of the
  process left a recovery target or a held capture: repaired in `9bd031fd68`.

## Product work left

macOS, not established that a user can meet it:
`apps/ergoptia/src/macos/updater/ui/update_check.lua`, `M.open` (lines 241 to 243)
with `release_controller` (115) and `settle_retired_window` (132). An opening
asked while the former window is being taken apart is refused in silence and
not played again.

## Pitfalls

- A test belongs to the file that calls `Test(...)`: a wrapper defined in another
  file registers the test there, and a run of the new file alone skips it.
- A stopped AutoHotkey run can leave `.ergopti_native_retirement_child_*.ahk` in
  `apps/ergoptia/src/windows/tests`; `check-scans` then fails. Delete it.
- A push and a measure together slow each other; the push then leaves hundreds of
  AutoHotkey files unrun. Run those with
  `node tools/test/run-ahk-wine-suite.cjs --files=<list> --budget=5400`.
- `unit/ai/menu/test_build_submenu.ahk` starts a real probe of the local Ollama
  and can fail on a loaded machine; its repair is on `ai-windows-ui`.
- Merging the tool conflicts in `tools/data/check-scans.json`: keep this side and
  run `npm run record:check-scans`.
- The site counts tracked AutoHotkey files: run `npm run gen` after a new test.

## Verdict cache

`.mutation-cache` is not tracked and goes with the machine of this session.
Without it, a run judges everything again.

## Scores

| File                                                                    | Score at its last run | Open survivors | Not judged | Measure                                                                                                                       |
| ----------------------------------------------------------------------- | --------------------- | -------------- | ---------- | ----------------------------------------------------------------------------------------------------------------------------- |
| `packages/services/updater/src/windows/engine/minimum_system.ahk`       | 100.00 % of 56        | 0              | 0          | final run, equivalents checked; 0 equivalents, 0 timeouts                                                                     |
| `packages/services/updater/src/windows/engine/channels.ahk`             | 100.00 % of 325       | 0              | 0          | final run, equivalents checked; 0 equivalents, 4 timeouts                                                                     |
| `packages/services/updater/src/windows/engine/schedule.ahk`             | 100.00 % of 376       | 0              | 0          | final run, equivalents checked; 1 equivalents, 0 timeouts                                                                     |
| `packages/services/updater/src/windows/engine/asset_signature.ahk`      | 100.00 % of 441       | 0              | 0          | final run, equivalents checked; 0 equivalents, 0 timeouts                                                                     |
| `packages/services/updater/src/windows/engine/config_backup.ahk`        | 100.00 % of 615       | 0              | 0          | final run, equivalents checked; 8 equivalents, 1 timeouts                                                                     |
| `packages/services/updater/src/windows/engine/changelog.ahk`            | 100.00 % of 366       | 0              | 0          | final run, equivalents checked; 7 equivalents (report overwritten, figures from the log)                                      |
| `packages/services/updater/src/windows/engine/release_install.ahk`      | 99.80 % of 527        | 0              | 0          | final run; its survivor was recorded as an equivalent after it, not re-run; 19 equivalents, 0 timeouts                        |
| `packages/services/updater/src/windows/engine/core.ahk`                 | 99.97 % of 3599       | 1              | 0          | final run, equivalents checked; 115 equivalents, 6 timeouts                                                                   |
| `packages/services/updater/src/windows/engine/self_update.ahk`          | 100.00 % of 3606      | 0              | 0          | final run, equivalents checked, timeouts to check; 141 equivalents, 70 timeouts                                               |
| `packages/services/updater/src/windows/adapters/curl_capture.ahk`       | 100.00 % of 830       | 0              | 0          | final run, equivalents checked; 20 equivalents, 0 timeouts                                                                    |
| `apps/ergoptia/src/windows/updater/ui/download_window/init.ahk`         | 100.00 % of 571       | 0              | 0          | final run, equivalents checked; 29 equivalents, 0 timeouts                                                                    |
| `apps/ergoptia/src/windows/updater/ui/download_window/session.ahk`      | 99.48 % of 205        | 0              | 0          | final run; its survivor was recorded as an equivalent after it, not re-run; 12 equivalents, 0 timeouts                        |
| `apps/ergoptia/src/windows/updater/ui/changelog/init.ahk`               | -                     | 0              | about 90   | stopped part way with equivalents; verdicts in the cache; one survivor got its test                                           |
| `apps/ergoptia/src/windows/updater/ui/update_check.ahk`                 | 97.51 % of 883        | 7              | 0          | older run without its equivalents; 15 of its 22 survivors recorded since, 7 have a test not re-run; 0 equivalents, 0 timeouts |
| `apps/ergoptia/src/windows/core/process/adapters/system_programs.ahk`   | 100.00 % of 64        | 0              | 0          | final run, equivalents checked; 2 equivalents, 0 timeouts                                                                     |
| `apps/ergoptia/src/windows/core/process/adapters/program_providers.ahk` | 100.00 % of 431       | 0              | 0          | final run, equivalents checked; 17 equivalents, 3 timeouts                                                                    |
| `apps/ergoptia/src/windows/core/process/adapters/uia_worker.ahk`        | 100.00 % of 1135      | 0              | 0          | final run, equivalents checked; 58 equivalents, 1 timeouts                                                                    |
| `apps/ergoptia/src/windows/core/process/adapters/lifecycle.ahk`         | 99.62 % of 817        | 0              | 0          | final run; its 3 survivors got tests seen red on each, not re-run; 24 equivalents, 8 timeouts                                 |
| `apps/ergoptia/src/windows/core/process/adapters/shell_runner.ahk`      | - of 3917             | 0              | 113 + 255  | stopped twice: 113 unlisted and the 255 recorded equivalents have no final verdict; the others are in the cache               |

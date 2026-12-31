# Mutation lot updater-windows: finished

Branch `mutation/updater-windows-fin`, on `dev` at `acfc93334a`. Scope:
`packages/services/updater/src/windows`, what `apps/ergoptia/src/windows/updater`
holds that is not a mounted copy, and `apps/ergoptia/src/windows/core/process`.
19 files, seven of them measured on `mutation/updater-windows-b-fin`, whose page
`updater-windows-b.md` has their scores. Lane `windows` (AutoHotkey under Wine),
configurations
`tools/mutation/modules/updater-windows.mutation.json` and
`tools/mutation/modules/process-windows.mutation.json`.

## Command

```
node tools/mutation/run.cjs tools/mutation/modules/updater-windows.mutation.json \
  --file=<path of the source> --check-equivalents --rejudge-unnamed --prove-kept --workers=4 \
  --report=<file.json>
```

Without `--check-equivalents` the recorded equivalents are left out. No budget
for a final verdict.

## Result

Nine files measured on 30 and 31 December, 15,140 mutants: none survives, one is
not judged by the tool.

- **The one not judged**: `shell_runner.ahk` line 1503, `Offset += ...` made `-=`.
  The mutant writes in front of the environment block and ends the process before a
  test can report, so no named test kills it. It is the only row of
  `updater-windows.survivors.tsv`.
- **Kills kept from earlier runs, proved again alone** (`--prove-kept`): 10,827 to
  prove, 10,801 proved, 26 fell (25 in `self_update`, 1 in `shell_runner`). The 26
  were judged again and are killed. The kills of the four other files were judged
  anew in the same runs, so there was nothing to prove.
- **Timeouts**: each of the 84 was planted by hand and given time to answer. The
  test fails or never ends; none passes.
- **Equivalents**: 620, each naming one mutant with its own reason; the new ones
  were read by a second reader told to refute them.

## An update during a pause

Decision of the maintainer: what the user asks for during a pause is done, on the
three systems. On Windows since `feat(updater): install during a pause`: an
install starts, goes on when a pause begins, and the new version starts paused.

To try on a real machine, none of it was tried:

- an install during a pause, from the menu row, the check window, the Versions
  window and the prompt;
- a pause in the middle of a download;
- the new version coming back paused, and the chord that resumes;
- a manual check during a pause;
- an install that fails during a pause.

Known limits, read in the code and not tried: a failure during a pause is told in
a message box, since the window with Retry waits for the resume; the progress
window (`UpdateDownloadProgressWindow`, AI lot) holds its percentage and its
Cancel until the resume.

## Decisions taken

- No shipped code of the updater or of `core/process` is removed or simplified
  for a mutant (coordinator's rule): a survivor gets a test or a recorded reason.
- An equivalent names exactly one mutant (`occurrence` when lines look alike),
  with a reason written after a real input was tried.
- Product repairs of this lot, each with its test: a second click in the Versions
  window took the page messages of the running install (`acdbbef1b2`); a manual
  check during a pause was accepted and its request never left (`b0458cd056`); a
  canceled update without a record did not redraw the tray (`b6a704e1b4`); the
  exit record of a program could hold a time without its count (`c6344b9118`); a
  job task whose program cannot start logged a false first error (before this
  branch).
- `test_download_reentrancy_guard` was unstable because another test of the process
  left a recovery target or a held capture: repaired before this branch.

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

## Scores

Every file is at 100 %, equivalents judged again.

| File                                                               | Mutants | Killed | Timeout | Equivalent | Invalid | Kept kills to prove |
| ------------------------------------------------------------------ | ------: | -----: | ------: | ---------: | ------: | ------------------- |
| `packages/services/updater/src/windows/engine/asset_signature.ahk` |     443 |    443 |       0 |          0 |       0 | judged anew         |
| `packages/services/updater/src/windows/engine/release_install.ahk` |     542 |    523 |       0 |         19 |       0 | 202, 0 fell         |
| `packages/services/updater/src/windows/engine/core.ahk`            |   3,462 |  3,348 |       8 |        106 |       0 | 3,240, 0 fell       |
| `packages/services/updater/src/windows/engine/self_update.ahk`     |   3,597 |  3,394 |      59 |        138 |       6 | 2,926, 25 fell      |
| `apps/ergoptia/src/windows/updater/ui/download_window/session.ahk` |     205 |    192 |       0 |         13 |       0 | judged anew         |
| `apps/ergoptia/src/windows/updater/ui/changelog/init.ahk`          |   1,235 |  1,184 |       2 |         49 |       0 | judged anew         |
| `apps/ergoptia/src/windows/updater/ui/update_check.ahk`            |     896 |    881 |       0 |         15 |       0 | judged anew         |
| `apps/ergoptia/src/windows/core/process/adapters/lifecycle.ahk`    |     823 |    792 |       7 |         24 |       0 | 792, 0 fell         |
| `apps/ergoptia/src/windows/core/process/adapters/shell_runner.ahk` |   3,937 |  3,668 |       8 |        256 |       4 | 3,667, 1 fell       |
| Total                                                              |  15,140 | 14,425 |      84 |        620 |      10 | 10,827, 26 fell     |

Three files of `core/process/adapters` were finished before and are not part of
these runs: `system_programs` (100 % of 64), `program_providers` (100 % of 431) and
`uia_worker` (100 % of 1,135), equivalents judged again, without `--prove-kept`.

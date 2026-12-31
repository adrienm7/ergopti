# Repairs after the mutation lot updater-windows

Branch `mutation/repairs_updater`, from `mutation/updater-windows-fin` at `5fe74f4027`,
so on the layout before the folders were renamed. It repairs what `updater-windows.md`
saw and left.

## What was repaired

- **A failed install during a pause** (`dd7ed2049b`, Windows): the window with Retry opens
  while the driver is paused, and Retry installs again. The pause belongs to the request
  that asks (`IsCurrentFn`), no longer to the shared window: a request that waits for the
  end of a pause, as the test of an API key does, still waits.
- **The progress window during a pause** (`e10c259542`, Windows): the percentage moves and
  Cancel works for an update. A model download behaves as before.
- **`ShellRunner_Exec`** (`b4a6e38633`) had no production caller, and the natural end of an
  unassigned process could not be reached: both are removed with their tests and 13
  equivalents. Two more lines of `self_update.ahk` nothing could reach went the same way
  (`a085748395`).
- **Children of the native retirement tests** (`be6b27bffd`): they are fed on the standard
  input from a file of the temporary folder. A run that is stopped leaves nothing in
  `apps/ergoptia/src/windows/tests`.
- **Configurations that leave their tests out** (`9e0ac5906f`): `tools/mutation/uncovered-tests.cjs`,
  run by `tools/test/test-driver-mutation.cjs`, refuses a configuration that selects none of
  the tests of a package it mutates, or none of the tests that name a source. 13 were at
  fault and are widened.
- **Patterns of a configuration** (`ef6569f903`): the quick refusal that made this check
  affordable lost the files of a pattern whose braces compose a `..`. No configuration has
  one; the second reader of the equivalents found it.

macOS and Linux already let an update through a pause (`643f07e9ef` on `dev`): nothing to
repair there.

## The refused opening of the macOS check window

`M.open` of `updater/ui/update_check.lua` refuses while the former window is taken apart.
No user can meet it, so the code is unchanged:

- its only caller is the row of the menu (`updater/ui/menu_about.lua`), and a refused
  opening there still checks and answers with a notification (test
  `upx-001-check-without-window`): the click is never lost;
- the two flags that refuse are only up during synchronous calls (`setCallback(nil)`,
  `view:delete()`) or plain Lua, when Hammerspoon delivers no click;
- a window that keeps refusing to close is logged at each click.

## Scores

```
node tools/mutation/run.cjs tools/mutation/modules/<configuration>.mutation.json \
  --file=<path of the source> --prove-kept --check-equivalents --rejudge-unnamed --workers=4
```

The verdicts were judged anew, so `--prove-kept` had no kept kill to prove and none fell.

| Source                                                                  | Configuration               | Mutants | Killed | Timeout | Equivalent | Invalid |
| ----------------------------------------------------------------------- | --------------------------- | ------: | -----: | ------: | ---------: | ------: |
| `packages/services/ai/src/windows/engine/ollama/webview.ahk`            | `ai-windows-engine`         |     656 |    571 |      59 |         26 |       0 |
| `apps/ergoptia/src/windows/updater/ui/download_window/init.ahk`         | `updater-windows`           |     573 |    544 |       0 |         29 |       0 |
| `packages/services/updater/src/windows/engine/self_update.ahk`          | `updater-windows`           |   3,596 |  3,394 |      59 |        137 |       6 |
| `apps/ergoptia/src/windows/core/network/adapters/failure_host.ahk`      | `core-windows`              |     496 |    470 |       0 |         26 |       0 |
| `apps/ergoptia/src/windows/core/process/adapters/shell_runner.ahk`      | `process-windows`           |   3,870 |  3,613 |       8 |        243 |       6 |
| `apps/ergoptia/src/windows/core/process/adapters/system_programs.ahk`   | `process-windows`           |      64 |     62 |       0 |          2 |       0 |
| `apps/ergoptia/src/windows/core/process/adapters/program_providers.ahk` | `process-windows`           |     432 |    411 |       3 |         18 |       0 |
| `apps/ergoptia/src/windows/core/process/adapters/uia_worker.ahk`        | `process-windows`           |   1,141 |  1,083 |       0 |         58 |       0 |
| `tools/mutation/config.cjs`                                             | `tools-maintainer-mutation` |     131 |    126 |       0 |          5 |       0 |
| `tools/mutation/uncovered-tests.cjs`                                    | `tools-maintainer-mutation` |      85 |     85 |       0 |          0 |       0 |

Every file is at 100 %. A second reader told to refute them read the new equivalents. Three
facts for who measures these files again:

- the mutant `updater-windows` could not judge (`Offset += ...` made `-=` in
  `ShellRunner_BuildEnvironment`) is killed now, the script ending twice on it and never
  without it. It writes out of its buffer, so what fails differs from run to run: the test
  « a child's environment is the driver's » then reads as unstable, and is not;
- `test_clipboard_native_open_owner.ahk` is unstable under Wine and killed, twice in a row,
  a mutant it has nothing to do with. Its verdict was dropped from the cache and judged
  again: it is the equivalent recorded before;
- `--rejudge-doubtful` does nothing in the `windows` lane, whose kills are confirmed another
  way: a confirmed false kill leaves only with its row of `.mutation-cache`.

## For the join with the renamed folders

On `integration-20` (`d32a7a3616`) the new check refuses five more configurations:
`core-shared`, `core-windows-fs-text`, `core-windows-net-logger`, `core-windows-ui` and
`outside_lots_drivers`. Its message names the tests to add. `core-windows.mutation.json` is
deleted there: take the deletion. For `settings`, keep their `mutate` and these `tests`.

`_Updater_ReportSwapAttempts`, newer than this branch, has a line no test runs: the refusals
file that cannot be deleted.

## To try on a real machine

None of it was tried. Windows:

- an install that fails during a pause: the window with Retry opens, and Retry installs
  again; the same from the Versions window and after a failed check;
- the percentage and the Cancel of the progress window during a pause;
- the native retirement tests, whose children now read their script on the standard input;
- `unit/layouts/engine/registry/test_rows_policy.ahk`, which does not end under Wine in 300 s.

macOS and Linux: nothing new.

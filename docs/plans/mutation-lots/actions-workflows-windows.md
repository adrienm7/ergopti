# Mutation lot: actions-workflows-windows

Actions and workflows. Branch `mutation/actions-workflows-windows-fin`. Tests: windows. Rules: [README.md](README.md).

## Progress (29 December, 18:37 Paris)

16 of 24 files are judged by the final tool, one file at a time, with
`node tools/mutation/run.cjs tools/mutation/modules/actions-workflows-windows.mutation.json --file=<path> --rejudge-unnamed --workers=4`.
The mutants listed as equivalent were not run again by these runs: a score below counts them on their written reason.

| File                 | Mutants | Killed | Timeout | Invalid | Listed, not re-run | Survived | Score    |
| -------------------- | ------: | -----: | ------: | ------: | -----------------: | -------: | -------- |
| `actions`            |         |        |         |         |                    |          | to run   |
| `brightness`         |     102 |     95 |       0 |       0 |                  7 |        0 | 100.00 % |
| `editor_host`        |     490 |    480 |       0 |       0 |                 10 |        0 | 100.00 % |
| `effects`            |         |        |         |         |                    |          | to run   |
| `interpreter`        |     534 |    516 |       1 |       0 |                 17 |        0 | 100.00 % |
| `model`              |         |        |         |         |                    |          | to run   |
| `mouse_control`      |      72 |     59 |       0 |       1 |                  7 |        5 | 92.19 %  |
| `ocr_capture`        |     150 |    149 |       0 |       0 |                  1 |        0 | 100.00 % |
| `ocr_capture_action` |      43 |     43 |       0 |       0 |                  0 |        0 | 100.00 % |
| `open_target`        |         |        |         |         |                    |          | to run   |
| `power_actions`      |      57 |     54 |       0 |       1 |                  2 |        0 | 100.00 % |
| `program_actions`    |     533 |    486 |      13 |       2 |                 32 |        0 | 100.00 % |
| `program_providers`  |         |        |         |         |                    |          | to run   |
| `radio_actions`      |      37 |     35 |       0 |       1 |                  1 |        0 | 100.00 % |
| `runner`             |         |        |         |         |                    |          | to run   |
| `screen`             |     348 |    334 |       0 |       0 |                 14 |        0 | 100.00 % |
| `screen_brightness`  |     282 |    252 |       4 |       1 |                 25 |        0 | 100.00 % |
| `speech_actions`     |      56 |     53 |       0 |       0 |                  3 |        0 | 100.00 % |
| `step_value`         |      22 |     21 |       0 |       0 |                  1 |        0 | 100.00 % |
| `system_actions`     |         |        |         |         |                    |          | to run   |
| `take_note`          |     611 |    591 |       3 |       1 |                 16 |        0 | 100.00 % |
| `user_actions`       |         |        |         |         |                    |          | to run   |
| `win`                |     651 |    646 |       0 |       0 |                  5 |        0 | 100.00 % |
| `window_placement`   |     145 |    138 |       0 |       1 |                  6 |        0 | 100.00 % |

Code that runs as the script loads, which the runs before this one left out: 563 of its mutants were judged alone,
with the tests likeliest to kill them placed first and none removed. 552 were killed, 6 timed out, 5 were invalid and
none survived.

Under way, in this order:

1. the files marked « to run »;
2. the listed equivalents of code that runs at load: 43 judged alone against the whole suite, 23 in batches;
3. one last run of every file with `--check-equivalents`, the only one that proves the lot.

## To try on a real machine

Not tried: Wine cannot show these.

- `mouse_control.ahk` line 104 (three mutants): `GetPhysicalCursorPos` must fail.
- `mouse_control.ahk` lines 126-127 (two mutants): a monitor placed away from the origin.
- « New workflow… », then close the editor: the binding must not stay.
- A user command whose output is not in the OEM code page.

## Bugs fixed

Each has a test seen red first:

- a workflow screen without a poll interval raised « Item has no value » (`3ce93359e2`);
- a nested workflow that raised once it began was left running (`4dd8ac88e3`, shared Lua owner);
- earlier: `chcp` called without a path; the « New workflow… » binding kept after the editor closed; a step stopped while
  announced still performed; a port answering during the deadline's cancel let the run go on; an empty front-application
  name raised; keep-awake took `-1` for « no previous move »; an incomplete interpreter receipt accepted; a start that
  raises kept its listener and nested records.

## Seen, not fixed

- `runner.lua` (lot `actions-workflows-lua`), from reading only: a port that raises in a workflow started on its own
  leaves the run « running » until Escape, where Windows resets it.

## Files and number of mutants

The number of possible changes the tool listed in each file when the lot was cut.

| File                                                                        | Mutants |
| --------------------------------------------------------------------------- | ------: |
| `packages/features/actions/src/windows/engine/actions.ahk`                  |     998 |
| `packages/features/workflows/src/windows/engine/model.ahk`                  |     903 |
| `packages/features/actions/src/windows/engine/open_target.ahk`              |     902 |
| `packages/features/actions/catalog/platforms/windows/program_providers.ahk` |     876 |
| `packages/features/actions/src/windows/engine/user_actions.ahk`             |     862 |
| `packages/features/actions/src/windows/engine/system_actions.ahk`           |     738 |
| `packages/features/workflows/src/windows/engine/effects.ahk`                |     703 |
| `packages/features/workflows/src/windows/engine/runner.ahk`                 |     683 |
| `packages/features/actions/src/windows/engine/win.ahk`                      |     663 |
| `packages/features/actions/src/windows/engine/take_note.ahk`                |     611 |
| `packages/features/actions/src/windows/engine/program_actions.ahk`          |     534 |
| `packages/features/workflows/src/windows/engine/interpreter.ahk`            |     534 |
| `packages/features/workflows/src/windows/engine/editor_host.ahk`            |     479 |
| `packages/features/workflows/src/windows/engine/screen.ahk`                 |     348 |
| `packages/features/actions/src/windows/adapters/screen_brightness.ahk`      |     282 |
| `packages/features/actions/src/windows/engine/ocr_capture.ahk`              |     150 |
| `packages/features/actions/src/windows/engine/window_placement.ahk`         |     145 |
| `packages/features/actions/catalog/platforms/windows/brightness.ahk`        |     102 |
| `packages/features/actions/src/windows/engine/radio_actions.ahk`            |      95 |
| `packages/features/actions/src/windows/adapters/mouse_control.ahk`          |      72 |
| `packages/features/actions/src/windows/engine/power_actions.ahk`            |      57 |
| `packages/features/actions/src/windows/engine/speech_actions.ahk`           |      56 |
| `packages/features/actions/src/windows/engine/ocr_capture_action.ahk`       |      43 |
| `packages/features/workflows/src/windows/engine/step_value.ahk`             |      22 |

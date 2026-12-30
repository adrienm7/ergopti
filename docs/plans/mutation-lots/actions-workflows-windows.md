# Mutation lot: actions-workflows-windows

Actions and workflows. Branch `mutation/actions-workflows-windows-fin`. Tests: windows. Rules: [README.md](README.md).

## Progress (30 December 2026, 01:45 Paris)

24 of 24 files are judged by the final tool, one file at a time, with
`node tools/mutation/run.cjs tools/mutation/modules/actions-workflows-windows.mutation.json --file=<path> --rejudge-unnamed --workers=4`.
The mutants listed as equivalent were not run again by these runs: a score below counts them on their written reason.

| File                 | Mutants | Killed | Timeout | Invalid | Listed, not re-run | Survived | Score    |
| -------------------- | ------: | -----: | ------: | ------: | -----------------: | -------: | -------- |
| `actions`            |    1020 |    993 |       0 |       2 |                 25 |        0 | 100.00 % |
| `brightness`         |     102 |     95 |       0 |       0 |                  7 |        0 | 100.00 % |
| `editor_host`        |     506 |    496 |       0 |       0 |                 10 |        0 | 100.00 % |
| `effects`            |     726 |    702 |       5 |       3 |                 16 |        0 | 100.00 % |
| `interpreter`        |     540 |    522 |       1 |       0 |                 17 |        0 | 100.00 % |
| `model`              |     922 |    890 |       7 |       0 |                 25 |        0 | 100.00 % |
| `mouse_control`      |      72 |     59 |       0 |       1 |                  7 |        5 | 92.19 %  |
| `ocr_capture`        |     151 |    150 |       0 |       0 |                  1 |        0 | 100.00 % |
| `ocr_capture_action` |      46 |     46 |       0 |       0 |                  0 |        0 | 100.00 % |
| `open_target`        |     881 |    860 |      14 |       1 |                  6 |        0 | 100.00 % |
| `power_actions`      |      57 |     54 |       0 |       1 |                  2 |        0 | 100.00 % |
| `program_actions`    |     540 |    493 |      13 |       2 |                 32 |        0 | 100.00 % |
| `program_providers`  |     883 |    842 |       5 |       0 |                 36 |        0 | 100.00 % |
| `radio_actions`      |      37 |     35 |       0 |       1 |                  1 |        0 | 100.00 % |
| `runner`             |     710 |    673 |       5 |       0 |                 32 |        0 | 100.00 % |
| `screen`             |     349 |    335 |       0 |       0 |                 14 |        0 | 100.00 % |
| `screen_brightness`  |     284 |    254 |       4 |       1 |                 25 |        0 | 100.00 % |
| `speech_actions`     |      56 |     53 |       0 |       0 |                  3 |        0 | 100.00 % |
| `step_value`         |      22 |     21 |       0 |       0 |                  1 |        0 | 100.00 % |
| `system_actions`     |     740 |    714 |       0 |       0 |                 26 |        0 | 100.00 % |
| `take_note`          |     622 |    601 |       3 |       1 |                 17 |        0 | 100.00 % |
| `user_actions`       |     869 |    840 |       2 |       1 |                 26 |        0 | 100.00 % |
| `win`                |     653 |    648 |       0 |       0 |                  5 |        0 | 100.00 % |
| `window_placement`   |     145 |    138 |       0 |       1 |                  6 |        0 | 100.00 % |

Code that runs as the script loads, which the runs before this one left out: 563 of its mutants were judged alone,
with the tests likeliest to kill them placed first and none removed. 552 were killed, 6 timed out, 5 were invalid and
none survived.

The list is the one of the repaired lister ([statement-hole.md](statement-hole.md)): its new mutants are judged like
the others, by two new tests (a clipboard another window holds, a deadline that has already fired) and three new written reasons.

Under way, in this order:

1. the listed equivalents of code that runs at load, judged alone or in batches against the whole suite;
2. one last run of every file with `--check-equivalents`, the only one that proves the lot.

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

# Mutation lot: actions-workflows-windows

Actions and workflows. Branch `mutation/actions-workflows-windows-fin`. Tests: windows. Rules: [README.md](README.md).

## Progress (30 December 2026, 22:30 Paris)

All 24 files are judged over the 10,933 mutants of the repaired lister ([statement-hole.md](statement-hole.md)): 10,516 are
killed, 338 equivalent, 59 time out, 15 are invalid and 5 survive. Only those 5 are open, and Wine cannot judge them. The
listed equivalents were judged again with the others:

`node tools/mutation/run.cjs tools/mutation/modules/actions-workflows-windows.mutation.json --prove-kept --rejudge-unnamed --check-equivalents --workers=4`

| File                 | Mutants | Killed | Timeout | Invalid | Equivalent | Survived | Score    |
| -------------------- | ------: | -----: | ------: | ------: | ---------: | -------: | -------- |
| `actions`            |    1020 |    993 |       0 |       2 |         25 |        0 | 100.00 % |
| `brightness`         |     102 |     95 |       0 |       0 |          7 |        0 | 100.00 % |
| `editor_host`        |     506 |    496 |       0 |       0 |         10 |        0 | 100.00 % |
| `effects`            |     726 |    702 |       5 |       3 |         16 |        0 | 100.00 % |
| `interpreter`        |     540 |    522 |       1 |       0 |         17 |        0 | 100.00 % |
| `model`              |     922 |    890 |       7 |       0 |         25 |        0 | 100.00 % |
| `mouse_control`      |      72 |     59 |       0 |       1 |          7 |        5 | 92.19 %  |
| `ocr_capture`        |     151 |    150 |       0 |       0 |          1 |        0 | 100.00 % |
| `ocr_capture_action` |      46 |     46 |       0 |       0 |          0 |        0 | 100.00 % |
| `open_target`        |     881 |    860 |      14 |       1 |          6 |        0 | 100.00 % |
| `power_actions`      |      57 |     54 |       0 |       1 |          2 |        0 | 100.00 % |
| `program_actions`    |     540 |    493 |      13 |       2 |         32 |        0 | 100.00 % |
| `program_providers`  |     883 |    842 |       5 |       0 |         36 |        0 | 100.00 % |
| `radio_actions`      |      37 |     35 |       0 |       1 |          1 |        0 | 100.00 % |
| `runner`             |     710 |    673 |       5 |       0 |         32 |        0 | 100.00 % |
| `screen`             |     349 |    335 |       0 |       0 |         14 |        0 | 100.00 % |
| `screen_brightness`  |     284 |    254 |       4 |       1 |         25 |        0 | 100.00 % |
| `speech_actions`     |      56 |     53 |       0 |       0 |          3 |        0 | 100.00 % |
| `step_value`         |      22 |     21 |       0 |       0 |          1 |        0 | 100.00 % |
| `system_actions`     |     740 |    714 |       0 |       0 |         26 |        0 | 100.00 % |
| `take_note`          |     622 |    601 |       3 |       1 |         17 |        0 | 100.00 % |
| `user_actions`       |     869 |    840 |       2 |       1 |         26 |        0 | 100.00 % |
| `win`                |     653 |    648 |       0 |       0 |          5 |        0 | 100.00 % |
| `window_placement`   |     145 |    140 |       0 |       1 |          4 |        0 | 100.00 % |

`--prove-kept` ran the test of each of the 10,516 kills once more, alone with its mutant: 10,504 held and 12 fell. A test
killed each of those 12 again, the last one (`editor_host.ahk` line 230) in a second run of its file alone.

Tests run 5,468 of the 5,471 lines of these files. The other three:

- `mouse_control.ahk` lines 91 and 104: Windows must refuse to give the pointer's position (see below);
- `take_note.ahk` line 98, which `test_takenote_window_closed.ahk` has run since that measure.

That last test is not in the configuration on purpose. The equivalents of code that runs at load are judged by every
selected test, so one more file throws away about ten hours of verdicts, and `take_note.ahk` has no survivor.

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

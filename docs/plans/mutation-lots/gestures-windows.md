# Mutation lot: gestures-windows

Gestures, screenshots, their settings. Branch `mutation/gestures-keyboard-windows-fin`. Tests: windows, under Wine. Rules: [README.md](README.md).

**Finished: no mutant of this lot is left alive or unreached.** The TSV beside this page holds only its header.

## Scores

`node tools/mutation/run.cjs <configuration> --file=<file> --quick --mutant-budget=60 --check-equivalents --rejudge-unnamed`, with the configurations of the three Windows lots (gestures, keyboard, shortcuts, whose test lists are the same) put together outside the checkout, so one coverage pass serves the three.

| File                        | Mutants | Killed | Timeout | Invalid | Equivalent |    Score | Judged      |
| --------------------------- | ------: | -----: | ------: | ------: | ---------: | -------: | ----------- |
| `engine/config.ahk`         |    1749 |   1653 |       8 |       0 |         88 | 100.00 % | 29 December |
| `adapters/screenshots.ahk`  |    1564 |   1407 |      22 |      12 |        123 | 100.00 % | 29 December |
| `adapters/window_cycle.ahk` |     289 |    278 |       0 |       0 |         11 | 100.00 % | 29 December |
| `engine/init.ahk`           |     229 |    221 |       3 |       1 |          4 | 100.00 % | 29 December |

The twelve other files (`constants`, `terminal_chords`, `incremental`, `direction`, `incremental_tracker`, `virtual_desktops`, `click`, `touchpad_hid`, `raw_touchpad`, `touchpad_registry`, and `gestures/ui/menu/gestures.ahk`, `gestures/ui/conflicts.ahk`) were judged at 100 % on 28 December with the same tool.

Paths are below `packages/features/gestures/src/windows/`, or below `apps/ergoptia/src/windows/` when they start with `gestures/`.

**Code that runs as the script loads.** A `--quick` run never gives such a mutant the tests that only load the file, whatever its budget: it stays « not judged ». Those of `init.ahk` were judged by a second run without `--quick`, `--mutant-budget` or `--check-equivalents`, which found a killer for each but the listed equivalents.

## What the second judgment changed

- The entries of `screenshots.ahk` were read again by readers told to refute them. Sixteen were not equivalent: the retries of a file still held by another program, the refusals, the first numbers of a new driver. `test_screenshots_retries.ahk` and `test_screenshots_interrupts.ahk` hold them now. One entry of `config.ahk` fell the same way (`test_assignment_lock.ahk`).
- The eight mutants once left for a real Windows are killed here: seven in `GestureScreenshotRegion` (a capture ended as it is published, `test_screenshots_interrupts.ahk`) and the module argument of the window hook in `init.ahk` (`test_gesture_boot.ahk`, which checks the whole request).
- The PowerShell restart worker of `config.ahk` is killed under Wine. Nothing of this lot waits for a real Windows.
- Every entry names one mutant: `node tools/mutation/broad-equivalents.cjs tools/mutation/modules/gestures-windows.mutation.json` lists nothing.

## Seen and left as it is

- Dead writes of `screenshots.ahk` that nothing reads, listed as equivalents: `cleanup_done`, `cancel_reason`, `termination_failed` and the `epoch` of a direct capture. Removing them would remove their entries too.
- A direct path outside the screenshots folder is not refused, though the first plan of this page asked for it: the code has no such rule.

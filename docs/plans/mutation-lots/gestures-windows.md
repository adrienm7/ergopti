# Mutation lot: gestures-windows

Gestures, screenshots, their settings. Branch `mutation/gestures-keyboard-windows-fin`. Tests: windows, under Wine. Rules: [README.md](README.md).

**Finished: no mutant of this lot is left alive, unreached or not judged.** The whole configuration was judged on 29 and 30 December. The TSV beside this page holds only its header.

## Scores

`node tools/mutation/run.cjs <configuration> --file=<file> --quick --mutant-budget=60 --check-equivalents --rejudge-unnamed`, with the configurations of the three Windows lots (gestures, keyboard, shortcuts, whose test lists are the same) put together outside the checkout, so one coverage pass serves the three. The list of mutants is the one of the tool repaired on 29 December ([statement-hole.md](statement-hole.md)), and the total is the number the tool lists for the configuration.

| File                             |  Mutants |   Killed | Timeout | Invalid | Equivalent |        Score | Judged      |
| -------------------------------- | -------: | -------: | ------: | ------: | ---------: | -----------: | ----------- |
| `gestures/ui/conflicts.ahk`      |      199 |      182 |       0 |       0 |         17 |     100.00 % | 30 December |
| `gestures/ui/menu/gestures.ahk`  |      315 |      303 |       0 |       0 |         12 |     100.00 % | 30 December |
| `adapters/raw_touchpad.ahk`      |      453 |      439 |       0 |       0 |         14 |     100.00 % | 30 December |
| `adapters/screenshots.ahk`       |     1568 |     1410 |      22 |      13 |        123 |     100.00 % | 29 December |
| `adapters/touchpad_hid.ahk`      |      450 |      426 |       0 |       0 |         24 |     100.00 % | 30 December |
| `adapters/touchpad_registry.ahk` |      526 |      509 |       3 |       0 |         14 |     100.00 % | 30 December |
| `adapters/virtual_desktops.ahk`  |      218 |      214 |       0 |       1 |          3 |     100.00 % | 30 December |
| `adapters/window_cycle.ahk`      |      290 |      279 |       0 |       0 |         11 |     100.00 % | 29 December |
| `engine/click.ahk`               |      321 |      311 |       0 |       0 |         10 |     100.00 % | 30 December |
| `engine/config.ahk`              |     1767 |     1669 |       9 |       0 |         89 |     100.00 % | 29 December |
| `engine/constants.ahk`           |       36 |       36 |       0 |       0 |          0 |     100.00 % | 30 December |
| `engine/direction.ahk`           |      181 |      180 |       0 |       0 |          1 |     100.00 % | 30 December |
| `engine/incremental.ahk`         |       52 |       51 |       0 |       0 |          1 |     100.00 % | 30 December |
| `engine/incremental_tracker.ahk` |      206 |      187 |       0 |       0 |         19 |     100.00 % | 30 December |
| `engine/init.ahk`                |      236 |      227 |       4 |       1 |          4 |     100.00 % | 29 December |
| `engine/terminal_chords.ahk`     |       56 |       56 |       0 |       0 |          0 |     100.00 % | 30 December |
| **Total**                        | **6874** | **6479** |  **38** |  **15** |    **342** | **100.00 %** |             |

Paths are below `packages/features/gestures/src/windows/`, or below `apps/ergoptia/src/windows/` when they start with `gestures/`.

**Code that runs as the script loads.** A `--quick` run never gives such a mutant the tests that only load the file, whatever its budget: it stays « not judged ». Those of `init.ahk`, `click.ahk` and `touchpad_hid.ahk` were judged by a second run without `--quick`, `--mutant-budget` or `--check-equivalents`, which found a killer for each but the listed equivalents.

The listed equivalents were tried again on 29 or 30 December and none was killed. A quick run cannot judge the few that only run as the script loads; two of `init.ahk` were tried by the complete run, which left them alive as their entries say.

## What the second judgment changed

- The entries of `screenshots.ahk` were read again by readers told to refute them. Sixteen were not equivalent: the retries of a file still held by another program, the refusals, the first numbers of a new driver. `test_screenshots_retries.ahk` and `test_screenshots_interrupts.ahk` hold them now. One entry of `config.ahk` fell the same way (`test_assignment_lock.ahk`).
- The eight mutants once left for a real Windows are killed here: seven in `GestureScreenshotRegion` (a capture ended as it is published, `test_screenshots_interrupts.ahk`) and the module argument of the window hook in `init.ahk` (`test_gesture_boot.ahk`, which checks the whole request).
- The PowerShell restart worker of `config.ahk` is killed under Wine. Nothing of this lot waits for a real Windows.
- Every entry names one mutant: `node tools/mutation/broad-equivalents.cjs tools/mutation/modules/gestures-windows.mutation.json` lists nothing.

## Seen and left as it is

- Dead writes of `screenshots.ahk` that nothing reads, listed as equivalents: `cleanup_done`, `cancel_reason`, `termination_failed` and the `epoch` of a direct capture. Removing them would remove their entries too.
- A direct path outside the screenshots folder is not refused, though the first plan of this page asked for it: the code has no such rule.

# Mutation lot: gestures-windows

Gestures, screenshots, their settings. Branch `mutation/gestures-keyboard-windows-fin`. Tests: windows, under Wine. Rules: [README.md](README.md).

**Finished on 30 December, then judged again from nothing: that second judgment is not finished (next section).** The whole configuration was judged on 29 and 30 December. The TSV beside this page holds only its header.

## Judged again from nothing (31 December)

The scores further down predate the confirmation of each kill in a fresh process. Branch `mutation/proof_windows_gestures` judges every mutant again without any kept verdict. **Not finished: see « Open ».**

| File                             |  Mutants |   Killed | Timeout | Invalid | Equivalent |  Open | Load-time equivalents to judge |
| -------------------------------- | -------: | -------: | ------: | ------: | ---------: | ----: | -----------------------------: |
| `adapters/raw_touchpad.ahk`      |      453 |      439 |       0 |       0 |         13 |     0 |                              1 |
| `adapters/screenshots.ahk`       |     1559 |     1403 |      30 |      11 |        100 |     1 |                             14 |
| `adapters/touchpad_hid.ahk`      |      450 |      426 |       0 |       0 |         24 |     0 |                              0 |
| `adapters/touchpad_registry.ahk` |      526 |      509 |       3 |       0 |         14 |     0 |                              0 |
| `adapters/virtual_desktops.ahk`  |      218 |      214 |       0 |       1 |          3 |     0 |                              0 |
| `adapters/window_cycle.ahk`      |      290 |      249 |      29 |       1 |         11 |     0 |                              0 |
| `engine/click.ahk`               |      321 |      311 |       0 |       0 |         10 |     0 |                              0 |
| `engine/constants.ahk`           |       36 |       36 |       0 |       0 |          0 |     0 |                              0 |
| `engine/direction.ahk`           |      181 |      180 |       0 |       0 |          1 |     0 |                              0 |
| `engine/incremental.ahk`         |       52 |       51 |       0 |       0 |          1 |     0 |                              0 |
| `engine/incremental_tracker.ahk` |      206 |      187 |       0 |       0 |         19 |     0 |                              0 |
| `engine/init.ahk`                |      236 |      226 |       5 |       1 |          2 |     0 |                              2 |
| `engine/terminal_chords.ahk`     |       56 |       56 |       0 |       0 |          0 |     0 |                              0 |
| `engine/worker_claim.ahk`        |       19 |       18 |       0 |       0 |          1 |     0 |                              0 |
| `gestures/ui/conflicts.ahk`      |      199 |      182 |       0 |       0 |         17 |     0 |                              0 |
| `gestures/ui/menu/gestures.ahk`  |      315 |      303 |       0 |       0 |         12 |     0 |                              0 |
| **Total**                        | **5117** | **4790** |  **67** |  **14** |    **228** | **1** |                         **17** |

Every kill counted as « killed » names its test and was confirmed. An equivalent counted here was tried again and survived.

### Open

- The load-time equivalents of the last column: code that runs as the script loads, so each meets the whole suite (6,112 tests, 27 minutes). None was judged to its end yet. The command below judges them.
- `engine/config.ahk` (1,764 mutants, 16 of them load-time equivalents): not measured yet. The command below judges it.
- `adapters/screenshots.ahk` line 802, `!Ok` to `(true)`: not judged. « screenshots region save: the clipboard is held until the copy is reported » failed with it, then not at its replay. The command judges it again.
- `adapters/touchpad_registry.ahk`, `gestures/ui/conflicts.ahk` and `gestures/ui/menu/gestures.ahk` differ on `integration-23`: judge them again once this branch is joined to it.

### Resume

`docs/plans/mutation-lots/proof_windows_gestures.verdicts.jsonl.gz` holds the verdicts, on the last commit of the branch only. From the root of that checkout:

```bash
mkdir -p .mutation-cache
name=$(node -p 'require("node:crypto").createHash("sha256").update("tools/mutation/modules/gestures-windows.mutation.json").digest("hex").slice(0, 16)')
gzip -dc docs/plans/mutation-lots/proof_windows_gestures.verdicts.jsonl.gz > .mutation-cache/$name.jsonl
node tools/mutation/run.cjs tools/mutation/modules/gestures-windows.mutation.json --rejudge-unnamed --check-equivalents --workers=4 --report=<outside the checkout>
```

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

- A direct path outside the screenshots folder is not refused, though the first plan of this page asked for it: the code has no such rule.

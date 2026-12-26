# Mutation lot: tap-hold-windows

Tap-hold engine, its settings writer and menus. Branch `mutation/tap-hold-windows`. Tests: windows. Rules: [README.md](README.md).

## Work to do

Measurement under way: the files not in the table are still running. The list below comes from the coverage of the 469 unit test files of the configuration (which functions any of them enters); meta tests judge no mutant in this lane.

| File                        | Mutants |  Score | Survived | No test reaches | Not judged |
| --------------------------- | ------: | -----: | -------: | --------------: | ---------: |
| `engine/writer.ahk`         |    2471 | 71.5 % |      530 |              80 |        312 |
| `engine/tap_dance.ahk`      |    1076 | 59.2 % |      405 |              28 |          0 |
| `engine/home_row.ahk`       |     655 | 58.5 % |      211 |              59 |          1 |
| `engine/roll.ahk`           |     590 | 64.4 % |      155 |              45 |         27 |
| `engine/home_row_input.ahk` |     482 | 71.1 % |      121 |              16 |          2 |
| `engine/migration.ahk`      |     556 | 79.5 % |      110 |               0 |         17 |

### What no unit test enters

| File                        | Never entered by a unit test                                                                                                                                                                                     |
| --------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `engine/writer.ahk`         | `WriteTapDanceSlot`, `_TH_BuildTapDanceCandidate`, `WriteTapHoldBatch` (no-op stub); `_TH_BuildKeyDefs`, `_TH_BuildHoldOptions`, `_TH_EnumerateHoldModifierCombos` run only as the script loads                  |
| `engine/tap_dance.ahk`      | `TapDanceShape.IsDance`, `_TapDanceReadPressTouched` (another key, click or wheel during the press), `_TapDanceJudgeActivity`                                                                                    |
| `engine/roll.ahk`           | `TapHoldOwnHoldModifier`, `TapHoldOwnHoldLayer`, `_TapHoldRollOwnModifier`, `_TapHoldRollOwnLayer` (the entry points of a typing key's hold); `_TapHoldReadRollKeys` runs only as the script loads               |
| `engine/home_row.ahk`       | `_StartOneShot` (one-shot modifier on the layer), `Forget` (suspend), `Reconcile` (a release the lock screen took)                                                                                               |
| `engine/home_row_input.ahk` | `_HomeRowPressOwned`, `_HomeRowReleaseOwned` (Alt and Win release masked so no menu opens), `_HomeRowStillHeld`, `_HomeRowReport`                                                                                |
| `ui/menu_taphold.ahk`       | `_TH_ResetAllToDefaults`, `_TH_DisableAll`, `_TH_ApplyTap`, `_TH_ApplyDanceSlot`, `_TH_NoneHoldOpt`, the `Call` of the disable, tap picker, dance picker, delay picker, global delay and delay reset row classes |
| `ui/home_row_window.ahk`    | `HomeRowWindow_Open`, `_HomeRowWindowPush`, `HomeRowWindow_Deliver`, `_HomeRowWindowFingering`                                                                                                                   |

`roll_keys.ahk` is a block of static hotkeys with two mutants: no test file includes it, by design.

`tests/meta/keyboard/tap_hold/test_corpus_home_row.ahk` and `test_corpus_tap_dance.ahk` replay the shared corpora through `HomeRowMachine` and the tap-dance machine, but the lane takes unit tests only: a unit file replaying the same corpora is the cheapest way to hold those two machines.

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                                             | Mutants |
| -------------------------------------------------------------------------------- | ------: |
| `packages/features/tap-hold/src/windows/engine/writer.ahk`                       |    2471 |
| `packages/features/tap-hold/src/windows/engine/loader.ahk`                       |    1099 |
| `packages/features/tap-hold/src/windows/engine/tap_dance.ahk`                    |    1076 |
| `apps/ergoptia/src/windows/tap_hold/ui/menu_taphold.ahk`                         |     949 |
| `packages/features/tap-hold/src/windows/engine/home_row.ahk`                     |     655 |
| `packages/features/tap-hold/src/windows/engine/roll.ahk`                         |     590 |
| `packages/features/tap-hold/src/windows/engine/migration.ahk`                    |     556 |
| `packages/features/tap-hold/src/windows/engine/home_row_input.ahk`               |     482 |
| `packages/features/tap-hold/src/windows/shared/buffered_data_snapshot_owner.ahk` |     461 |
| `apps/ergoptia/src/windows/tap_hold/ui/home_row_window.ahk`                      |     376 |
| `packages/features/tap-hold/src/windows/engine/home_row_settings.ahk`            |     241 |
| `packages/features/tap-hold/src/windows/engine/roll_keys.ahk`                    |       2 |

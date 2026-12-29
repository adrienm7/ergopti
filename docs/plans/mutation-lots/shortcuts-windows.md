# Mutation lot: shortcuts-windows

Shortcuts, key sequences, automatic clicks and their windows. Branch `mutation/gestures-keyboard-windows-fin`. Tests: windows, under Wine. Rules: [README.md](README.md).

**Finished: no mutant of this lot is left alive, unreached or not judged.**

## Scores

`node tools/mutation/run.cjs <configuration> --file=<file> --quick --mutant-budget=60 --check-equivalents --rejudge-unnamed`. « Killed » counts the timeouts too; changes that do not compile are left out.

| File                                                                           | Killed | Equivalent |    Score | Judged      |
| ------------------------------------------------------------------------------ | -----: | ---------: | -------: | ----------- |
| `apps/ergoptia/src/windows/shortcuts/ui/action_picker/init.ahk`                |    116 |          5 | 100.00 % | 27 December |
| `apps/ergoptia/src/windows/shortcuts/ui/action_picker_webview.ahk`             |   1261 |         44 | 100.00 % | 29 December |
| `apps/ergoptia/src/windows/shortcuts/ui/menu/shortcuts.ahk`                    |    726 |         31 | 100.00 % | 27 December |
| `apps/ergoptia/src/windows/shortcuts/ui/sequences_editor.ahk`                  |    723 |         20 | 100.00 % | 27 December |
| `packages/features/shortcuts/src/windows/engine/auto_click.ahk`                |    297 |         12 | 100.00 % | 27 December |
| `packages/features/shortcuts/src/windows/engine/auto_click_matcher.ahk`        |    852 |         13 | 100.00 % | 27 December |
| `packages/features/shortcuts/src/windows/engine/auto_click_policy.ahk`         |    151 |          1 | 100.00 % | 27 December |
| `packages/features/shortcuts/src/windows/engine/auto_click_session.ahk`        |    212 |          0 | 100.00 % | 27 December |
| `packages/features/shortcuts/src/windows/engine/keep_awake_library_window.ahk` |    483 |         16 | 100.00 % | 27 December |
| `packages/features/shortcuts/src/windows/engine/keep_awake_presets.ahk`        |    560 |         15 | 100.00 % | 27 December |
| `packages/features/shortcuts/src/windows/engine/physical_delivery.ahk`         |    583 |         21 | 100.00 % | 27 December |
| `packages/features/shortcuts/src/windows/engine/physical_slots.ahk`            |    242 |         17 | 100.00 % | 27 December |
| `packages/features/shortcuts/src/windows/engine/sequences/engine.ahk`          |   1043 |         22 | 100.00 % | 27 December |
| `packages/features/shortcuts/src/windows/engine/sequences/layout_switch.ahk`   |     43 |          2 | 100.00 % | 27 December |
| `packages/features/shortcuts/src/windows/engine/sequences/listing.ahk`         |    115 |          0 | 100.00 % | 27 December |
| `packages/features/shortcuts/src/windows/engine/sequences/release_chord.ahk`   |     58 |          3 | 100.00 % | 27 December |
| `packages/features/shortcuts/src/windows/engine/sequences/release_runtime.ahk` |     95 |          3 | 100.00 % | 27 December |
| `packages/features/shortcuts/src/windows/engine/sequences/runtime.ahk`         |    836 |         22 | 100.00 % | 29 December |
| `packages/features/shortcuts/src/windows/engine/text_target.ahk`               |    289 |         21 | 100.00 % | 27 December |
| `packages/features/shortcuts/src/windows/engine/timed_pause.ahk`               |     66 |         11 | 100.00 % | 27 December |
| `packages/features/shortcuts/src/windows/engine/utils.ahk`                     |     14 |          0 | 100.00 % | 27 December |
| `packages/features/shortcuts/src/windows/shared/star_slot.ahk`                 |    283 |         18 | 100.00 % | 27 December |

`shortcuts.ahk` (includes) and `engine/tap_keys.ahk` (hotkeys without a function) hold nothing the tool changes. The files judged on 27 December have not changed since.

## Bug fixed on the way

A pause that came while a sequence waited for its next key left the keyboard captured: every key went through the driver, was swallowed and typed again, and a first tap held back was typed after the resume. The pause now ends the wait and gives the keyboard back (`engine/sequences/runtime.ahk`, tests in `test_sequences_watch_pause.ahk`). macOS and Linux do not share it: by reading, their first key while inactive cancels the wait, and their timers still expire.

A modifier let go while the driver is paused stayed held in an older report. It was already fixed when this lot was judged again, with its tests in the same file.

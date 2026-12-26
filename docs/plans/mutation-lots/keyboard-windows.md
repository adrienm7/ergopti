# Mutation lot: keyboard-windows

Keys, combinations, layers, Caps Word, wrapping symbols. Branch `mutation/keyboard-windows`. Tests: windows. Rules: [README.md](README.md).

## Work to do

Not measured yet: the measuring session of this lot fills this section.

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                                                | Mutants |
| ----------------------------------------------------------------------------------- | ------: |
| `packages/features/keyboard/src/windows/engine/keys/constants.ahk`                  |    2364 |
| `packages/features/keyboard/src/windows/engine/keys/combinations.ahk`               |    2114 |
| `packages/features/keyboard/src/windows/engine/wrap_symbols_config.ahk`             |    1323 |
| `packages/features/keyboard/src/windows/engine/layers/loader.ahk`                   |    1110 |
| `packages/features/keyboard/src/windows/engine/star_slot.ahk`                       |    1056 |
| `packages/features/keyboard/src/windows/shortcuts/capsword_auto_off.ahk`            |     804 |
| `packages/features/keyboard/src/windows/engine/suppressive_inputhook_ownership.ahk` |     455 |
| `packages/features/keyboard/src/windows/engine/layers/nav_layer_table.ahk`          |     322 |
| `apps/ergoptia/src/windows/keyboard/ui/keyboard_map_window.ahk`                     |     298 |
| `packages/features/keyboard/src/windows/engine/layers/nav_layer_helpers.ahk`        |     294 |
| `packages/features/keyboard/src/windows/engine/keyboard_map.ahk`                    |     289 |
| `packages/features/keyboard/src/windows/engine/keys/altgr_family.ahk`               |     221 |
| `packages/features/keyboard/src/windows/engine/tap_keys.ahk`                        |     221 |
| `packages/features/keyboard/src/windows/engine/layers/chord.ahk`                    |     212 |
| `packages/features/keyboard/src/windows/engine/layers/nav_layer_save.ahk`           |     211 |
| `packages/features/keyboard/src/windows/engine/keys/lalt.ahk`                       |     201 |
| `packages/features/keyboard/src/windows/engine/keys/rctrl.ahk`                      |     176 |
| `packages/features/keyboard/src/windows/engine/one_shot_shift.ahk`                  |     172 |
| `packages/features/keyboard/src/windows/engine/slot_roles.ahk`                      |     148 |
| `packages/features/keyboard/src/windows/engine/keys/lshift_lctrl.ahk`               |     136 |
| `packages/features/keyboard/src/windows/engine/layers/sticky_modifiers.ahk`         |     134 |
| `packages/features/keyboard/src/windows/engine/keys/tab.ahk`                        |     124 |
| `packages/features/keyboard/src/windows/engine/keys/space.ahk`                      |     111 |
| `packages/features/keyboard/src/windows/engine/keys/copilot/copilot_chord.ahk`      |     106 |
| `packages/features/keyboard/src/windows/engine/multi_tap.ahk`                       |     101 |
| `packages/features/keyboard/src/windows/shortcuts/capsword_touch.ahk`               |      98 |
| `packages/features/keyboard/src/windows/engine/wrap_pair.ahk`                       |      78 |
| `packages/features/keyboard/src/windows/engine/keys/capslock.ahk`                   |      75 |
| `packages/features/keyboard/src/windows/engine/capsword_state.ahk`                  |      69 |
| `packages/features/keyboard/src/windows/engine/keys/altgr_criteria.ahk`             |      52 |
| `packages/features/keyboard/src/windows/engine/script_altgr_hotkeys.ahk`            |      52 |
| `packages/features/keyboard/src/windows/engine/keys/rshift.ahk`                     |      49 |
| `packages/features/keyboard/src/windows/engine/keys/enter.ahk`                      |      42 |
| `packages/features/keyboard/src/windows/engine/keys/copilot/copilot.ahk`            |      41 |
| `packages/features/keyboard/src/windows/engine/keys/backspace.ahk`                  |      36 |
| `packages/features/keyboard/src/windows/engine/keys/delete.ahk`                     |      36 |
| `packages/features/keyboard/src/windows/engine/keys/escape.ahk`                     |      36 |
| `packages/features/keyboard/src/windows/adapters/tap_dance_keys.ahk`                |      33 |
| `packages/features/keyboard/src/windows/engine/keys/context_menu.ahk`               |      33 |
| `packages/features/keyboard/src/windows/shared/layers/script_chord_hint.ahk`        |      31 |
| `packages/features/keyboard/src/windows/engine/keys/altgr.ahk`                      |      31 |
| `packages/features/keyboard/src/windows/engine/keys/win.ahk`                        |      30 |
| `packages/features/keyboard/src/windows/adapters/home_row_keys.ahk`                 |      22 |
| `packages/features/keyboard/src/windows/engine/layers/nav_layer.ahk`                |       7 |
| `packages/features/keyboard/src/windows/engine/keys/combination_keys.ahk`           |       4 |
| `packages/features/keyboard/src/windows/shortcuts/capsword.ahk`                     |       3 |

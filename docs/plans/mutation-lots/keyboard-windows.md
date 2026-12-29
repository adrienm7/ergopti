# Mutation lot: keyboard-windows

Keys, layers, one-shot Shift, CapsWord. Branch `mutation/gestures-keyboard-windows-fin`. Tests: windows, under Wine. Rules: [README.md](README.md).

**Under way: the whole configuration is judged again since 29 December.** 16 files are finished; those named below are not.

## Scores

`node tools/mutation/run.cjs <configuration> --file=<file> --quick --mutant-budget=60 --check-equivalents --rejudge-unnamed`, with the configurations of the three Windows lots (gestures, keyboard, shortcuts, whose test lists are the same) put together outside the checkout. The key files were first judged without `--quick`, `--mutant-budget` or `--check-equivalents`, against the tests that press keys only: a kill found there is a kill, a survivor is judged again by more tests.

| File                                  | Mutants | Killed | Timeout | Invalid | Equivalent |    Score |
| ------------------------------------- | ------: | -----: | ------: | ------: | ---------: | -------: |
| `keyboard/ui/keyboard_map_window.ahk` |     298 |    291 |       0 |       0 |          7 | 100.00 % |
| `engine/keys/altgr_family.ahk` (1)    |     221 |    217 |       0 |       0 |          4 | 100.00 % |
| `engine/keys/tab.ahk` (1)             |     124 |    119 |       0 |       0 |          5 | 100.00 % |
| `engine/keys/space.ahk` (1)           |     111 |    105 |       0 |       0 |          6 | 100.00 % |
| `engine/capsword_state.ahk`           |      71 |     66 |       0 |       0 |          5 | 100.00 % |
| `engine/keys/enter.ahk`               |      42 |     42 |       0 |       0 |          0 | 100.00 % |
| `engine/keys/copilot/copilot.ahk`     |      41 |     41 |       0 |       0 |          0 | 100.00 % |
| `engine/keys/backspace.ahk`           |      36 |     36 |       0 |       0 |          0 | 100.00 % |
| `engine/keys/delete.ahk`              |      36 |     36 |       0 |       0 |          0 | 100.00 % |
| `engine/keys/escape.ahk`              |      36 |     36 |       0 |       0 |          0 | 100.00 % |
| `adapters/tap_dance_keys.ahk`         |      33 |     33 |       0 |       0 |          0 | 100.00 % |
| `engine/keys/context_menu.ahk`        |      33 |     33 |       0 |       0 |          0 | 100.00 % |
| `engine/keys/win.ahk`                 |      30 |     30 |       0 |       0 |          0 | 100.00 % |
| `adapters/home_row_keys.ahk`          |      22 |     22 |       0 |       0 |          0 | 100.00 % |
| `engine/layers/nav_layer.ahk` (1)     |       7 |      6 |       0 |       0 |          1 | 100.00 % |
| `engine/keys/combination_keys.ahk`    |       4 |      4 |       0 |       0 |          0 | 100.00 % |

(1) Its listed equivalents have not been tried again yet with `--check-equivalents`.

Paths are below `packages/features/keyboard/src/windows/`, or below `apps/ergoptia/src/windows/` when they start with `keyboard/`. `adapters/remap.ahk` holds nothing the tool changes.

## Not judged again yet

- `engine/keyboard_map.ahk`
- `engine/keys/altgr.ahk`: 31 of 31 mutants still alive or not judged
- `engine/keys/altgr_criteria.ahk`: 1 of 52 mutants still alive or not judged
- `engine/keys/capslock.ahk`: 73 of 73 mutants still alive or not judged
- `engine/keys/combinations.ahk` (last: the lot ai-windows-engine changes it)
- `engine/keys/constants.ahk` (last: the lot ai-windows-engine changes it)
- `engine/keys/copilot/copilot_chord.ahk`: 6 of 106 mutants still alive or not judged
- `engine/keys/lalt.ahk`: 201 of 201 mutants still alive or not judged
- `engine/keys/lshift_lctrl.ahk`: 136 of 136 mutants still alive or not judged
- `engine/keys/rctrl.ahk`: 176 of 176 mutants still alive or not judged
- `engine/keys/rshift.ahk`: 49 of 49 mutants still alive or not judged
- `engine/layers/chord.ahk`
- `engine/layers/loader.ahk`
- `engine/layers/nav_layer_helpers.ahk` (last: the lot ai-windows-engine changes it)
- `engine/layers/nav_layer_save.ahk`
- `engine/layers/nav_layer_table.ahk`
- `engine/layers/sticky_modifiers.ahk`
- `engine/multi_tap.ahk`
- `engine/one_shot_shift.ahk`
- `engine/script_altgr_hotkeys.ahk`
- `engine/slot_roles.ahk`
- `engine/star_slot.ahk`
- `engine/suppressive_inputhook_ownership.ahk`
- `engine/tap_keys.ahk`
- `engine/wrap_pair.ahk`
- `engine/wrap_symbols_config.ahk`
- `shared/layers/script_chord_hint.ahk`
- `shortcuts/capsword.ahk`
- `shortcuts/capsword_auto_off.ahk`
- `shortcuts/capsword_touch.ahk`

## Entries

Every entry names one mutant: `node tools/mutation/broad-equivalents.cjs tools/mutation/modules/keyboard-windows.mutation.json` lists nothing.

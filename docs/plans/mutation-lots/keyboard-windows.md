# Mutation lot: keyboard-windows

Keys, layers, one-shot Shift, CapsWord. Branch `mutation/gestures-keyboard-windows-fin`. Tests: windows, under Wine. Rules: [README.md](README.md).

**Under way: the whole configuration is judged again since 29 December.** 40 files are finished; those named below are not.

## Scores

`node tools/mutation/run.cjs <configuration> --file=<file> --quick --mutant-budget=60 --check-equivalents --rejudge-unnamed`, with the configurations of the three Windows lots (gestures, keyboard, shortcuts, whose test lists are the same) put together outside the checkout. The key files were first judged without `--quick`, `--mutant-budget` or `--check-equivalents`, against the tests that press keys only: a kill found there is a kill, a survivor is judged again by more tests.

| File                                    | Mutants | Killed | Timeout | Invalid | Equivalent |    Score |
| --------------------------------------- | ------: | -----: | ------: | ------: | ---------: | -------: |
| `engine/layers/loader.ahk`              |    1110 |   1103 |       0 |       0 |          7 | 100.00 % |
| `shortcuts/capsword_auto_off.ahk`       |     808 |    758 |       7 |       1 |         42 | 100.00 % |
| `engine/layers/nav_layer_table.ahk`     |     322 |    318 |       0 |       0 |          4 | 100.00 % |
| `keyboard/ui/keyboard_map_window.ahk`   |     298 |    291 |       0 |       0 |          7 | 100.00 % |
| `engine/keyboard_map.ahk`               |     289 |    284 |       0 |       0 |          5 | 100.00 % |
| `engine/keys/altgr_family.ahk`          |     221 |    217 |       0 |       0 |          4 | 100.00 % |
| `engine/tap_keys.ahk`                   |     221 |    212 |       0 |       0 |          9 | 100.00 % |
| `engine/layers/nav_layer_save.ahk`      |     211 |    204 |       6 |       0 |          1 | 100.00 % |
| `engine/keys/lalt.ahk`                  |     201 |    201 |       0 |       0 |          0 | 100.00 % |
| `engine/layers/chord.ahk`               |     197 |    192 |       0 |       0 |          5 | 100.00 % |
| `engine/keys/rctrl.ahk`                 |     176 |    176 |       0 |       0 |          0 | 100.00 % |
| `engine/one_shot_shift.ahk`             |     172 |    169 |       0 |       0 |          3 | 100.00 % |
| `engine/slot_roles.ahk`                 |     148 |    145 |       0 |       0 |          3 | 100.00 % |
| `engine/keys/lshift_lctrl.ahk`          |     136 |    136 |       0 |       0 |          0 | 100.00 % |
| `engine/layers/sticky_modifiers.ahk`    |     134 |    130 |       0 |       0 |          4 | 100.00 % |
| `engine/keys/tab.ahk`                   |     124 |    119 |       0 |       0 |          5 | 100.00 % |
| `engine/keys/space.ahk`                 |     111 |    105 |       0 |       0 |          6 | 100.00 % |
| `engine/keys/copilot/copilot_chord.ahk` |     106 |    100 |       0 |       0 |          6 | 100.00 % |
| `shortcuts/capsword_touch.ahk`          |     101 |     89 |       0 |       3 |          9 | 100.00 % |
| `engine/multi_tap.ahk`                  |     101 |    100 |       0 |       0 |          1 | 100.00 % |
| `engine/wrap_pair.ahk`                  |      78 |     76 |       0 |       0 |          2 | 100.00 % |
| `engine/keys/capslock.ahk`              |      73 |     73 |       0 |       0 |          0 | 100.00 % |
| `engine/capsword_state.ahk`             |      71 |     66 |       0 |       0 |          5 | 100.00 % |
| `engine/keys/altgr_criteria.ahk`        |      52 |     51 |       0 |       0 |          1 | 100.00 % |
| `engine/script_altgr_hotkeys.ahk`       |      52 |     51 |       0 |       0 |          1 | 100.00 % |
| `engine/keys/rshift.ahk`                |      49 |     49 |       0 |       0 |          0 | 100.00 % |
| `engine/keys/enter.ahk`                 |      42 |     42 |       0 |       0 |          0 | 100.00 % |
| `engine/keys/copilot/copilot.ahk`       |      41 |     41 |       0 |       0 |          0 | 100.00 % |
| `engine/keys/backspace.ahk`             |      36 |     36 |       0 |       0 |          0 | 100.00 % |
| `engine/keys/delete.ahk`                |      36 |     36 |       0 |       0 |          0 | 100.00 % |
| `engine/keys/escape.ahk`                |      36 |     36 |       0 |       0 |          0 | 100.00 % |
| `adapters/tap_dance_keys.ahk`           |      33 |     33 |       0 |       0 |          0 | 100.00 % |
| `engine/keys/context_menu.ahk`          |      33 |     33 |       0 |       0 |          0 | 100.00 % |
| `shared/layers/script_chord_hint.ahk`   |      31 |     30 |       0 |       0 |          1 | 100.00 % |
| `engine/keys/altgr.ahk`                 |      31 |     31 |       0 |       0 |          0 | 100.00 % |
| `engine/keys/win.ahk`                   |      30 |     30 |       0 |       0 |          0 | 100.00 % |
| `adapters/home_row_keys.ahk`            |      22 |     22 |       0 |       0 |          0 | 100.00 % |
| `engine/layers/nav_layer.ahk`           |       7 |      6 |       0 |       0 |          1 | 100.00 % |
| `engine/keys/combination_keys.ahk`      |       4 |      4 |       0 |       0 |          0 | 100.00 % |
| `shortcuts/capsword.ahk`                |       3 |      3 |       0 |       0 |          0 | 100.00 % |

Paths are below `packages/features/keyboard/src/windows/`, or below `apps/ergoptia/src/windows/` when they start with `keyboard/`. `adapters/remap.ahk` holds nothing the tool changes.

## Not judged again yet

- `engine/keys/combinations.ahk` (last: the lot ai-windows-engine changes it)
- `engine/keys/constants.ahk` (last: the lot ai-windows-engine changes it)
- `engine/layers/nav_layer_helpers.ahk` (last: the lot ai-windows-engine changes it)
- `engine/star_slot.ahk`: 2 of 1056 mutants still alive or not judged
- `engine/suppressive_inputhook_ownership.ahk`: 19 of 455 mutants still alive or not judged
- `engine/wrap_symbols_config.ahk`: 1 of 1318 mutants still alive or not judged

## Entries

Every entry names one mutant: `node tools/mutation/broad-equivalents.cjs tools/mutation/modules/keyboard-windows.mutation.json` lists nothing.

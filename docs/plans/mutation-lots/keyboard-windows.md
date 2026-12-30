# Mutation lot: keyboard-windows

Keys, layers, one-shot Shift, CapsWord. Branch `mutation/gestures-keyboard-windows-fin`. Tests: windows, under Wine. Rules: [README.md](README.md).

**Finished: no mutant of this lot is left alive, unreached or not judged.** The whole configuration was judged again on 29 and 30 December.

## Scores

`node tools/mutation/run.cjs <configuration> --file=<file> --quick --mutant-budget=60 --check-equivalents --rejudge-unnamed`, with the configurations of the three Windows lots (gestures, keyboard, shortcuts, whose test lists are the same) put together outside the checkout. The key files were first judged without `--quick`, `--mutant-budget` or `--check-equivalents`, against the tests that press keys only: a kill found there is a kill, what they left alive was judged again with more tests. The list of mutants is the one of the tool repaired on 29 December ([statement-hole.md](statement-hole.md)).

| File                                         | Mutants | Killed | Timeout | Invalid | Equivalent |    Score |
| -------------------------------------------- | ------: | -----: | ------: | ------: | ---------: | -------: |
| `engine/keys/constants.ahk`                  |    2380 |   2274 |       0 |       1 |        105 | 100.00 % |
| `engine/keys/combinations.ahk`               |    2142 |   2078 |       5 |       0 |         59 | 100.00 % |
| `engine/wrap_symbols_config.ahk`             |    1321 |   1265 |       5 |       2 |         49 | 100.00 % |
| `engine/layers/loader.ahk`                   |    1111 |   1104 |       0 |       0 |          7 | 100.00 % |
| `engine/star_slot.ahk`                       |    1069 |   1050 |       0 |       0 |         19 | 100.00 % |
| `shortcuts/capsword_auto_off.ahk`            |     818 |    768 |       7 |       1 |         42 | 100.00 % |
| `engine/suppressive_inputhook_ownership.ahk` |     459 |    438 |       1 |       0 |         20 | 100.00 % |
| `engine/layers/nav_layer_table.ahk`          |     323 |    319 |       0 |       0 |          4 | 100.00 % |
| `keyboard/ui/keyboard_map_window.ahk`        |     301 |    294 |       0 |       0 |          7 | 100.00 % |
| `engine/layers/nav_layer_helpers.ahk`        |     296 |    279 |       0 |       0 |         17 | 100.00 % |
| `engine/keyboard_map.ahk`                    |     290 |    285 |       0 |       0 |          5 | 100.00 % |
| `engine/keys/altgr_family.ahk`               |     222 |    218 |       0 |       0 |          4 | 100.00 % |
| `engine/tap_keys.ahk`                        |     221 |    212 |       0 |       0 |          9 | 100.00 % |
| `engine/layers/nav_layer_save.ahk`           |     213 |    206 |       6 |       0 |          1 | 100.00 % |
| `engine/keys/lalt.ahk`                       |     206 |    206 |       0 |       0 |          0 | 100.00 % |
| `engine/layers/chord.ahk`                    |     197 |    192 |       0 |       0 |          5 | 100.00 % |
| `engine/keys/rctrl.ahk`                      |     189 |    189 |       0 |       0 |          0 | 100.00 % |
| `engine/one_shot_shift.ahk`                  |     177 |    174 |       0 |       0 |          3 | 100.00 % |
| `engine/slot_roles.ahk`                      |     149 |    146 |       0 |       0 |          3 | 100.00 % |
| `engine/keys/lshift_lctrl.ahk`               |     136 |    136 |       0 |       0 |          0 | 100.00 % |
| `engine/layers/sticky_modifiers.ahk`         |     135 |    131 |       0 |       0 |          4 | 100.00 % |
| `engine/keys/tab.ahk`                        |     132 |    127 |       0 |       0 |          5 | 100.00 % |
| `engine/keys/space.ahk`                      |     112 |    106 |       0 |       0 |          6 | 100.00 % |
| `engine/keys/copilot/copilot_chord.ahk`      |     106 |    100 |       0 |       0 |          6 | 100.00 % |
| `shortcuts/capsword_touch.ahk`               |     104 |     92 |       0 |       3 |          9 | 100.00 % |
| `engine/multi_tap.ahk`                       |     101 |    100 |       0 |       0 |          1 | 100.00 % |
| `engine/wrap_pair.ahk`                       |      79 |     77 |       0 |       0 |          2 | 100.00 % |
| `engine/keys/capslock.ahk`                   |      73 |     73 |       0 |       0 |          0 | 100.00 % |
| `engine/capsword_state.ahk`                  |      72 |     67 |       0 |       0 |          5 | 100.00 % |
| `engine/keys/altgr_criteria.ahk`             |      52 |     51 |       0 |       0 |          1 | 100.00 % |
| `engine/script_altgr_hotkeys.ahk`            |      52 |     51 |       0 |       0 |          1 | 100.00 % |
| `engine/keys/rshift.ahk`                     |      49 |     49 |       0 |       0 |          0 | 100.00 % |
| `engine/keys/copilot/copilot.ahk`            |      43 |     43 |       0 |       0 |          0 | 100.00 % |
| `engine/keys/enter.ahk`                      |      42 |     42 |       0 |       0 |          0 | 100.00 % |
| `engine/keys/backspace.ahk`                  |      36 |     36 |       0 |       0 |          0 | 100.00 % |
| `engine/keys/delete.ahk`                     |      36 |     36 |       0 |       0 |          0 | 100.00 % |
| `engine/keys/escape.ahk`                     |      36 |     36 |       0 |       0 |          0 | 100.00 % |
| `adapters/tap_dance_keys.ahk`                |      33 |     33 |       0 |       0 |          0 | 100.00 % |
| `engine/keys/context_menu.ahk`               |      33 |     33 |       0 |       0 |          0 | 100.00 % |
| `engine/keys/altgr.ahk`                      |      32 |     32 |       0 |       0 |          0 | 100.00 % |
| `shared/layers/script_chord_hint.ahk`        |      31 |     30 |       0 |       0 |          1 | 100.00 % |
| `engine/keys/win.ahk`                        |      30 |     30 |       0 |       0 |          0 | 100.00 % |
| `adapters/home_row_keys.ahk`                 |      23 |     23 |       0 |       0 |          0 | 100.00 % |
| `engine/layers/nav_layer.ahk`                |       7 |      6 |       0 |       0 |          1 | 100.00 % |
| `engine/keys/combination_keys.ahk`           |       4 |      4 |       0 |       0 |          0 | 100.00 % |
| `shortcuts/capsword.ahk`                     |       3 |      3 |       0 |       0 |          0 | 100.00 % |

Paths are below `packages/features/keyboard/src/windows/`, or below `apps/ergoptia/src/windows/` when they start with `keyboard/`. `adapters/remap.ahk` holds nothing the tool changes.

## What the second judgment changed

- The number of a capture that never started is refused before the register of captures exists: three mutants of `suppressive_inputhook_ownership.ahk` were listed as equivalent and were not (`test_input_hook_owner.ahk`).
- Nine entries named several mutants. Each mutant has its own entry and its own reason now, read by an agent told to refute it.
- Code that runs as the script loads, such as the hotkeys of `tap_dance_keys.ahk` or the first value of `_WS_LoadFailed`, stays « not judged » in a `--quick` run: a run without it found a killer for each.
- `combinations.ahk`, `constants.ahk` and `nav_layer_helpers.ahk` were judged as they stood on 29 December. The lot ai-windows-engine changes them: whatever it changes there is to judge again.

## Entries

Every entry names one mutant: `node tools/mutation/broad-equivalents.cjs tools/mutation/modules/keyboard-windows.mutation.json` lists nothing.

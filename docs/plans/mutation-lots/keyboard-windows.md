# Mutation lot: keyboard-windows

Keys, combinations, layers, Caps Word, wrapping symbols. Branch `mutation/keyboard-windows`, which carries the three Windows lots measured together (keyboard, gestures, shortcuts). Tests: windows. Rules: [README.md](README.md).

<!-- progress -->

## Progress

Branch `mutation/keyboard-windows-tests`. Files measured with the new tests alone or with the older tests that reach them (`--quick --mutant-budget=60`); « open » counts survived, unreached and not judged mutants, among them the 418 proposed as equivalents and not yet in the configuration. A file missing here has no new measure. The table below this section is the first measure, before these tests.

| File                                         | Killed | Open |
| -------------------------------------------- | -----: | ---: |
| `keyboard/ui/keyboard_map_window.ahk`        |    290 |    8 |
| `adapters/home_row_keys.ahk`                 |     22 |    0 |
| `adapters/tap_dance_keys.ahk`                |     33 |    0 |
| `engine/capsword_state.ahk`                  |     65 |    4 |
| `engine/keyboard_map.ahk`                    |    284 |    5 |
| `engine/keys/altgr.ahk`                      |     31 |    0 |
| `engine/keys/altgr_criteria.ahk`             |     51 |    1 |
| `engine/keys/altgr_family.ahk`               |    217 |    4 |
| `engine/keys/backspace.ahk`                  |     36 |    0 |
| `engine/keys/capslock.ahk`                   |     73 |    2 |
| `engine/keys/combination_keys.ahk`           |      4 |    0 |
| `engine/keys/combinations.ahk`               |   2039 |   76 |
| `engine/keys/constants.ahk`                  |   2246 |  113 |
| `engine/keys/context_menu.ahk`               |     33 |    0 |
| `engine/keys/copilot/copilot.ahk`            |     41 |    0 |
| `engine/keys/copilot/copilot_chord.ahk`      |    100 |    6 |
| `engine/keys/delete.ahk`                     |     36 |    0 |
| `engine/keys/enter.ahk`                      |     42 |    0 |
| `engine/keys/escape.ahk`                     |     36 |    0 |
| `engine/keys/lalt.ahk`                       |    201 |    0 |
| `engine/keys/lshift_lctrl.ahk`               |    136 |    0 |
| `engine/keys/rctrl.ahk`                      |    176 |    0 |
| `engine/keys/rshift.ahk`                     |     49 |    0 |
| `engine/keys/space.ahk`                      |    105 |    6 |
| `engine/keys/tab.ahk`                        |    119 |    5 |
| `engine/keys/win.ahk`                        |     30 |    0 |
| `engine/layers/chord.ahk`                    |    192 |    5 |
| `engine/layers/loader.ahk`                   |   1100 |   10 |
| `engine/layers/nav_layer.ahk`                |      6 |    1 |
| `engine/layers/nav_layer_helpers.ahk`        |    277 |   17 |
| `engine/layers/nav_layer_save.ahk`           |    210 |    1 |
| `engine/layers/nav_layer_table.ahk`          |    318 |    4 |
| `engine/layers/sticky_modifiers.ahk`         |    130 |    4 |
| `engine/multi_tap.ahk`                       |    100 |    1 |
| `engine/one_shot_shift.ahk`                  |    169 |    3 |
| `engine/script_altgr_hotkeys.ahk`            |     51 |    1 |
| `engine/slot_roles.ahk`                      |    145 |    3 |
| `engine/star_slot.ahk`                       |   1037 |   19 |
| `engine/suppressive_inputhook_ownership.ahk` |    430 |   25 |
| `engine/tap_keys.ahk`                        |    211 |   10 |
| `engine/wrap_pair.ahk`                       |     76 |    2 |
| `engine/wrap_symbols_config.ahk`             |   1251 |   64 |
| `shared/layers/script_chord_hint.ahk`        |     30 |    1 |
| `shortcuts/capsword.ahk`                     |      3 |    0 |
| `shortcuts/capsword_auto_off.ahk`            |    760 |   44 |
| `shortcuts/capsword_touch.ahk`               |     86 |    9 |

To resume a file, write a configuration that names it with its tests, then run `node tools/mutation/run.cjs <file>.mutation.json --quick --mutant-budget=60 --report=<outside the checkout>`. The files of `engine/keys/` and the other static hotkeys are pressed in a child script by `KeyFileExpect` (`unit/engine/keys/key_file_support.ahk`).

Bug fixed: a custom wrap pair whose closing symbol is the capital of its opening one wrapped by the opening letter only (Windows; macOS and Linux were right).

Red before this lot too: `test_duration_transaction.ahk`, « real one-leaf publication preserves Boolean and future physical namespaces », under Wine.

<!-- /progress -->

## Work to do

Measured by coverage and mutation under Wine with every unit test file that names something of the three lots (269 files). The meta tests are not part of the lane: a file that only a meta test reads counts as reached by none.

« No test reaches » is a mutant in a function no unit test enters (or in a file no unit test loads). « Not judged » is a mutant not run yet, or one whose tests could not be replayed in time. Every survivor listed in the TSV beside this page needs a test or a reasoned equivalent.

`tests/unit/` paths below are under `apps/ergoptia/src/windows/`. To measure again, get the campaign tool as the rules say and run `tools/mutation/modules/<lot>-windows.mutation.json`.

Scores are a first measure with `--quick --mutant-budget=20`, and without these test files, too slow to replay per mutant: `core/lifecycle/engine/reload/test_suspend_prefetch_receipt.ahk`, `core/ui/webview/test_editor_early_show_owner.ahk`, `core/ui/webview/test_error_dialog_startup_owner.ahk`, `core/ui/webview/test_model_browser_close_pause_owner.ahk`, `core/ui/webview/test_prompt_startup_owner.ahk`, `diagnostics/adapters/crash_report/test_screenshot_layered_native.ahk`, `gestures/engine/test_cycle_pause_owner.ahk`, `gestures/engine/test_keywatcher_owner.ahk`, `gestures/engine/test_pause_admission.ahk`, `gestures/engine/test_system_action_inflight_lifecycle.ahk`, `gestures/engine/test_system_action_lifecycle_timer.ahk`, `gestures/engine/test_user_command_lifecycle_owner.ahk`, `layouts/engine/emulation/test_number_row_native_hkl.ahk`, `layouts/engine/registry/test_rows_policy.ahk`, `platform/input/test_one_shot_rearm_admission.ahk`, `platform/input/test_suppressive_capture_settlement.ahk`, `settings/engine/persistence/test_feature_state_boot.ahk`, `test_config_scope_manifest.ahk` (below `tests/unit/`). A survivor may therefore be killed by one of them: run it before writing a test. A score counts killed over killed, survived and unreached; mutants not judged are left out of it.

**Read « ≤ » as an upper bound.** Where mutants are « not judged », most of them lived through a shared process and their replay alone never ran: expect them to be survivors, not kills. The TSV lists them with the state `not judged`; some of them may in fact be killed, since a kill seen only in a run that was cut short is not kept.

The files of `engine/keys/` for one physical key declare hotkeys at load, and no unit test includes them. A test must load such a file where its hotkeys cannot reach the user's keyboard (a child script with faked tap-hold owners), then call the file's handlers and criteria; do not move code in the source only to make it testable without saying so.

| File                                         | Mutants | Score     | Survivors | No test reaches | Not judged | Functions no test enters | Unit test files reaching it |
| -------------------------------------------- | ------- | --------- | --------- | --------------- | ---------- | ------------------------ | --------------------------- |
| `engine/keys/constants.ahk`                  | 2364    | ≤ 85.1 %  | 244       | 3               | 701        | 2/96                     | 56                          |
| `engine/keys/combinations.ahk`               | 2114    | ≤ 83.1 %  | 224       | 68              | 385        | 7/102                    | 21                          |
| `engine/wrap_symbols_config.ahk`             | 1323    | ≤ 60.9 %  | 465       | 27              | 48         | 4/51                     | 9                           |
| `engine/layers/loader.ahk`                   | 1110    | ≤ 52.3 %  | 482       | 43              | 3          | 1/28                     | 6                           |
| `engine/star_slot.ahk`                       | 1056    | ≤ 50.4 %  | 456       | 46              | 36         | 3/32                     | 31                          |
| `shortcuts/capsword_auto_off.ahk`            | 804     | ≤ 100.0 % | 0         | 0               | 393        | 0/48                     | 37                          |
| `engine/suppressive_inputhook_ownership.ahk` | 455     | ≤ 100.0 % | 0         | 0               | 335        | 0/17                     | 7                           |
| `engine/layers/nav_layer_table.ahk`          | 322     | ≤ 73.9 %  | 78        | 3               | 10         | 2/14                     | 3                           |
| `keyboard/ui/keyboard_map_window.ahk`        | 298     | ≤ 50.9 %  | 62        | 77              | 13         | 8/20                     | 1                           |
| `engine/layers/nav_layer_helpers.ahk`        | 294     | ≤ 59.6 %  | 111       | 5               | 7          | 5/16                     | 8                           |
| `engine/keyboard_map.ahk`                    | 289     | ≤ 83.2 %  | 48        | 0               | 3          | 0/16                     | 1                           |
| `engine/keys/altgr_family.ahk`               | 221     | ≤ 52.1 %  | 37        | 65              | 7          | 4/13                     | 2                           |
| `engine/tap_keys.ahk`                        | 221     | 62.0 %    | 70        | 14              | 0          | 2/13                     | 4                           |
| `engine/layers/chord.ahk`                    | 212     | ≤ 50.0 %  | 68        | 28              | 20         | 2/6                      | 10                          |
| `engine/layers/nav_layer_save.ahk`           | 211     | ≤ 60.5 %  | 68        | 5               | 26         | 1/9                      | 1                           |
| `engine/keys/lalt.ahk`                       | 201     | 0.0 %     | 0         | 201             | 0          | 6/6                      | 0                           |
| `engine/keys/rctrl.ahk`                      | 176     | 0.0 %     | 0         | 176             | 0          | 7/7                      | 0                           |
| `engine/one_shot_shift.ahk`                  | 172     | 0.0 %     | 0         | 172             | 0          | 4/4                      | 0                           |
| `engine/slot_roles.ahk`                      | 148     | 85.8 %    | 21        | 0               | 0          | 0/6                      | 24                          |
| `engine/keys/lshift_lctrl.ahk`               | 136     | 0.0 %     | 0         | 136             | 0          | 7/7                      | 0                           |
| `engine/layers/sticky_modifiers.ahk`         | 134     | 34.3 %    | 3         | 85              | 0          | 1/3                      | 6                           |
| `engine/keys/tab.ahk`                        | 124     | 0.0 %     | 0         | 124             | 0          | 3/3                      | 0                           |
| `engine/keys/space.ahk`                      | 111     | 0.0 %     | 0         | 111             | 0          | 6/6                      | 0                           |
| `engine/keys/copilot/copilot_chord.ahk`      | 106     | 66.7 %    | 35        | 0               | 0          | 0/5                      | 1                           |
| `engine/multi_tap.ahk`                       | 101     | 68.3 %    | 32        | 0               | 0          | 0/7                      | 4                           |
| `shortcuts/capsword_touch.ahk`               | 98      | ≤ 69.6 %  | 23        | 5               | 2          | 1/7                      | 9                           |
| `engine/wrap_pair.ahk`                       | 78      | 62.8 %    | 10        | 19              | 0          | 1/2                      | 1                           |
| `engine/keys/capslock.ahk`                   | 75      | 0.0 %     | 0         | 75              | 0          | 7/7                      | 0                           |
| `engine/capsword_state.ahk`                  | 69      | 73.9 %    | 18        | 0               | 0          | 0/8                      | 1                           |
| `engine/keys/altgr_criteria.ahk`             | 52      | 96.2 %    | 2         | 0               | 0          | 0/7                      | 8                           |
| `engine/script_altgr_hotkeys.ahk`            | 52      | ≤ 31.4 %  | 22        | 13              | 1          | 1/4                      | 1                           |
| `engine/keys/rshift.ahk`                     | 49      | 0.0 %     | 0         | 49              | 0          | 3/3                      | 0                           |
| `engine/keys/enter.ahk`                      | 42      | 0.0 %     | 0         | 42              | 0          | 2/2                      | 0                           |
| `engine/keys/copilot/copilot.ahk`            | 41      | 0.0 %     | 0         | 41              | 0          | 2/2                      | 0                           |
| `engine/keys/backspace.ahk`                  | 36      | 0.0 %     | 0         | 36              | 0          | 2/2                      | 0                           |
| `engine/keys/delete.ahk`                     | 36      | 0.0 %     | 0         | 36              | 0          | 2/2                      | 0                           |
| `engine/keys/escape.ahk`                     | 36      | 0.0 %     | 0         | 36              | 0          | 2/2                      | 0                           |
| `adapters/tap_dance_keys.ahk`                | 33      | 0.0 %     | 0         | 33              | 0          | 0/0                      | 0                           |
| `engine/keys/context_menu.ahk`               | 33      | 0.0 %     | 0         | 33              | 0          | 2/2                      | 0                           |
| `engine/keys/altgr.ahk`                      | 31      | 0.0 %     | 0         | 31              | 0          | 3/3                      | 0                           |
| `shared/layers/script_chord_hint.ahk`        | 31      | 64.5 %    | 11        | 0               | 0          | 0/1                      | 1                           |
| `engine/keys/win.ahk`                        | 30      | 0.0 %     | 0         | 30              | 0          | 3/3                      | 0                           |
| `adapters/home_row_keys.ahk`                 | 22      | 0.0 %     | 0         | 22              | 0          | 3/3                      | 0                           |
| `engine/layers/nav_layer.ahk`                | 7       | 0.0 %     | 0         | 7               | 0          | 0/0                      | 0                           |
| `engine/keys/combination_keys.ahk`           | 4       | 0.0 %     | 0         | 4               | 0          | 1/1                      | 0                           |
| `shortcuts/capsword.ahk`                     | 3       | 0.0 %     | 0         | 3               | 0          | 3/3                      | 0                           |

Every file of the lot that a unit test loads was judged at least in part.

Paths are below `packages/features/keyboard/src/windows/`, or below `apps/ergoptia/src/windows/` when they start with `keyboard/`.

### Tasks

#### 1. The modifier keys held or tapped

- Sources: `engine/keys/lalt.ahk`, `engine/keys/lshift_lctrl.ahk`, `engine/keys/rctrl.ahk`, `engine/keys/rshift.ahk`, `engine/keys/altgr.ahk`, `engine/keys/capslock.ahk`.
- New test files in: `tests/unit/keyboard/engine/tap_hold/`.
- Imitate: `tests/unit/keyboard/engine/tap_hold/test_owned_press.ahk`.
- A tap under the threshold fires the configured action once; a hold, a long press or another key in between fires none.
- A hold presses the configured modifier or opens the layer and releases exactly it, whatever the release order.
- With no hold and no tap configured, the key keeps its own behavior; with a tap only, it fires on key-down.
- The special taps of LAlt and RCtrl (Backspace, Tab, one-shot Shift) do what the menu names, and a Shift tapped alone respects its partner-key sequences.
- AltGr: a lone pass-through, a kana layout and a held AltGr never leave LCtrl or AltGr down.

#### 2. The other tap-hold keys

- Sources: `engine/keys/space.ahk`, `engine/keys/tab.ahk`, `engine/keys/backspace.ahk`, `engine/keys/delete.ahk`, `engine/keys/enter.ahk`, `engine/keys/escape.ahk`, `engine/keys/win.ahk`, `engine/keys/context_menu.ahk`, `engine/keys/copilot/copilot.ahk`, `engine/keys/copilot/copilot_chord.ahk`, `engine/keys/combination_keys.ahk`, `adapters/tap_dance_keys.ahk`, `adapters/home_row_keys.ahk`.
- New test files in: `tests/unit/keyboard/engine/keys/`.
- Imitate: `tests/unit/keyboard/engine/tap_hold/test_copilot_chord.ahk`.
- Each key: tap action, hold as modifier, hold as layer, nothing configured, and its own auto-repeat swallowed while an owner holds the press.
- Tab accepts a visible prediction before anything else.
- Space types a space on a tap and owns its hold under a rolled key.
- Win held as Win keeps the native key and a tap never opens the Start menu.
- Home row hotkeys are created once, only when the home row is on, and turning it on after boot asks for a reload.

#### 3. Key combinations and what every tap-hold shares

- Sources: `engine/keys/combinations.ahk`, `engine/keys/constants.ahk`, `engine/keys/altgr_criteria.ahk`, `engine/slot_roles.ahk`, `engine/multi_tap.ahk`.
- New test files in: `tests/unit/keyboard/engine/key_combinations/`.
- Imitate: `tests/unit/keyboard/engine/key_combinations/test_key_combinations.ahk`.
- Setting, clearing and picking the tap of a pair is written and read back.
- Chord timing rows and the delay prompt accept valid values and refuse the others.
- An AltGr suffix pair sends only its own members.
- A held modifier is released when its key is, when the wait ends without a release included.

#### 4. Layers, one-shot Shift and Caps Word

- Sources: `engine/layers/loader.ahk`, `engine/layers/chord.ahk`, `engine/layers/nav_layer_table.ahk`, `engine/layers/nav_layer_helpers.ahk`, `engine/layers/nav_layer_save.ahk`, `engine/layers/nav_layer.ahk`, `engine/layers/sticky_modifiers.ahk`, `engine/one_shot_shift.ahk`, `shortcuts/capsword.ahk`, `shortcuts/capsword_auto_off.ahk`, `shortcuts/capsword_touch.ahk`, `engine/capsword_state.ahk`, `shared/layers/script_chord_hint.ahk`.
- New test files in: `tests/unit/keyboard/engine/layers/`.
- Imitate: `tests/unit/keyboard/engine/layers/test_nav_layer_table.ahk`.
- One-shot Shift capitalizes exactly the next character, times out, restarts and never stays armed.
- ToggleCapsWord and DisableCapsWord change the state and the Caps Lock light together.
- A sticky modifier applies once and is released.
- The layer swallows the keys it has nothing for, and maximizes the window where the table says so.
- A refused layer save keeps the file as it was and says why; chords compare and canonicalize whatever their spelling.

#### 5. The ★ key, the AltGr family and its ownership

- Sources: `engine/star_slot.ahk`, `engine/suppressive_inputhook_ownership.ahk`, `engine/keys/altgr_family.ahk`, `engine/script_altgr_hotkeys.ahk`.
- New test files in: `tests/unit/keyboard/engine/altgr/`.
- Imitate: `tests/unit/keyboard/engine/altgr/test_family_follows_layout.ahk`.
- The ★ key is taken only from the source it was read from; a changed layout or delivery state drops it.
- The AltGr family follows the foreground window's layout, retries, and stops following cleanly.
- The script's AltGr hotkeys are registered once and only for the scripts that are on.
- A suppressing input hook has one owner, released on every exit.

#### 6. Wrapping symbols, tap keys and the keyboard map

- Sources: `engine/wrap_symbols_config.ahk`, `engine/wrap_pair.ahk`, `engine/tap_keys.ahk`, `engine/keyboard_map.ahk`, `keyboard/ui/keyboard_map_window.ahk`.
- New test files in: `tests/unit/shortcuts/engine/`.
- Imitate: `tests/unit/shortcuts/engine/test_wrap_symbols_global_transaction.ahk`.
- Custom pairs are added, found, removed and survive a reload with their quotes and backslashes; an unreadable file blocks the save.
- The pair prompt lists the catalogue's samples.
- A tap key takes an action, keeps its scan code and opens the picker.
- The map window sends the levels of the current layout, names keys, and each edit button opens the matching editor; an unknown message changes nothing.

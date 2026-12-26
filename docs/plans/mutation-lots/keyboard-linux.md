# Mutation lot: keyboard-linux

`mutation/keyboard-lua` (`865f33ad56`) already holds tests and a configuration at 100 % for the shared engine and part of these files: merge it first, then measure only the rest. Branch `mutation/keyboard-linux`. Tests: linux. Rules: [README.md](README.md).

## State of the lot

Branch `mutation/keyboard-linux-tests`, 27 December, 00:05 (Paris). The tests are in new files listed in
`apps/ergoptia/src/linux/tests/manifests/keyboard.lua`. The numbers below come from quick loops that ran each mutant
against the new tests only; **the official run of `tools/mutation/run.cjs` has not confirmed them yet**.

| File                                                                                                        | Killed / mutants | Left                                       |
| ----------------------------------------------------------------------------------------------------------- | ---------------: | ------------------------------------------ |
| `combination_engine.lua`, lines 337-653                                                                     |        726 / 744 | the 18 listed as equivalents               |
| `combination_engine.lua`, the other lines                                                                   |        876 / 913 | the 37 listed as equivalents               |
| `combinations_scope.lua`                                                                                    |        837 / 871 | the 34 listed as equivalents               |
| `ui/menu/shortcuts.lua`                                                                                     |      1020 / 1046 | about 26, being judged                     |
| `ui/action_picker/bridge.lua`                                                                               |        544 / 572 | the 28 listed as equivalents               |
| `user_action_editor`, `keyboard_map`, `sequences_editor`, `typed_layout`                                    |        287 / 287 | nothing                                    |
| `user_workflows_bridge.lua`                                                                                 |                  | tests written, waiting for the fixes below |
| `nav_layer.lua`                                                                                             |        under way | tests committed, first loop under way      |
| `caps_word_auto_off.lua`                                                                                    |     not measured | tests committed                            |
| `key_combinations.lua`, `menu_key_combinations.lua`                                                         |        under way | tests committed                            |
| `wrap_on_type`, `wrap_symbol_settings`, `layout_switch`, `tap_copy`, `nav_layer_save`, `caps_word_contacts` |                  | done before this lot                       |

To resume: `npm ci`, then
`node tools/mutation/run.cjs tools/mutation/modules/keyboard-linux.mutation.json --file=<path>` file by file (the first
run measures the coverage of 704 test files, about 35 minutes on four cores). Adding a name to a test manifest throws
that coverage away: write into files already listed while measuring.

Bugs fixed, each in its own commit with its test:

- The pair engine kept every delivered frame and every replaced engine in memory for the session.
- A key struck while another waited for its partner was lost when the settings were saved at that moment, and the first
  pair struck after the AI switch moved followed its old state.

Bugs found, not fixed yet:

- Workflow window (Linux): closing it keeps the binding that waited for « New workflow… », so a later workflow is bound
  to an unrelated shortcut, and its test run goes on; the image dialog has the title of an import. Windows is suspected
  of keeping the binding too.
- Action picker (Linux): a message of the page sent as JSON text raises.
- Workflow editor (Linux and macOS), files of other lots: the page's message reaches Lua as a table where an empty JSON
  array is an empty object, so a save is refused with `bad_type /workflows`.
- `tap_hold/engine/engine.lua` (other lot): a replaced engine with a typing roll stays in memory.

## Work to do

Measured on 2026-12-26 with `mutation/keyboard-lua` merged: **59.5 %** over
2310 judged mutants out of 7917 (Linux lane; see below what was measured in full and what was sampled).

Read the scores as estimates, biased low:

- The run left out test files that take more than 20 s under the coverage hook, and
  the slow folders the configuration excludes (`!` patterns). A survivor may be
  killed by one of those: try the named test before writing a new one.
- Killing is « first run that fails »; a few tests are red without any mutant on the
  measuring host and were left out.
- Measured in full (every mutant): `wrap_on_type`, `wrap_symbol_settings` and
  `layout_switch`, all at 100 %; nothing is left to write there. `combination_engine`
  was run in full until the time ran out: 1243 of its 1657 mutants are judged,
  the other 414 are not measured. The other files are sampled (one eighth).
- The first line's score mixes those full files with the sample of the others.

The last column counts, over **all** mutants of the file, those on a line no selected
test executes (a `case` list or a multi-line statement can inflate it).

| File                                                              | Mutants | Judged | Killed | Survivors | No test (judged) | Mutants on lines no test runs |
| ----------------------------------------------------------------- | ------: | -----: | -----: | --------: | ---------------: | ----------------------------: |
| `{keyboard.package}/src/linux/engine/keys/combination_engine.lua` |    1657 |   1243 |   51 % |       610 |                0 |                            68 |
| `{keyboard.package}/src/linux/shortcuts/key_combinations.lua`     |    1169 |    122 |   65 % |        43 |                0 |                             1 |
| `{ergoptia.linux}/shortcuts/ui/menu/shortcuts.lua`                |    1046 |    130 |   38 % |        81 |                0 |                           232 |
| `{keyboard.package}/src/linux/engine/keys/combinations_scope.lua` |     871 |    109 |   61 % |        43 |                0 |                            15 |
| `{keyboard.package}/src/linux/engine/layers/nav_layer.lua`        |     581 |     73 |   66 % |        25 |                0 |                            15 |
| `{ergoptia.linux}/shortcuts/ui/action_picker/bridge.lua`          |     571 |     72 |   46 % |        39 |                0 |                            46 |
| `{ergoptia.linux}/keyboard/ui/menu_key_combinations.lua`          |     444 |     56 |   45 % |        31 |                0 |                            19 |
| `{keyboard.package}/src/linux/shortcuts/caps_word_auto_off.lua`   |     391 |     49 |   49 % |        25 |                0 |                            19 |
| `{keyboard.package}/src/linux/shortcuts/wrap_on_type.lua`         |     256 |    241 |  100 % |         0 |                0 |                             9 |
| `{keyboard.package}/src/linux/engine/tap_copy.lua`                |     174 |     16 |  100 % |         0 |                0 |                             0 |
| `{ergoptia.linux}/shortcuts/ui/user_action_editor.lua`            |     155 |     19 |   32 % |        13 |                0 |                            20 |
| `{ergoptia.linux}/shortcuts/ui/user_workflows_bridge.lua`         |     144 |     18 |    0 % |        17 |                1 |                           139 |
| `{keyboard.package}/src/linux/engine/layers/nav_layer_save.lua`   |     134 |     16 |  100 % |         0 |                0 |                             0 |
| `{keyboard.package}/src/linux/shortcuts/wrap_symbol_settings.lua` |      80 |     77 |  100 % |         0 |                0 |                             0 |
| `{ergoptia.linux}/keyboard/ui/keyboard_map.lua`                   |      71 |      9 |   78 % |         2 |                0 |                            14 |
| `{keyboard.package}/src/linux/shortcuts/caps_word_contacts.lua`   |      69 |      9 |  100 % |         0 |                0 |                             0 |
| `{ergoptia.linux}/shortcuts/ui/sequences_editor.lua`              |      49 |      7 |   29 % |         5 |                0 |                             4 |
| `{keyboard.package}/src/linux/shortcuts/layout_switch.lua`        |      43 |     43 |  100 % |         0 |                0 |                             0 |
| `{ergoptia.linux}/keyboard/ui/typed_layout.lua`                   |      12 |      1 |  100 % |         0 |                0 |                             0 |
| **all**                                                           |    7917 |   2310 | 59.5 % |       934 |                1 |                           601 |

The survivors of the sample are in [keyboard-linux.survivors.tsv](keyboard-linux.survivors.tsv).
To measure one file: `node tools/mutation/run.cjs tools/mutation/modules/keyboard-linux.mutation.json --file=<path>`.

### Functions no test runs

- `{ergoptia.linux}/shortcuts/ui/menu/shortcuts.lua`: `ask_symbol` (146-153), `mutate` (190-196), `set_all` (197-202), anonymous (208-213), anonymous (232-238), anonymous (262-270), anonymous (282-295), `menu_follows` (333-335), anonymous (576-578), anonymous (583-587), anonymous (590-602), anonymous (607-622), `changed` (725-732), anonymous (761-763), anonymous (861-888), anonymous (893-898), anonymous (900-902), anonymous (904-906)
- `{keyboard.package}/src/linux/engine/layers/nav_layer.lua`: `M.written` (176-178)
- `{ergoptia.linux}/shortcuts/ui/action_picker/bridge.lua`: `_handle_json` (42-51), anonymous (445-448)
- `{ergoptia.linux}/keyboard/ui/menu_key_combinations.lua`: anonymous (190-194), anonymous (225-228)
- `{keyboard.package}/src/linux/shortcuts/caps_word_auto_off.lua`: `M.key_kinds` (130-132), `M.set_key_kind` (421-427)
- `{ergoptia.linux}/shortcuts/ui/user_action_editor.lua`: anonymous (123-125), `M.ask` (138-143)
- `{ergoptia.linux}/shortcuts/ui/user_workflows_bridge.lua`: `arm_creation` (36-43), `dependency` (49-53), `action_ids` (58-65), `pick_file` (73-82), `host_for` (87-127), `M.on_message` (133-147), `M.open` (157-167)
- `{ergoptia.linux}/keyboard/ui/keyboard_map.lua`: `M.open` (129-142), `M.on_message` (149-152), `M.on_window_closed` (156-158), `M._reset` (161-163)

### Tasks

New test files only, under `apps/ergoptia/src/linux/tests/unit/`. In order of user risk.

**Agent 1: the combination engine** (`engine/keys/combination_engine.lua`, what typing goes through).
Imitate `keyboard/tap_hold/test_key_combination_first_key_order.lua` and
`shortcuts/key_combinations/test_key_combinations.lua`.

- Two keys pressed as a pair give the chord once; either one alone gives its tap or hold.
- A key repeated, released twice or pressed again from another keyboard does not leave a key stuck or fire twice.
- A pause, a retirement or a disabled engine lets events pass through unchanged and in order.
- A buffered pair whose window, generation or settings changed is replayed as plain keys, never as the chord.
- A one-shot or sticky arm expires, and is cleared by its receipt only.
- A plan of actions that is not a plain table is refused.

**Agent 2: the pair settings** (`shortcuts/key_combinations.lua`, `ui/menu_key_combinations.lua`).
Imitate `shortcuts/key_combinations/test_key_combinations.lua` and
`menu/shortcuts/test_key_combinations_menu.lua`.

- Invalid settings (unknown hold, non-boolean switch, unknown pair) are warned about and replaced or refused, strict and lenient alike.
- Symmetric pairs read the same whichever key comes first; asymmetric ones do not.
- A lease, a stale revision or a changed file on disk refuses the write and keeps the old settings.
- The menu counts assigned pairs per hand, offers only the values the pair accepts, and reports a refused choice.
- Recommended, clear, copy taps to chords and the simultaneous delay prompt each write what their row says.

**Agent 3: the pair editor's writes** (`engine/keys/combinations_scope.lua`).
Imitate `keyboard/tap_hold/test_keyboards_editor.lua` and `settings/scope/`.

- An edit against a source that changed answers « Combination editor source changed. » and writes nothing.
- Only the pair rows and their gesture parameters are accepted; a foreign section or an invalid value is refused.
- Copy taps to chords with nothing to change reports success without writing.
- A held pair, parameter or fence lock refuses the operation, and a pending restore is retried first.
- A delay that is not the one declared key, or not a number, is refused.

**Agent 4: the shortcuts menu** (`shortcuts/ui/menu/shortcuts.lua`).
Imitate `menu/shortcuts/test_extension_and_wrap_family_counts.lua` and
`menu/shortcuts/test_caps_word_auto_off_menu.lua`.

- Wrap symbols: enable all, disable all, restore, per group, add a custom pair (an empty right side reuses the left), delete it; each redraws the menu only when committed.
- Selection rows (uppercase, lowercase, title case, select word, select line, paste plain) are grayed while the configuration is not admitted or the method is missing, and run it otherwise.
- CapsWord row: ticked follows the state; toggling redraws.
- Extension shortcut rows list each pack's shortcuts, and skipped ones are reported.
- The layout switch rows, idle timeout and chord switch show the stored value and commit the chosen one.

**Agent 5: the pickers and editors** (`ui/action_picker/bridge.lua`, `user_action_editor.lua`,
`sequences_editor.lua`, `user_workflows_bridge.lua`, `keyboard_map.lua`).
Imitate `core/ui/editors/test_layout_manager_bridge.lua` and `menu/shortcuts/test_program_provider_picker.lua`.

- `user_workflows_bridge` has no test: ready pushes the state, an older window epoch is ignored, the workflow created from « New workflow… » is bound once, the file dialogs return nil when canceled.
- Action picker: opening replaces the previous session or keeps it when it cannot be hidden; a payload that is not JSON or has an unknown action is logged; a closed window never confirms; confirm calls back once.
- Parameter editors: each kind asks its own question, a canceled dialog changes nothing, an unknown kind raises.
- Sequences editor: a refused or unreadable file keeps the editor's rows; claimed modifiers are not offered.
- Keyboard map: `M.open`, `M.on_message`, `M.on_window_closed` push the state to the window.

**Agent 6: the navigation layer and CapsWord** (`engine/layers/nav_layer.lua`,
`shortcuts/caps_word_auto_off.lua`).
Imitate `keyboard/layers/test_nav_layer_reload.lua`, `shortcuts/caps_word/test_auto_off.lua`.

- A layer file with a wrong shape (cycle, fractional or negative number, sparse list, unknown key) is rejected whole with its message; a key the engine cannot intercept raises.
- A shipped file absent or unreadable is told apart from an empty one; a changed layer on disk is seen.
- CapsWord: each pointer and key kind switches on and off and is persisted; a non-boolean is refused; delimiter lists keep only real keys; a failed write is logged and reported.

### Suspected bugs

None: the sample read no behavior that looks wrong. Two files deserve a look while
testing, as no test reaches them: `user_workflows_bridge.lua` and `M.open` of `keyboard_map.lua`.

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                                      | Mutants |
| ------------------------------------------------------------------------- | ------: |
| `packages/features/keyboard/src/linux/engine/keys/combination_engine.lua` |    1657 |
| `packages/features/keyboard/src/linux/shortcuts/key_combinations.lua`     |    1169 |
| `apps/ergoptia/src/linux/shortcuts/ui/menu/shortcuts.lua`                 |    1046 |
| `packages/features/keyboard/src/linux/engine/keys/combinations_scope.lua` |     871 |
| `packages/features/keyboard/src/linux/engine/layers/nav_layer.lua`        |     581 |
| `apps/ergoptia/src/linux/shortcuts/ui/action_picker/bridge.lua`           |     571 |
| `apps/ergoptia/src/linux/keyboard/ui/menu_key_combinations.lua`           |     444 |
| `packages/features/keyboard/src/linux/shortcuts/caps_word_auto_off.lua`   |     391 |
| `packages/features/keyboard/src/linux/shortcuts/wrap_on_type.lua`         |     256 |
| `packages/features/keyboard/src/linux/engine/tap_copy.lua`                |     174 |
| `apps/ergoptia/src/linux/shortcuts/ui/user_action_editor.lua`             |     155 |
| `apps/ergoptia/src/linux/shortcuts/ui/user_workflows_bridge.lua`          |     144 |
| `packages/features/keyboard/src/linux/engine/layers/nav_layer_save.lua`   |     134 |
| `packages/features/keyboard/src/linux/shortcuts/wrap_symbol_settings.lua` |      80 |
| `apps/ergoptia/src/linux/keyboard/ui/keyboard_map.lua`                    |      71 |
| `packages/features/keyboard/src/linux/shortcuts/caps_word_contacts.lua`   |      69 |
| `apps/ergoptia/src/linux/shortcuts/ui/sequences_editor.lua`               |      49 |
| `packages/features/keyboard/src/linux/shortcuts/layout_switch.lua`        |      43 |
| `apps/ergoptia/src/linux/keyboard/ui/typed_layout.lua`                    |      12 |

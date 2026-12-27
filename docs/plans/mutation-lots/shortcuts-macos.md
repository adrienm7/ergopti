# Mutation lot: shortcuts-macos

Shortcuts, script control, menus. Branch `mutation/shortcuts-macos-tests`. Tests: macos. Rules: [README.md](README.md).

## State on 27 December, 02:00 (two agents on `script_control.lua`)

The figures below replace those of « Work to do ». Each was measured with a narrow list of tests, the
ones that load the file plus the new ones. A last run with the whole configuration is to be done.
« Equivalent » means a survivor with a written reason, not yet in the lot's configuration and, except
for the four files of the second block, not yet judged again with `--check-equivalents`.

| File                                                                              | Killed / total | Equivalent | Open |
| --------------------------------------------------------------------------------- | -------------: | ---------: | ---: |
| `script_control.lua`                                                              |    1940 / 2229 |         20 |  269 |
| `keyboard_shortcuts.lua`                                                          |    1353 / 1430 |         77 |    0 |
| `refusal_retry.lua`                                                               |      129 / 135 |          6 |    0 |
| `input_source_conflict.lua` (one invalid change)                                  |      128 / 131 |          2 |    0 |
| `personal_shortcuts.lua`                                                          |        89 / 89 |          0 |    0 |
| `bindings.lua` (two more killed by hand, not measured again)                      |     906 / 1014 |        106 |    0 |
| `init.lua`                                                                        |      377 / 398 |         21 |    0 |
| `layer_wheel.lua`                                                                 |      115 / 126 |         11 |    0 |
| `tap_keys.lua`                                                                    |      249 / 259 |         10 |    0 |
| `physical_history_context.lua`, `timed_pause_owner.lua`, the other small adapters |            all |          0 |    0 |
| `physical_observation_clock.lua`                                                  |      172 / 178 |          6 |    0 |
| `physical_shortcut_hook.lua`                                                      |      469 / 497 |         28 |    0 |
| `star_slot.lua`                                                                   |      438 / 465 |         27 |    0 |
| `sequences.lua`                                                                   |      323 / 334 |         11 |    0 |
| `ui/menu/scope.lua`                                                               |      387 / 387 |          0 |    0 |
| `ui/menu/user_workflows.lua`                                                      |      127 / 130 |          3 |    0 |
| `ui/menu/shortcuts.lua`                                                           |     944 / 1007 |         63 |    0 |
| `ui/menu/utils.lua`                                                               |      805 / 815 |         10 |    0 |
| `ui/action_picker/init.lua`                                                       |      551 / 597 |         46 |    0 |
| `ui/script_action_picker.lua`, `sequences_editor.lua`, `step_value_prompt.lua`    |            all |          0 |    0 |

Left: the open changes of `script_control.lua`; add the equivalents to the lot's configuration and the
new test folders to its `tests` list; one run with `--check-equivalents` and no budget; `verify-change`.

Bugs fixed on this branch, each with its test:

- a modifier let go during a pause stayed held, so the next lone tap was ignored (macOS);
- a script-control watchdog that was refused logged a table address instead of the answer;
- a shortcut macOS had refused could not be set to « None ».

Seen and not fixed: `windows/engine/sequences/runtime.ahk` returns early while suspended, so a modifier
let go then stays held (read, not run; lot `shortcuts-windows`). `ui/menu/shortcuts.lua` builds a menu
item for every listed shortcut and shows only the wrap one.

To resume: measure one file with a narrow list, from a checkout run by a normal user,

```bash
node tools/mutation/run.cjs <copy of the lot configuration, outside the checkout, with one source and its tests> --report=<file outside the checkout>
```

## Work to do

State at 16:23 UTC: 1,537 of 10,757 mutants judged (14 %), score 55.3 % on those, 687 survivors, 219 of them reached by no test. A file marked « N of M » is partly measured (an even 1/8 sample, plus what full runs reached), « all » is complete. « not measured » has no verdict at all. Run the file again before writing against it: only `shortcuts-macos.survivors.tsv` lists the survivors known so far.

| File                                      | Measured     |   Score | Survivors | No test reaches |
| ----------------------------------------- | ------------ | ------: | --------: | --------------: |
| `engine/script_control.lua`               | 278 of 2,227 |  64.0 % |       100 |               0 |
| `engine/keyboard_shortcuts.lua`           | 178 of 1,429 |  61.2 % |        69 |               0 |
| `engine/bindings.lua`                     | 127 of 1,014 |  59.1 % |        52 |               0 |
| `ui/menu/shortcuts.lua`                   | 125 of 1,003 |  64.8 % |        44 |               0 |
| `ui/menu/utils.lua`                       | 102 of 815   |  74.5 % |        26 |               0 |
| `ui/action_picker/init.lua`               | 75 of 597    |  66.7 % |        25 |               0 |
| `adapters/physical_shortcut_hook.lua`     | 62 of 497    |  59.7 % |        25 |               0 |
| `engine/star_slot.lua`                    | 58 of 465    |  72.4 % |        16 |               0 |
| `engine/init.lua`                         | 49 of 398    |  55.1 % |        22 |               0 |
| `ui/menu/scope.lua`                       | 48 of 382    |  64.6 % |        17 |               0 |
| `engine/sequences.lua`                    | 43 of 339    |  58.1 % |        18 |               0 |
| `adapters/physical_history_context.lua`   | 35 of 280    |  62.9 % |        13 |               0 |
| `engine/tap_keys.lua`                     | 32 of 259    |  75.0 % |         8 |               0 |
| `adapters/physical_observation_clock.lua` | 23 of 178    |  60.9 % |         9 |               0 |
| `engine/refusal_retry.lua`                | 17 of 135    |  64.7 % |         6 |               0 |
| `engine/input_source_conflict.lua`        | 17 of 131    |  93.8 % |         1 |               0 |
| `ui/menu/user_workflows.lua`              | all          |   0.0 % |       130 |             130 |
| `engine/layer_wheel.lua`                  | 16 of 126    |  81.2 % |         3 |               0 |
| `engine/personal_shortcuts.lua`           | all          |   0.0 % |        89 |              89 |
| `ui/script_action_picker.lua`             | 10 of 76     |  70.0 % |         3 |               0 |
| `adapters/physical_context_probe.lua`     | 6 of 50      |  66.7 % |         2 |               0 |
| `engine/timed_pause_owner.lua`            | 5 of 38      |  20.0 % |         4 |               0 |
| `ui/sequences_editor.lua`                 | 4 of 37      |  50.0 % |         2 |               0 |
| `adapters/modifier_flag_masks.lua`        | 3 of 23      |  66.7 % |         1 |               0 |
| `adapters/auto_click_native.lua`          | 2 of 13      |   0.0 % |         2 |               0 |
| `adapters/physical_lifecycle_event.lua`   | 1 of 13      | 100.0 % |         0 |               0 |
| `adapters/sequence_host.lua`              | 1 of 8       | 100.0 % |         0 |               0 |
| `ui/step_value_prompt.lua`                | 1 of 5       | 100.0 % |         0 |               0 |

### How it was measured

- The lane was given only the unit tests that load a file of the lot (a load probe over all of tests/unit), listed in the lot's configuration. A test outside that list could still kill a survivor through a file it loads indirectly.
- « No test reaches » is a lower bound: the tool takes the nearest executed line above, so a function no test calls still counts as reached.
- Each agent writes new test files under tests/unit of the macOS driver and reruns its file with `--file=<path> --report=<json>`.
- Many survivors are log statements and log strings: assert them through the recorded logger where the line is the only trace of a refusal, otherwise list them as equivalent with the reason.

### Where the survivors are

- `engine/script_control.lua`: `pause_all` 26, `request_pause_transition` 15, `M.start` 7, `resume_all` 4, `commit_pause_state` 3, `complete_pause_transition` 3, `M.capture_action_delivery_guard` 3, `dispatch_action` 3, `handle_key` 3, `M.stop` 3
- `engine/keyboard_shortcuts.lua`: `set_action` 7, `start_physical` 6, `bind_slot` 6, `M.start` 6, `physical_receipt_current` 4, `M.available_slots` 4, `catalogue_keys` 3, `physical_admission` 3, `M.capture_action_delivery_guard` 3, `M.stop` 3
- `engine/bindings.lua`: `start_bindings` 9, `M.resume_after_pause` 6, `M.stop` 4, `(file top)` 3, `reopen_children_for_start` 3, `acquire_hotkey` 3, `release_hotkey_identity` 2, `call_child_lifecycle` 2, `read_child_boolean` 2, `rollback_reopened_children` 2
- `ui/menu/shortcuts.lua`: `M.build` 15, `build_wrap_symbols_submenu` 8, `key_combination_count` 7, `pretty_key` 6, `make_shortcut_item` 3, `read_shortcut_posture` 2, `rollback_shortcut_row` 1, `(file top)` 1, `wrap_symbol_count` 1
- `ui/menu/utils.lua`: `M.ask_menu_item_parameter` 7, `M.ask_workflow_parameter` 3, `M.normalize_shortcut` 2, `M.prompt_shortcut` 2, `M.ask_parameter_value` 2, `M.picker_parameter_fields` 2, `(file top)` 1, `M.parse_shortcut_input` 1, `M.shortcut_to_config_string` 1, `M.ask_vision_parameter` 1
- `ui/action_picker/init.lua`: `M.open` 22, `close_session` 2, `(file top)` 1
- `adapters/physical_shortcut_hook.lua`: `M.new` 25
- `engine/star_slot.lua`: `deliver` 5, `M.refresh` 4, `(file top)` 1, `registry` 1, `current` 1, `project` 1, `M.start` 1, `M.reason` 1, `M.stop` 1
- `engine/init.lua`: `(file top)` 3, `run_binding_start_transaction` 3, `start_after_aggregate_shutdown` 2, `recover_layout_rebind` 2, `start_sequences` 2, `M.resume_bindings` 2, `M.rebind_for_layout` 2, `invalidate_binding_lifecycle` 1, `stop_children` 1, `M.start` 1
- `ui/menu/scope.lua`: `M.new` 16, `M.keyboard_group_rows` 1
- `engine/sequences.lua`: `(file top)` 11, `M.read_config` 3, `M.step_of` 1, `build` 1, `M.on_key_down` 1, `M.on_pointer` 1
- `adapters/physical_history_context.lua`: `M.new` 11, `finite` 1, `information` 1
- `engine/tap_keys.lua`: `M.capture_action_delivery_guard` 2, `(file top)` 1, `walk_assignments` 1, `load_configuration` 1, `M.get_action` 1, `M.has_assignments` 1, `M.decide` 1
- `adapters/physical_observation_clock.lua`: `M.bind_history_scope` 6, `M.now` 2, `legacy_sample` 1
- `engine/refusal_retry.lua`: `M.new` 6
- `engine/input_source_conflict.lua`: `(file top)` 1
- `ui/menu/user_workflows.lua`: `M.open` 72, `host_for` 20, `push` 14, `action_ids` 10, `close` 7, `(file top)` 5, `M.window` 2
- `engine/layer_wheel.lua`: `acquire` 2, `M.start` 1
- `engine/personal_shortcuts.lua`: `ensure_file` 50, `M.open` 23, `M.load` 10, `(file top)` 3, `resolve_path` 2, `M.get_path` 1
- `ui/script_action_picker.lua`: `M.open` 3
- `adapters/physical_context_probe.lua`: `M.snapshot` 2
- `engine/timed_pause_owner.lua`: `M.install` 1, `controller` 1, `M.start` 1, `M._reset` 1
- `ui/sequences_editor.lua`: `write` 1, `claimed` 1
- `adapters/modifier_flag_masks.lua`: `M.option` 1
- `adapters/auto_click_native.lua`: `M.frontmost` 1, `M.preferred_languages` 1

### Tasks

Six agents, each owning its source files. Paths are under tests/unit.

1. **Script control** — `engine/script_control.lua`, `engine/timed_pause_owner.lua`. Imitate `shortcuts/engine/script_control/test_paused_script_control_dispatch_fence.lua` and `test_pause_ends_capsword.lua`.
   - Pause stops every owner once and resume restores each; a failed owner leaves the whole transaction rolled back.
   - A paused script runs only its script-control chords.
2. **Configured keyboard shortcuts** — `engine/keyboard_shortcuts.lua`, `engine/refusal_retry.lua`, `engine/input_source_conflict.lua`, `engine/personal_shortcuts.lua`. Imitate `shortcuts/engine/keyboard/test_edit_transaction.lua` and `test_refusal_retry_cleanup.lua`.
   - A refused binding keeps the previous one, is retried within its bound and is reported once.
   - An unknown action or slot is named to the user and binds nothing.
   - `personal_shortcuts.lua` is loaded by no test: it creates the user's file only when absent, never overwrites it, and reports a file that fails to load.
3. **Bindings and lifecycle** — `engine/bindings.lua`, `engine/init.lua`, `engine/layer_wheel.lua`, `engine/tap_keys.lua`. Imitate `shortcuts/engine/bindings/test_start_transaction.lua`, `shortcuts/engine/lifecycle/test_start_transaction.lua`, `shortcuts/engine/physical/test_tap_keys.lua`.
   - A start that fails halfway releases what it took; stop releases everything once.
4. **Physical input** — `adapters/*`, `engine/star_slot.lua`, `engine/sequences.lua`. Imitate `shortcuts/engine/physical/test_slots.lua`, `shortcuts/engine/sequences/test_sequences_contract.lua`, `shortcuts/engine/star_slot/test_policy.lua`.
   - A key is judged by the history of the same keyboard only; an unreadable event is let through, never swallowed.
5. **Shortcut menu** — `ui/menu/shortcuts.lua`, `ui/menu/scope.lua`, `ui/menu/user_workflows.lua`. Imitate `menu/ui/shortcuts/test_scope_rows.lua` and `test_configured_shortcut_labels.lua`.
   - Each row shows the configured key and state, and its click applies that change or says why not.
   - `user_workflows.lua` is loaded by no test: opening it lists the actions, one window at a time, and closing releases it.
6. **Menu helpers and windows** — `ui/menu/utils.lua`, `ui/action_picker/init.lua`, `ui/script_action_picker.lua`, `ui/sequences_editor.lua`, `ui/step_value_prompt.lua`. Imitate `shortcuts/ui/test_controller_retention.lua` and `shortcuts/engine/sequences/test_sequences_editor_window.lua`.
   - A picker returns the chosen action once; closing it chooses nothing.

### Suspected bugs

None identified: this session judged mutants and did not investigate any survivor as a defect.

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                                            | Mutants |
| ------------------------------------------------------------------------------- | ------: |
| `packages/features/shortcuts/src/macos/engine/script_control.lua`               |    2227 |
| `packages/features/shortcuts/src/macos/engine/keyboard_shortcuts.lua`           |    1429 |
| `packages/features/shortcuts/src/macos/engine/bindings.lua`                     |    1014 |
| `apps/ergoptia/src/macos/shortcuts/ui/menu/shortcuts.lua`                       |    1003 |
| `apps/ergoptia/src/macos/shortcuts/ui/menu/utils.lua`                           |     815 |
| `apps/ergoptia/src/macos/shortcuts/ui/action_picker/init.lua`                   |     597 |
| `packages/features/shortcuts/src/macos/adapters/physical_shortcut_hook.lua`     |     497 |
| `packages/features/shortcuts/src/macos/engine/star_slot.lua`                    |     465 |
| `packages/features/shortcuts/src/macos/engine/init.lua`                         |     398 |
| `apps/ergoptia/src/macos/shortcuts/ui/menu/scope.lua`                           |     382 |
| `packages/features/shortcuts/src/macos/engine/sequences.lua`                    |     339 |
| `packages/features/shortcuts/src/macos/adapters/physical_history_context.lua`   |     280 |
| `packages/features/shortcuts/src/macos/engine/tap_keys.lua`                     |     259 |
| `packages/features/shortcuts/src/macos/adapters/physical_observation_clock.lua` |     178 |
| `packages/features/shortcuts/src/macos/engine/refusal_retry.lua`                |     135 |
| `packages/features/shortcuts/src/macos/engine/input_source_conflict.lua`        |     131 |
| `apps/ergoptia/src/macos/shortcuts/ui/menu/user_workflows.lua`                  |     130 |
| `packages/features/shortcuts/src/macos/engine/layer_wheel.lua`                  |     126 |
| `packages/features/shortcuts/src/macos/engine/personal_shortcuts.lua`           |      89 |
| `apps/ergoptia/src/macos/shortcuts/ui/script_action_picker.lua`                 |      76 |
| `packages/features/shortcuts/src/macos/adapters/physical_context_probe.lua`     |      50 |
| `packages/features/shortcuts/src/macos/engine/timed_pause_owner.lua`            |      38 |
| `apps/ergoptia/src/macos/shortcuts/ui/sequences_editor.lua`                     |      37 |
| `packages/features/shortcuts/src/macos/adapters/modifier_flag_masks.lua`        |      23 |
| `packages/features/shortcuts/src/macos/adapters/auto_click_native.lua`          |      13 |
| `packages/features/shortcuts/src/macos/adapters/physical_lifecycle_event.lua`   |      13 |
| `packages/features/shortcuts/src/macos/adapters/sequence_host.lua`              |       8 |
| `apps/ergoptia/src/macos/shortcuts/ui/step_value_prompt.lua`                    |       5 |

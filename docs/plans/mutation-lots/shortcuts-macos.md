# Mutation lot: shortcuts-macos

Shortcuts, script control, menus. Branch `mutation/shortcuts-macos`. Tests: macos. Rules: [README.md](README.md).

## Work to do

State at 15:08 UTC: 0 of 10,757 mutants judged (0 %), score 0.0 % on those, 0 survivors, 0 of them reached by no test. A file marked « N of M » is partly measured (an even sample, plus what a full run reached); « not measured » has no verdict at all. Run the file again before writing against it: only `shortcuts-macos.survivors.tsv` lists the survivors known so far.

| File                                      | Measured     | Score | Survivors | No test reaches |
| ----------------------------------------- | ------------ | ----: | --------: | --------------: |
| `engine/script_control.lua`               | not measured |     — |         — |               — |
| `engine/keyboard_shortcuts.lua`           | not measured |     — |         — |               — |
| `engine/bindings.lua`                     | not measured |     — |         — |               — |
| `ui/menu/shortcuts.lua`                   | not measured |     — |         — |               — |
| `ui/menu/utils.lua`                       | not measured |     — |         — |               — |
| `ui/action_picker/init.lua`               | not measured |     — |         — |               — |
| `adapters/physical_shortcut_hook.lua`     | not measured |     — |         — |               — |
| `engine/star_slot.lua`                    | not measured |     — |         — |               — |
| `engine/init.lua`                         | not measured |     — |         — |               — |
| `ui/menu/scope.lua`                       | not measured |     — |         — |               — |
| `engine/sequences.lua`                    | not measured |     — |         — |               — |
| `adapters/physical_history_context.lua`   | not measured |     — |         — |               — |
| `engine/tap_keys.lua`                     | not measured |     — |         — |               — |
| `adapters/physical_observation_clock.lua` | not measured |     — |         — |               — |
| `engine/refusal_retry.lua`                | not measured |     — |         — |               — |
| `engine/input_source_conflict.lua`        | not measured |     — |         — |               — |
| `ui/menu/user_workflows.lua`              | not measured |     — |         — |               — |
| `engine/layer_wheel.lua`                  | not measured |     — |         — |               — |
| `engine/personal_shortcuts.lua`           | not measured |     — |         — |               — |
| `ui/script_action_picker.lua`             | not measured |     — |         — |               — |
| `adapters/physical_context_probe.lua`     | not measured |     — |         — |               — |
| `engine/timed_pause_owner.lua`            | not measured |     — |         — |               — |
| `ui/sequences_editor.lua`                 | not measured |     — |         — |               — |
| `adapters/modifier_flag_masks.lua`        | not measured |     — |         — |               — |
| `adapters/auto_click_native.lua`          | not measured |     — |         — |               — |
| `adapters/physical_lifecycle_event.lua`   | not measured |     — |         — |               — |
| `adapters/sequence_host.lua`              | not measured |     — |         — |               — |
| `ui/step_value_prompt.lua`                | not measured |     — |         — |               — |

### How it was measured

- The lane was given only the unit tests that load a file of the lot (a load probe over all of tests/unit), listed in the lot's configuration. A test outside that list could still kill a survivor through a file it loads indirectly.
- « No test reaches » is a lower bound: the tool takes the nearest executed line above, so a function no test calls still counts as reached.
- Each agent writes new test files under tests/unit of the macOS driver and reruns its file with `--file=<path> --report=<json>`.
- Many survivors are log statements and log strings: assert them through the recorded logger where the line is the only trace of a refusal, otherwise list them as equivalent with the reason.

### Where the survivors are

### Tasks

Six agents, each owning its source files. Paths are under tests/unit.

1. **Script control** — `engine/script_control.lua`, `engine/timed_pause_owner.lua`. Imitate `shortcuts/engine/script_control/test_paused_script_control_dispatch_fence.lua` and `test_pause_ends_capsword.lua`.
   - Pause stops every owner once and resume restores each; a failed owner leaves the whole transaction rolled back.
   - A paused script runs only its script-control chords.
2. **Configured keyboard shortcuts** — `engine/keyboard_shortcuts.lua`, `engine/refusal_retry.lua`, `engine/input_source_conflict.lua`, `engine/personal_shortcuts.lua`. Imitate `shortcuts/engine/keyboard/test_edit_transaction.lua` and `test_refusal_retry_cleanup.lua`.
   - A refused binding keeps the previous one, is retried within its bound and is reported once.
   - An unknown action or slot is named to the user and binds nothing.
3. **Bindings and lifecycle** — `engine/bindings.lua`, `engine/init.lua`, `engine/layer_wheel.lua`, `engine/tap_keys.lua`. Imitate `shortcuts/engine/bindings/test_start_transaction.lua`, `shortcuts/engine/lifecycle/test_start_transaction.lua`, `shortcuts/engine/physical/test_tap_keys.lua`.
   - A start that fails halfway releases what it took; stop releases everything once.
4. **Physical input** — `adapters/*`, `engine/star_slot.lua`, `engine/sequences.lua`. Imitate `shortcuts/engine/physical/test_slots.lua`, `shortcuts/engine/sequences/test_sequences_contract.lua`, `shortcuts/engine/star_slot/test_policy.lua`.
   - A key is judged by the history of the same keyboard only; an unreadable event is let through, never swallowed.
5. **Shortcut menu** — `ui/menu/shortcuts.lua`, `ui/menu/scope.lua`, `ui/menu/user_workflows.lua`. Imitate `menu/ui/shortcuts/test_scope_rows.lua` and `test_configured_shortcut_labels.lua`.
   - Each row shows the configured key and state, and its click applies that change or says why not.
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

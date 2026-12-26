# Mutation lot: keyboard-macos-engine

Key handling, layers and their settings. Branch `mutation/keyboard-macos-engine`. Tests: macos. Rules: [README.md](README.md).

## Work to do

State at 16:23 UTC: 2,430 of 11,399 mutants judged (21 %), score 63.2 % on those, 895 survivors, 0 of them reached by no test. A file marked « N of M » is partly measured (an even 1/8 sample, plus what full runs reached), « all » is complete. « not measured » has no verdict at all. Run the file again before writing against it: only `keyboard-macos-engine.survivors.tsv` lists the survivors known so far.

| File                                | Measured       |  Score | Survivors | No test reaches |
| ----------------------------------- | -------------- | -----: | --------: | --------------: |
| `init.lua`                          | 1,172 of 9,370 | 55.1 % |       526 |               0 |
| `layers/nav_layer.lua`              | 249 of 1,020   | 70.7 % |        73 |               0 |
| `layers/script_chord_rules.lua`     | all            | 83.3 % |        42 |               0 |
| `layers/scope_layer.lua`            | all            | 74.1 % |        50 |               0 |
| `layers/nav_layer_save.lua`         | all            | 57.7 % |        63 |               0 |
| `composed_text.lua`                 | all            | 56.8 % |        64 |               0 |
| `capsword_auto_off.lua`             | all            | 63.2 % |        35 |               0 |
| `layers/script_chord_catalogue.lua` | all            | 81.4 % |        11 |               0 |
| `capsword_reports.lua`              | all            | 81.8 % |         8 |               0 |
| `network_download.lua`              | all            | 74.2 % |         8 |               0 |
| `capsword_output.lua`               | all            | 44.0 % |        14 |               0 |
| `keys/capslock_chord_evidence.lua`  | all            | 92.3 % |         1 |               0 |

### How it was measured

- The lane was given only the unit tests that load a file of the lot (a load probe over all of tests/unit), listed in the lot's configuration. A test outside that list could still kill a survivor through a file it loads indirectly.
- `script_chord_catalogue.lua`, `composed_text.lua` and `capsword_output.lua` are loaded by almost every test; for them only the tests under keyboard, shortcuts and the menu's shortcut and tap-hold folders were run.
- « No test reaches » is a lower bound: the tool takes the nearest executed line above, so a function no test calls still counts as reached.
- Each agent writes new test files under tests/unit of the macOS driver and reruns its file with `--file=<path> --report=<json>`.
- Many survivors are log statements and log strings: assert them through the recorded logger where the line is the only trace of a refusal, otherwise list them as equivalent with the reason.

### Where the survivors are

- `init.lua`: `M.set_enabled` 46, `M.regenerate` 42, `(file top)` 37, `M.init` 25, `probe_guardian_for_recovery` 18, `activate_lease_generation` 16, `perform_settled_layout_refresh` 15, `start_lease_bound_inputs` 11, `run_lease_recovery_attempt` 11, `apply_bulk_settings_transaction` 10
- `layers/nav_layer.lua`: `source_ports_current` 14, `project_configured_inputs` 14, `(file top)` 9, `karabiner_event` 8, `keystroke_events` 5, `M.load` 5, `manipulators_for` 3, `resolution_label` 2, `M.build_rule` 2, `error_where` 2
- `layers/script_chord_rules.lua`: `sequence_keys` 26, `M.plan_or_default` 4, `M.sequence_var` 4, `sentinel_of` 3, `holder_index` 3, `froms_of` 1, `M.apply_sequence` 1
- `layers/scope_layer.lua`: `replace` 20, `remove` 16, `M.inverse` 8, `M.import` 5, `(file top)` 1
- `layers/nav_layer_save.lua`: `M.save` 18, `M.apply_text` 14, `reconcile_wheel` 9, `request_regeneration` 8, `M.iso_field` 5, `M.studio_nav` 5, `M.layer_keys` 3, `(file top)` 1
- `composed_text.lua`: `joins_previous` 40, `scan` 21, `M.last_start` 3
- `capsword_auto_off.lua`: `M.apply_state` 15, `declared_kinds` 5, `M.set_observer` 5, `on_this_platform` 3, `compile_state` 3, `(file top)` 2, `copy_value` 2
- `layers/script_chord_catalogue.lua`: `M.get` 9, `M.defaults` 2
- `capsword_reports.lua`: `(file top)` 3, `judge` 2, `M.running` 1, `M.action` 1, `M.chord` 1
- `network_download.lua`: `M.describe_failure` 4, `M.command` 4
- `capsword_output.lua`: `M.report` 8, `M.set_observer` 5, `(file top)` 1
- `keys/capslock_chord_evidence.lua`: `(file top)` 1

### Tasks

Six agents. Agents 1 to 5 share `init.lua` by function and write separate test files; agent 6 owns every other file. Paths are under tests/unit.

1. **Enable and disable** — `init.lua`: `M.set_enabled`, `commit_enable_transition`, `persist_enabled_flag`, the legacy-conflict offer and removal. Imitate `keyboard/engine/enable_transaction/test_exact_disable.lua` and `test_legacy_rules_offer.lua`.
   - Each refusal of enable or disable leaves the previous state on disk and in memory, and answers the caller exactly once.
   - A callback that raises does not stop the others.
2. **Regeneration and layout changes** — `M.regenerate`, `perform_settled_layout_refresh`, `settled_layout_refresh_mode`, `retain_regeneration_for_layout`, the deferred restart. Imitate `keyboard/engine/lease/test_regenerate_active_lease_transaction.lua`.
   - A layout change during a regeneration replays it once, with the new layout, and drops the stale result.
   - A failed redeploy keeps the rules in force and reports the failure.
3. **Lease and guardian recovery** — `activate_lease_generation`, `run_lease_recovery_attempt`, the guardian probe and poll functions, `start_lease_bound_inputs`. Imitate `keyboard/engine/guardian_recovery/test_guardian_auto_recovery.lua`.
   - Inputs start only with a confirmed live lease and stop when it is lost.
   - Probes and polls give up at their bound, cancel their timers, and a late answer changes nothing.
4. **Lifecycle** — `M.init`, `M.pause`, `M.resume`, `M.stop_lease`, `stop_local_resources`, `M.revoke`, `M.shutdown`, `M._owned.*`. Imitate `keyboard/engine/lease/test_regenerate_pause_guard.lua`.
   - Each resource started by init is released once by stop, revoke and shutdown, also after a partial start.
   - Init refuses a second call and an invalid dependency.
5. **Settings the user edits** — the `M.set_*` setters, `apply_bulk_settings_transaction`, `M.restore_settings`, `M.save_recommended_keys`, `M.import_recommended_keys`, `back_up_settings_source`. Imitate `keyboard/engine/enable_transaction/test_setter_disk_commit.lua` and `test_bulk_owner_bulk_settings.lua`.
   - A value outside its domain is refused and nothing is written.
   - A refused write or redeploy restores the previous settings; the backup exists before the source is replaced.
6. **Layers and small modules** — `layers/*`, `capsword_*.lua`, `composed_text.lua`, `network_download.lua`, `keys/capslock_chord_evidence.lua`. Imitate `keyboard/engine/rules/test_nav_layer_rule.lua`, `keyboard/engine/test_nav_layer_save.lua` and `settings/test_capsword_auto_off_settings.lua`.
   - The navigation layer rule refuses a malformed binding or registry with its message, and describes each resolution (keystroke, repeat count, handler) in the rule it builds.
   - A malformed chord list, sparse index or non-integer key code is refused, not half used.
   - Removing or restoring the layer file reports unreadable, changed, refused and unverified apart.
   - A missing or malformed script-chord catalogue or key registry raises naming the file.
   - A raising CapsWord observer is logged and the policy still applies.

### Suspected bugs

None identified: this session judged mutants and did not investigate any survivor as a defect.

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                                            | Mutants |
| ------------------------------------------------------------------------------- | ------: |
| `packages/features/keyboard/src/macos/engine/init.lua`                          |    9370 |
| `packages/features/keyboard/src/macos/engine/layers/nav_layer.lua`              |    1020 |
| `packages/features/keyboard/src/macos/engine/layers/script_chord_rules.lua`     |     252 |
| `packages/features/keyboard/src/macos/engine/layers/scope_layer.lua`            |     193 |
| `packages/features/keyboard/src/macos/engine/layers/nav_layer_save.lua`         |     149 |
| `packages/features/keyboard/src/macos/engine/composed_text.lua`                 |     148 |
| `packages/features/keyboard/src/macos/engine/capsword_auto_off.lua`             |      95 |
| `packages/features/keyboard/src/macos/engine/layers/script_chord_catalogue.lua` |      59 |
| `packages/features/keyboard/src/macos/engine/capsword_reports.lua`              |      44 |
| `packages/features/keyboard/src/macos/engine/network_download.lua`              |      31 |
| `packages/features/keyboard/src/macos/engine/capsword_output.lua`               |      25 |
| `packages/features/keyboard/src/macos/engine/keys/capslock_chord_evidence.lua`  |      13 |

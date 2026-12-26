# Mutation lot: keyboard-macos-engine

Key handling, layers and their settings. Branch `mutation/keyboard-macos-engine`. Tests: macos. Rules: [README.md](README.md).

## Work to do

State at 15:08 UTC: 1,425 of 11,399 mutants judged (13 %), score 57.5 % on those, 605 survivors, 0 of them reached by no test. A file marked « N of M » is partly measured (an even sample, plus what a full run reached); « not measured » has no verdict at all. Run the file again before writing against it: only `keyboard-macos-engine.survivors.tsv` lists the survivors known so far.

| File                                | Measured       |   Score | Survivors | No test reaches |
| ----------------------------------- | -------------- | ------: | --------: | --------------: |
| `init.lua`                          | 1,172 of 9,370 |  55.1 % |       526 |               0 |
| `layers/nav_layer.lua`              | 128 of 1,020   |  67.2 % |        42 |               0 |
| `layers/script_chord_rules.lua`     | 31 of 252      |  74.2 % |         8 |               0 |
| `layers/scope_layer.lua`            | 25 of 193      |  56.0 % |        11 |               0 |
| `layers/nav_layer_save.lua`         | 18 of 149      |  72.2 % |         5 |               0 |
| `composed_text.lua`                 | 18 of 148      |  88.9 % |         2 |               0 |
| `capsword_auto_off.lua`             | 12 of 95       |  50.0 % |         6 |               0 |
| `layers/script_chord_catalogue.lua` | 7 of 59        |  57.1 % |         3 |               0 |
| `capsword_reports.lua`              | 6 of 44        | 100.0 % |         0 |               0 |
| `network_download.lua`              | 4 of 31        |  75.0 % |         1 |               0 |
| `capsword_output.lua`               | 3 of 25        |  66.7 % |         1 |               0 |
| `keys/capslock_chord_evidence.lua`  | 1 of 13        | 100.0 % |         0 |               0 |

### How it was measured

- The lane was given only the unit tests that load a file of the lot (a load probe over all of tests/unit), listed in the lot's configuration. A test outside that list could still kill a survivor through a file it loads indirectly.
- `script_chord_catalogue.lua`, `composed_text.lua` and `capsword_output.lua` are loaded by almost every test; for them only the tests under keyboard, shortcuts and the menu's shortcut and tap-hold folders were run.
- « No test reaches » is a lower bound: the tool takes the nearest executed line above, so a function no test calls still counts as reached.
- Each agent writes new test files under tests/unit of the macOS driver and reruns its file with `--file=<path> --report=<json>`.
- Many survivors are log statements and log strings: assert them through the recorded logger where the line is the only trace of a refusal, otherwise list them as equivalent with the reason.

### Where the survivors are

- `init.lua`: `M.set_enabled` 46, `M.regenerate` 42, `(file top)` 37, `M.init` 25, `probe_guardian_for_recovery` 18, `activate_lease_generation` 16, `perform_settled_layout_refresh` 15, `start_lease_bound_inputs` 11, `run_lease_recovery_attempt` 11, `apply_bulk_settings_transaction` 10
- `layers/nav_layer.lua`: `project_configured_inputs` 14, `M.load` 5, `manipulators_for` 3, `keystroke_events` 2, `resolution_label` 2, `M.build_rule` 2, `error_where` 2, `(file top)` 1, `source_ports_current` 1, `karabiner_event` 1
- `layers/script_chord_rules.lua`: `sequence_keys` 5, `M.plan_or_default` 1, `froms_of` 1, `holder_index` 1
- `layers/scope_layer.lua`: `remove` 5, `replace` 3, `(file top)` 1, `M.import` 1, `M.inverse` 1
- `layers/nav_layer_save.lua`: `M.apply_text` 2, `reconcile_wheel` 1, `M.save` 1, `M.iso_field` 1
- `composed_text.lua`: `scan` 2
- `capsword_auto_off.lua`: `(file top)` 2, `M.apply_state` 2, `on_this_platform` 1, `M.set_observer` 1
- `layers/script_chord_catalogue.lua`: `M.get` 2, `M.defaults` 1
- `network_download.lua`: `M.describe_failure` 1
- `capsword_output.lua`: `M.report` 1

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

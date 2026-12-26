# Mutation lot: keyboard-macos-engine

Key handling, layers and their settings. Branch `mutation/keyboard-macos-engine`. Tests: macos. Rules: [README.md](README.md).

## Under way

State on 27 December, 00:11 (Paris). Branch `mutation/keyboard-macos-engine-tests`. The table of 25 December (2,430 mutants judged, 63.2 %) is replaced by the figures of each part below; no run of the whole lot was made since, so there is no score of the lot.

### How to resume

```bash
npm run test:mutation-drivers -- tools/mutation/modules/keyboard-macos-engine.mutation.json \
  --file='**/engine/init.lua' --budget=3000 --report=/tmp/engine.json
```

- `init.lua` holds 9,370 mutants: share it by line range, as below. The tool has no such filter; a preload does it without touching the tool (`node -r <file> tools/mutation/run.cjs ...`): it wraps `LISTERS['.lua']` of `tools/mutation/lanes.cjs` and keeps the mutants whose `line` is in the wanted ranges. Verdicts and cache keys stay the tool's own.
- To go fast, give each writer a copy of the configuration outside the checkout, reduced to the test files that reach its lines.
- An edit of `init.lua` throws away all its verdicts: correct its bugs together, last.
- Before each commit, `VERIFY_CHANGE_SCOPE=<file of the changed paths, NUL-separated>` with `node tools/test/test-code-quality-ratchet.cjs` and `node tools/test/test-product-name-literals.cjs`: a `describe` body of more than 80 lines and an export no other file names are refused.

### Bugs

- Corrected: a settings edit whose rules could not be deployed left `config.toml` at the refused values; a `tap_hold.toml` held by another program locked every keyboard setting until the next launch.
- Open, minor: a refused disable can be answered `(false, "ready")` when the lease controller gives no reason (`init.lua`, `finish_recovery`).
- Open, minor: the caller of a failed bulk edit is answered before the inverse deployment ends (`init.lua`, `reject_bulk_settings_candidate`); an edit started from the callback is refused as busy.

### Enable, disable, setters: `init.lua` 296-361, 3289-3444, 3676-4219, 4938-5701

**Agent 1: enable and disable, legacy rules, setters (init.lua 296-361, 3289-3444, 3676-4219, 4938-5701)**

**Done**

- Tests written for every function of the part: `enable_transaction/test_{enabled_requests_refused, enabled_publication_once,
disable_after_installer, disable_refused, disable_file_recovery, enable_refused, enable_file_recovery, legacy_rules_refusals,
setting_accessors, remap_state_readers, owned_runtime_requests, recommended_refusals}.lua`, over
  `tests/support/keyboard/{enabled_state_world, remap_setting_cases}.lua`.
- Setters and readers (3676-3742, 4938-5701), measured with the lane before test_recommended_refusals.lua and the edit_document cases existed:
  787 mutants, 629 killed, 115 alive, 43 not run. Of the 115, most are debug lines of a committed setting; those of 5585-5662 belong to the
  recommended keys, whose tests came after and are not measured yet.
- 296-361 and 3289-3444: screened (below), survivors handled, a last pass is left.

**Under way**

- 3743-4219 (`M.set_enabled`): screened up to line 3924, survivors handled one by one.

**For a successor**

- The lane takes 10 to 30 s a mutant here, for a survivor meets every case. A screening of one process runs only the cases that reach the line:
  `a1.go.sh <name> <from-to[,..]> <earlier tsv or -> <test file names>` writes `a1q/<name>.tsv`.
  It is no verdict of the lane: only the lane's numbers count. It needs `node a1_mutants.cjs a1_mutants.lua` again
  after any edit of init.lua.
- The commit hook regenerates the two test counts of apps/site; the working copy keeps the measured ones, so they always show as modified: never add them.
- Suspected defect: a1.bugs.md.
- Equivalents found are in a1.equivalents.json.

### Regeneration and layout changes: `init.lua` 362-431, 494-643, 1180-1540, 2846-3191, 6340-6901

**Agent 2: regeneration and layout changes (init.lua 362-431, 494-643, 1180-1540, 2846-3191, 6340-6901)**

Tests: packages/features/keyboard/tests/macos/unit/engine/regeneration/ (10 files), fixture
apps/ergoptia/src/macos/tests/support/keyboard/regeneration_fixture.lua.

- Measured with a quick harness that takes the mutants of the tool's own lister, new tests only, before the last additions:
  362-431 and 494-643: 153 of 184 killed. The survivors of 402-427, 495-541 have since received tests, not measured again.
- Under way: 1180-1540, 2846-3191, 6340-6901, first measure running; survivors to close or prove equivalent.
- Equivalents: not written yet.

### Lease and guardian recovery: `init.lua` 432-493, 644-1179, 1541-2845

**Agent 3: lease and guardian recovery (engine/init.lua 432-493, 644-1179, 1541-2845)**

**Done (tests written and green, committed)**

- `guardian_recovery/test_lease_input_release.lua`, `test_lease_input_mount.lua`: stop_lease_bound_inputs, rollback, start_lease_bound_inputs.
- `test_lease_activation_refusals.lua`, `test_lease_activation_intents.lua`: activate_lease_generation, start_or_join_lease_activation, input-start fence.
- `test_recovery_attempts.lua`, `test_recovery_series.lua`: run_lease_recovery_attempt, schedule, begin, on_lease_phase, timer cleanup.
- `test_guardian_questions.lua`, `test_guardian_wait_callers.lua`, `test_recovery_layout_barrier.lua`: probe, poll, waiters, layout deferral.

**Measured**

- 432-493 and 644-850 with the first version of the two input files only: 263/320 killed, 57 alive. Most of the 57 are aimed at by later files;
  not measured again since. Nothing else is measured.

**A successor must know**

- Two bugs in a3.bugs.md (a layout change during the guardian poll stops recovery for good). No test pins that behavior.
- Fixtures: tests/support/keyboard/lease_inputs_probe.lua (inputs, fence, faults), recovery_probe.lua (timers, guardian questions, faults).
- Equivalent candidates: 447 `-1` -> `-2` (the gesture backlog never holds two), 455 `_state` (never nil there), `already-started` and `inputs-ready`
  (reasons read only on refusal), layout_guard raising (the guard calls nothing that can raise).

### Lifecycle: `init.lua` 1-295, 3192-3288, 3445-3675, 6902-7880

No status written yet; see the commits.

### Bulk settings, backups, restore: `init.lua` 4220-4937, 5702-6339

**Agent 5: settings the user edits (init.lua 4220-4937, 5702-6339; 1,898 mutants)**

Tests: packages/features/keyboard/tests/macos/unit/engine/settings_edit/ (16 files, 120 cases, all green and committed).
Support: tests/support/keyboard/settings_edit_fixture.lua (recorded save, files, deploy, log) and navigation_inventory_fixture.lua.

**Done**

- Tests written for every function of the part, the navigation inventory (5735-6012) included.
- Measured with an early version of the tests: 5702-5734 + 6013-6078 + 4220-4267: 135 killed of 140. The 5 alive got tests since, except
  6078 `return 0 -> nil` (equivalent: `tonumber(nil) or 0` is 0).
- 4268-4600: 260 killed of 339, before test_scope_layer, test_scope_backup, test_edit_ownership and test_edit_retry existed.

**Under way**

- Measuring 4220-4937 again, by function, with only the settings_edit tests selected (a5.mutation.json).

**Left**

- Measure 4601-4937, 6079-6339 and 5735-6012 (736 mutants, never measured); list the equivalents.
- a5.full.mutation.json also selects the older tests that reach these lines: run the last survivors with it.

**To know**

- The three bugs are in a5.bugs.md; the tests pin none of the wrong behavior.
- Editing a test file throws away the kills it gave: add cases in a new file while measuring.

### Every other file of the lot

**Agent 6: layers and small modules (every file of the lot but init.lua)**

Done, committed (a18ef37c31..9fd0cc0fba, branch lot-a6). Nothing under way, nothing left alive.

Last run over the eleven files together, short test list (own files and nine existing ones), 2,029 of 2,029 judged:
1,983 killed, 46 listed equivalent, 0 alive, 0 not run. 223 of the verdicts were kept from earlier runs.

| File                              | Killed | Equivalent |
| --------------------------------- | -----: | ---------: |
| layers/nav_layer.lua              |    986 |         34 |
| layers/script_chord_rules.lua     |    248 |          4 |
| layers/scope_layer.lua            |    190 |          3 |
| layers/nav_layer_save.lua         |    149 |          0 |
| composed_text.lua                 |    144 |          4 |
| capsword_auto_off.lua             |     95 |          0 |
| layers/script_chord_catalogue.lua |     59 |          0 |
| capsword_reports.lua              |     44 |          0 |
| network_download.lua              |     30 |          1 |
| capsword_output.lua               |     25 |          0 |
| keys/capslock_chord_evidence.lua  |     13 |          0 |

Left to the coordinator: copy a6.equivalents.json (46 entries) into the lot's configuration, then the full list with
--check-equivalents (not run here: the listed equivalents were left out of the last run, all 46 having survived an earlier one).
Suspected bug: a6.bugs.md (one, low priority).

For a successor: tests/support/keyboard/recorded_module.lua loads a module against doubles and a recorded logger;
nav_layer_world.lua scripts the files and the loader of nav_layer.lua before it loads, so a malformed
layer can be stated; scope_layer_fixture.lua is a disk in memory under the real writer.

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

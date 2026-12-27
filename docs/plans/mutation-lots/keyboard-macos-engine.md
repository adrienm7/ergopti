# Mutation lot: keyboard-macos-engine

Key handling, layers and their settings. Branch `mutation/keyboard-macos-engine`. Tests: macos. Rules: [README.md](README.md).

## Under way

State on 27 December, 01:42 (Paris). Branch `mutation/keyboard-macos-engine-tests`. The table of 25 December (2,430 mutants judged, 63.2 %) is replaced by the figures of each part below; no run of the whole lot was made since, so there is no score of the lot.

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
- Corrected, each with its test: a settings write that raised could leave the refused values on the disk; a layout change while the guardian awaited its approval ended the recovery for good; a resume overtaken by a quit was told that it had succeeded; a refused disable could be explained by « ready »; the log counted combinations never set; a layout change during a quit could bind shortcuts again.
- Open, minor: the caller of a failed bulk edit is answered before the inverse deployment ends (`init.lua`, `reject_bulk_settings_candidate`); an edit started from the callback is refused as busy.
- Open, minor: an accent inside a flag emoji counts as one cursor step (`composed_text.lua`, Windows counts two); pinned in `test_composed_text_boundaries.lua`.
- To decide: a resume that a disable overtakes is still told `true, "no-live-lease"`.

The equivalents were argued from the code; the run with `--check-equivalents` that judges them again is still to do. Those with an `occurrence` only fit a run of the whole file: on a slice by lines they can leave out another mutant. The equivalents of `revoke` about `onboarding-stop-rejected` deserve a second reading: they are a shutdown guard that its only provider cannot reach today.

### Enable, disable, setters: `init.lua` 296-361, 3289-3444, 3676-4219, 4938-5701

**Agent 1: enable and disable, legacy rules, setters (init.lua 296-361, 3289-3444, 3676-4219, 4938-5701)**

**Done**

- Tests for every function of the part, in `enable_transaction/`: test*enabled*{requests*refused,publication_once,late_answers},
  test_disable*{after*installer,refused,file_recovery}, test_enable*{refused,file_recovery}, test_legacy_rules_refusals, test_setting_accessors,
  test_remap_state_readers, test_owned_runtime_requests, test_recommended_refusals; support in
  `tests/support/keyboard/{enabled_state_world,remap_setting_cases}.lua`.
- Measured by the lane with this folder's tests only: 1,836 mutants, 1,693 killed, 143 listed equivalent, 0 alive, 0 not run. By part (killed + equivalent):
  296-361 65 + 10; legacy rules 3289-3444 138 + 4; readers 3676-3742 71 + 0; M.set_enabled 3743-4219 760 + 72; setters 4938-5701 659 + 57.
- The equivalents are in a1.equivalents.json, « occurrence » counted over the whole init.lua. The lane left them out; a screening
  saw each survive, --check-equivalents was not run. A run limited by LINES counts occurrences among its own lines only, so entries can miss their mutant
  there: a1_renum.cjs renumbers them for such a run.

**Left**

- Add the entries of a1.equivalents.json to the lot's configuration, then the lane's full run.

**For a successor**

- The commit hook regenerates the two test counts of apps/site; the working copy keeps the measured ones, so they always show as modified: never add them.
- The screening: `a1.go.sh <name> <from-to[,..]> <earlier tsv or -> <test file names>` writes `a1q/<name>.tsv`; it runs
  only the cases that reach the line, in one process, 1 s a mutant instead of 10 to 30. Any part of init.lua can use it.
- Suspected defect: a1.bugs.md.

### Regeneration and layout changes: `init.lua` 362-431, 494-643, 1180-1540, 2846-3191, 6340-6901

**Agent 2: regeneration and layout changes (init.lua 362-431, 494-643, 1180-1540, 2846-3191, 6340-6901)**

Tests: packages/features/keyboard/tests/macos/unit/engine/regeneration/ (10 files), fixture
apps/ergoptia/src/macos/tests/support/keyboard/regeneration_fixture.lua.

Commits cdd1b464f1..38558ed86f on lot-a2; nothing uncommitted.

Measured on the committed tests, quick harness over the mutants of the tool's own lister (1,782):
| Lines | Mutants | Killed | Equivalent | Alive |
| 362-431 | 63 | 61 | 2 | 0 |
| 494-643 | 121 | 110 | 11 | 0 |
| 1180-1540 | 468 | 408 | 60 | 0 |
| 2846-3191 | 422 | 370 | 52 | 0 |
| 6340-6901 | 708 | 661 | 47 | 0 |
Confirmed with the official tool on 362-431 and 494-643 only (171 killed of 184, the 13 others are the listed equivalents).
Left: the official run over the other lines with the whole test list; put a2.equivalents.json in the lot's configuration.
Trap: a run limited with LINES renumbers the "occurrence" of an equivalent, so a listed one can show as a survivor there.
Good to know: some mutants of 1278, 1334-1337, 6443 and 6594 are killed only by existing files
(layout/test_activation_layout_barrier_layout_fenced_activation_intent.lua, layout/test_virtual_keyboard_choice_source.lua,
enable_transaction/test_bulk_owner_snapshots.lua): keep them in the test list. Two small suspected bugs: a2.bugs.md.

### Lease and guardian recovery: `init.lua` 432-493, 644-1179, 1541-2845

**Agent 3: lease and guardian recovery (engine/init.lua 432-493, 644-1179, 1541-2845)**

All tests are committed on lot-a3 (last commit 18f80d86d3), green, quality 0. Nothing is under way.

**Measured with the real tool (tools/mutation)**

- 960-1160: 203/248 killed, 20 alive, 17 not run, 8 left out as listed equivalents (see the caution below).
- 2409-2560 (run_lease_recovery_attempt): 188/210 killed, 22 alive.

**Screened in process only (a3q/quick.lua, agent 1's method), not by the real tool: judged / killed / alive / equivalent**

- stop_lease_bound_inputs 72/70/0/2; input-start failure and rollback 101/101/0/0; start_lease_bound_inputs 186/182/0/4;
  refresh_managed_output_set 22/22/0/0; activate_lease_generation 268/236/14/18; start_or_join_lease_activation 58/37/14/7
- cleanup and cancel_lease_recovery 123/116/1/6; defer for layout 56/51/4/1; block reason, environment, observation 52/46/6/0
- waiters and queue helpers 177/125/28/24; enable waiter and replay 71/53/16/2; regeneration poll and probe 224/190/30/4
- probe_guardian_for_recovery 192/146/26/20; run_lease_recovery_attempt 210/187/18/5; schedule_lease_recovery 95/82/7/6
- schedule_guardian_status_poll 86/67/13/6; begin and resume after layout 75/65/10/0; on_lease_phase 128/111/11/6
- Lines 1162-1179 were not judged. Tests were added after some of these screenings, so a few alive may be dead.

**Left**

- Run the real tool over the whole range with the full test list, then judge the equivalents with --check-equivalents.
- Alive mutants: a3q/left.json ([line, operator, original, replacement, nth]). Many repeat a check made elsewhere (current record, current wait);
  not listed as equivalent because that was not proven one by one. Worth a test first: 1573 (two helpers held at once), 1716 (loss after teardown),
  1836-1872 (bulk edit waiters), 1996-2020 (a switch saved for later), 2332 (0 -> 1), 2479 (timer cleanup before a typing wait), 978.

**A successor must know**

- Two bugs in a3.bugs.md: a layout change while a recovery polls the guardian stops that recovery for good. No test pins it.
- a3.equivalents.json has 111 entries, never judged by --check-equivalents. Their `occurrence` counts over the whole file: the `mut` wrapper filters
  lines before counting, so on a slice the entries can name the wrong mutant. Use them only on a run of the whole file.
- Fixtures: tests/support/keyboard/lease_inputs_probe.lua (inputs, fence, faults), recovery_probe.lua (timers, guardian questions, faults).
- The in-process screener skips a case when a condition of several lines stops before the mutant's line: such a survivor needs the real tool.

### Lifecycle: `init.lua` 1-295, 3192-3288, 3445-3675, 6902-7880

**Agent 4, lifecycle (init.lua 1-295, 3192-3288, 3445-3675, 6902-7880; 1,635 mutants)**

- Done: every function of the part. 17 test files in packages/features/keyboard/tests/macos/unit/engine/lifecycle_resources/
  over apps/ergoptia/src/macos/tests/support/keyboard/remap_lifecycle.lua (one recording port per collaborator).
- Verdicts: 1,530 killed, 105 alive and listed equivalent in a4.equivalents.json, by a pre-screen in one
  process (a4x/quick.lua), NOT by the official tool. The official tool has judged with the final files only lines
  190, 3199, 6953-6956 and 7730-7745: 44 killed of 44.
- Left: the official run over all the lines, with the equivalents in the configuration; decide the suspected bug (a4.bugs.md).
- Successor: 34 of the equivalents are progress log lines. The pre-commit hook regenerates two site JSON files that count test
  files, which changes the tool's data digest and so its cached verdicts.

### Bulk settings, backups, restore: `init.lua` 4220-4937, 5702-6339

**Agent 5: settings the user edits (init.lua 4220-4937, 5702-6339; 1,898 mutants)**

Tests: packages/features/keyboard/tests/macos/unit/engine/settings_edit/ (18 files, all green and committed).
Support: tests/support/keyboard/settings_edit_fixture.lua and navigation_inventory_fixture.lua.

**Done (killed / judged, with only the settings_edit tests selected)**

- 4220-4267 + 5702-5734 + 6013-6078 (clone, publish, snapshot, restore): 139 / 140, 1 equivalent.
- 4268-4600 (save, deploy, recovery, lifecycle boundary): 334 / 339, 5 equivalent.
- 6079-6339 (clear, reset, scope, copy): 215 / 222; 6 debug lines equivalent; 6208 has a test since (test_admitted_source), measured again.
- 5735-5850 (inventory: settings, catalogues): 305 / 324. 5851-6012 (inventory: file, layer, switch-on): 390 / 412.
  test_navigation_edges.lua was written for these survivors (commit b6ba218168 says 306 by mistake: it is 305).

**Under way**

- a5loop.sh measures 4601-4937, 6079-6339 and 5735-6012 again with the two new files.

**Left**

- Equivalents of the inventory (checks that owned() or current() asks again before anything is given): a5.eq.list.json, then
  `node a5.eq.cjs` rewrites a5.equivalents.json.
- The full test list was not run on this part.

**To know**

- The three bugs are in a5.bugs.md; bug 3 (caller answered before the inverse deploy) is still open; no test pins the wrong behavior.
- A test that forces a private state (desk.force) stands for the lifecycle changing while a port is asked.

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

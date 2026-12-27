# Mutation lot: keyboard-macos-engine

Key handling, layers and their settings. Branch `mutation/keyboard-macos-engine`. Tests: macos. Rules: [README.md](README.md).

## Under way

**Last pushed SHA the hook accepted: `99d9ca1e2b180b552c45940c94c21a3c1a41940b`.** One Windows test was red there under Wine, `test_duration_transaction.ahk`; it is red on ff096b65e4 too, and dev corrects it (57f8b571a6). 244 Windows test files were left to the Windows CI.

Corrections of the shipped code, each in its own commit with a test seen red first (`git log --grep='^fix(keyboard)' ff096b65e4..`):

1. put config.toml back when an edit fails
2. keep settings usable when tap_hold.toml is held
3. resume the remap after a layout change
4. refuse a resume that a quit overtakes
5. give settings back after a write that raised
6. say why Karabiner could not be switched off
7. count only the key combinations that are set
8. ignore a layout change once Ergopti is quitting
9. end a regeneration whose lease token raises
10. recover a lease lost while a new layout settles
11. start no work after a quit accepted midway
12. start no lease once a stop overtook the runtime

State on 27 December, 09:22 (Paris). Branch `mutation/keyboard-macos-engine-tests`.

### Official measurement, equivalents judged too, on the code of this branch

- The eleven other files: 100.00 %, 1621 mutants, {"killed": 1598, "equivalent": 20, "timeout": 3}.
- `init.lua`, shard 8 of 8: {"killed": 1001, "equivalent": 79, "survived": 4}.
- `init.lua`, shard 7 of 8: not finished.
- `init.lua`, shard 6 of 8: not finished.
- `init.lua`, shard 5 of 8: not finished.
- `init.lua`, shard 4 of 8: not finished.
- `init.lua`, shard 3 of 8: {"killed": 1004, "equivalent": 77, "survived": 4}.
- `init.lua`, shard 2 of 8: {"killed": 1001, "equivalent": 82, "survived": 2}.
- `init.lua`, shard 1 of 8: {"killed": 1014, "equivalent": 65, "survived": 6}.

The first pass over shards 8 to 4, on 886384550e, left nine survivors: one missing test, one piece of dead code and seven claims of equivalence. A second reader then refuted four of those claims and 32 of 89 older ones. Each refuted claim has a test, or fell with the bugs that made it false.
`init.lua` was judged on 99d9ca1e2b: 4,339 of its 8,677 mutants, 16 survivors, none of them a bug seen so far.

- Seven (lines 2258, 2640, 3556, 6216, 6352 and 6380 twice) have a test since, seen red on the mutant.
- Five (lines 810, 1155, 1189, 2760, 3558) are listed as equivalents, the last five of the configuration. Nobody but their author has read them: a second reader refuted four of the seven claims made the same way before.
- Four are to study: 2258 `false -> true` (the answer of a refused guardian question), 2929 `return false -> true`, 6216 `not is_current_lifecycle(context.epoch) -> false` after the pause query, 6473 `false -> true` (the answer of a runtime ready after a stop).

### What is left

1. Kill or explain the four survivors above, and have the five new equivalents read by someone else.
2. Judge shards 7, 6, 5 and 4, then the others again: the configuration and three test files changed since, and a changed JSON file discards every verdict of a checkout. Keep the configuration outside the checkout to avoid that.
3. Run the whole lot once with `--check-equivalents`, without `--file` nor `--shard`: only that run names the stale equivalents.
4. Merge `dev`, then delete this page and `keyboard-macos-engine.survivors.tsv` (its lines are those of 25 December) and run `npm run -s test:code-quality-ratchet` on the whole tree.

`init.lua` holds 7,598 lines and the ratchet refuses more than 7,600. `keyboard-macos-runtime` adds its AI lines there after this lot.

### How to resume

```bash
node -r <path>/nearest-killers.cjs tools/mutation/run.cjs tools/mutation/modules/keyboard-macos-engine.mutation.json \
  --file='**/engine/init.lua' --shard=<i>/8 --check-equivalents --workers=5 --report=init-<i>.json
```

- `nearest-killers.cjs` stands at the root of the branch `coordination`. It only changes the order of the tests: 20 mutants of shard 8 judged again without it gave 20 times the same verdict. A shard takes 10 to 20 minutes with it, days without it.
- To go fast, give each writer a copy of the configuration outside the checkout, reduced to the test files that reach its lines.
- An edit of `init.lua` throws away all its verdicts: correct its bugs together, last.
- Before each commit, `VERIFY_CHANGE_SCOPE=<file of the changed paths, NUL-separated>` with `node tools/test/test-code-quality-ratchet.cjs` and `node tools/test/test-product-name-literals.cjs`: a `describe` body of more than 80 lines and an export no other file names are refused.

### Bugs

- Corrected: a settings edit whose rules could not be deployed left `config.toml` at the refused values; a `tap_hold.toml` held by another program locked every keyboard setting until the next launch.
- Corrected, each with its test: a settings write that raised could leave the refused values on the disk; a layout change while the guardian awaited its approval ended the recovery for good; a resume overtaken by a quit was told that it had succeeded; a refused disable could be explained by « ready »; the log counted combinations never set; a layout change during a quit could bind shortcuts again.
- Corrected too: a lease lost while a new layout settles never came back; a lease token that raised left a regeneration unanswered.
- Open, minor: the caller of a failed bulk edit is answered before the inverse deployment ends (`init.lua`, `reject_bulk_settings_candidate`); an edit started from the callback is refused as busy.
- Open, minor: an accent inside a flag emoji counts as one cursor step (`composed_text.lua`, Windows counts two); pinned in `test_composed_text_boundaries.lua`.
- Removed: the navigation inventory of the remap bridge and its observer, dead since the physical shortcuts editor went (maintainer decision of 2026-12-01).
- To decide: a resume that a disable overtakes is still told `true, "no-live-lease"`.

Three readers who had written none of the equivalents tried to refute each of them (27 December): 23 fell and have a test or left with dead code. The run with `--check-equivalents` over the whole lot is still to do. An `occurrence` only fits a run of the whole file.

- Corrected after a second review: with the owned runtime, a quit, a stop or a disable accepted while a build waited for its processes did not prevent a new lease (« start no lease once a stop overtook the runtime »); a quit accepted inside the startup or inside a build left a layout refresh, a wizard timer, a build or an unanswered caller behind (« start no work after a quit accepted midway »). Read in the real controller and reproduced with doubles, not seen on a Mac.
- Open, minor: a settings edit and a layout change both received inside a startup that then fails make the next quit refuse itself. Nothing in the code produces that order.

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

- The six equivalents a second reader refuted (424, 425, 426, 468, 478, 484) are killed by test_enable_saved_twice.lua and test_enabled_outcome_lines.lua
  (one-process screening, not the lane). a1.equivalents.json still lists them and the removed navigation inventory: the lot's configuration is right, not it.

**Left**

- The lane's full run.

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

Second round: the six refuted equivalents (review ids 85, 86, 276, 312, 313, 332) are killed by
regeneration/test_layout_reentry.lua (quick harness, 6/6).

### Lease and guardian recovery: `init.lua` 432-493, 644-1179, 1541-2845

**Agent 3: lease and guardian recovery (engine/init.lua 432-493, 644-1179, 1541-2845)**

All tests are committed on lot-a3 (last commit 6dde3cae72), green, quality 0. Nothing is under way.

**Third pass (review of the equivalents)**

- Bug fixed in begin_lease_recovery with test_loss_during_layout_change.lua (1a59b118ed): a lease lost while a layout settles is recovered.
- test_guardian_wait_reentry.lua kills 594, 600, 601, 612 and 685. 677, 686 and 699 are equivalent, new reasons in review/A.reworded.json.
- a3.equivalents.json is out of date: the lot's configuration is the reference.

**Second pass (the 198 alive of the report, 221 lines in a3q/left.json, plus 17 mutants of 1162-1179: 238 mutants)**

- Screened in process, not by the real tool: 96 killed (51 were already dead, 45 by new cases), 140 listed equivalent with a proof,
  2 alive (line 2638, see below). No mutant of the part is left without a verdict.
- New file test_recovery_crossed_events.lua; cases added to test_guardian_leftovers, test_lease_activation_refusals and \_intents.

**Measured with the real tool in the first pass only**

- 960-1160: 203/248 killed; 2409-2560: 188/210 killed. The second pass was not measured with it.

**A successor must know**

- a3.equivalents.json now has 251 entries: the 111 already in the lot's configuration, then 140 new ones. --check-equivalents has judged none.
  `occurrence` counts over the whole file: use them on a run of the whole file only.
- Line 2638 (`recovery.waiting_for_guardian = true` in schedule_guardian_status_poll) is NOT equivalent on the fixed engine of 03f38b4c19: the fix
  reads that flag. a3.test_guardian_poll_attempt.lua kills it. It is red on the old engine of this worktree, so it is not
  committed: add it on the lot's branch, in tests/macos/unit/engine/guardian_recovery/test_guardian_poll_attempt.lua.
- The 547 cases of the eleven files pass on the fixed engine (in process). The proofs were written against the old one; the fix only touches
  defer_lease_recovery_for_layout.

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

**Agent 5: settings the user edits (init.lua 4220-4937, 5702-6339; 1,898 mutants): finished**

Every mutant judged with the settings_edit tests: 1,864 killed, 34 alive, all 34 listed as equivalent in a5.equivalents.json.

- 4220-4267 + 5702-5734 + 6013-6078: 139 / 140. 4268-4600: 334 / 339. 4601-4937: 459 / 461. 6079-6339: 216 / 222. 5735-6012: 716 / 736.
- The older tests that reach these lines (a5.full list: enable*transaction, guardian_recovery/test_bulk*\*, two of rules) kill none of
  the 28 non-log equivalents either. The 6 debug lines were not run against them. The full list of the lot was not run.

Tests: packages/features/keyboard/tests/macos/unit/engine/settings_edit/ (17 files). Support: tests/support/keyboard/
settings_edit_fixture.lua and navigation_inventory_fixture.lua.

To know

- Bugs: a5.bugs.md; 1 and 2 are fixed on lot-fix, 3 is open.
- desk.force and Fixture.upvalue reach private state for guards no public call can trip today.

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

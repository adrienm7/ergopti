# Mutation lot settings-windows: handover

Branch `mutation/settings-windows`. Lane `windows` (AutoHotkey, under Wine),
configuration `tools/mutation/modules/settings-windows.mutation.json`. Scope:
the `settings`, `onboarding`, `apps` and `dictionary` folders of the Windows
driver and the Windows sources of the apps, dictionary and i18n packages:
46 files, 28121 mutants.

## State on 27 December: start here

The work went on on `mutation/keyboard-macos-runtime-tests`, after its commit `7faae9b63a`. The sections below are older, but for « Traps ».

**No official score yet.** The 323 open mutants were settled by hand under Wine: killed by a new test, or proven equivalent. The measure of
`settings/engine/io.ahk` was stopped by the quota while it judged; no verdict of it is kept.

| Source                                                                                                                       | State                                                                             |
| ---------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------- |
| `registry.ahk`, `shortcuts.ahk`, `feature_io.ahk`                                                                            | every open mutant settled, equivalents read twice                                 |
| `gesture_registration.ahk`, `finish.ahk`, `cleanup.ahk`, `cloner_core.ahk`, `i18n.ahk`                                       | every open mutant settled, equivalents read once; 44 of `finish.ahk` never judged |
| `scope.ahk`, `send_input_parameter.ahk`, `registry_cache.ahk`                                                                | tests on the doubtful parts, equivalents read twice, never measured in full       |
| `webview.ahk`, `answers.ahk`, `start_at_login.ahk`                                                                           | every mutant tried, half tried, a third tried                                     |
| `encryptor_core.ahk`, `bundled_apps.ahk`, `picker.ahk`, `layer.ahk`, `dictionary.ahk`, `locale.ahk`, `paths_editor/init.ahk` | tests on chosen mutants, never measured                                           |
| `io.ahk`, `write_lease.ahk` and the six files of `migration/` never measured                                                 | **nothing done: first, they write and move the user's settings**                  |

Left, in this order:

1. Measure `io.ahk` and `migration/`, then the other files, with the repaired tool: `git checkout 56288bac93 -- tools/mutation ':!tools/mutation/modules'`, not
   committed. The first coverage takes about 80 minutes on four busy cores.
2. Refute the entries of `settings-windows.to-review.json` (152, `onboarding`, `apps`, `dictionary`, `i18n` and `cleanup.ahk`), then move the true ones to the
   configuration. Each names one mutant. The second reading of the first 76 refuted four and found a bug.
3. Mutants known to be open: `registry_cache.ahk` lines 187, 194, 199 and 200 (they need a compiled driver, or a program folder without its TOML parser);
   `start_at_login.ahk` line 22; `encryptor_core.ahk`, `Body <= 0` and `Source := Buffer(0)`; `picker.ahk`, the two conditions that read a version.
4. The final run with `--check-equivalents` and no budget.

Seen, not fixed (read in the code, not reproduced):

- `settings/engine/io.ahk` near line 1666 compares the magic key with its default without its case: a full save could leave out « Ù » when the default is « ù »;
- the Encryptor does not wipe the decrypted text from memory when the file cannot be published;
- `start_at_login.ahk`: at the root of a drive the working folder is `X:`, the current folder of that drive, not its root;
- the wizard's page gets no answer when a gesture reservation is lost during the launch (`_Onboarding_StartGestureAuto` throws).

Fixed on the way, each with a test seen red first: a registry delete under an unknown root raised; a lone half of a character swallowed the next one in « send text »;
the cleanup window failed without a word; the magic key kept its old label when only its case changed; a login shortcut whose program is gone broke the search for conflicts.

## Command

```bash
node tools/mutation/run.cjs tools/mutation/modules/settings-windows.mutation.json \
	--workers=3 --mutant-budget=10 --report=<json>
# Some files only (a glob), coverage and verdicts being kept:
#   --file='{<source>,<source>}'
# Final run: no --mutant-budget, with --check-equivalents.
```

The last run (second group) also used the speed repair of the lane, restored and
not committed here: `git restore --source=f534da20ba tools/mutation/ahk-batch.cjs
tools/mutation/ahk-compose.cjs` from `origin/mutation/tool-ahk`.

## State

- Second group (11 files): 88.77 %, 3201 mutants: 2497 killed, 323 survived,
  307 not judged within the budget. No test was written for these survivors yet.
- First group (12 files): 85.68 % before its tests; 115 of its 132 survivors and
  uncovered mutants then got a test and 17 an equivalence reason.
- 24 of 46 files have a score from the repaired tool; 22 were never measured by it.
- 323 survivors or uncovered mutants are open on the scored files.
- The first estimate (one mutant in sixteen, old tool, before most tests) was
  75.58 %. Its survivors are obsolete.
- `settings-windows.survivors.tsv` lists, with the configuration's placeholders:
  `survived` / `uncovered` (open), `equivalent-recorded` (reason in the
  configuration), `killed-by-later-test` (first group: each was applied by hand
  against the new tests and is not re-run through the tool), and
  `cached-verdict-unchecked` (files no report covers: survivors found in the
  verdict cache; many are already killed by newer tests, check before writing).
- `settings/engine/io.ahk` and `settings/engine/migration/`: the cached survivors
  were all settled by hand (tests, or equivalents in the configuration), but the
  files have no full run.

## To do

- Kill the 323 survivors of the second group, `onboarding/ui/gesture_registration.ahk`,
  `settings/engine/registry.ahk` and `settings/ui/cleanup.ahk` first.
- Measure the files listed below, then the final run without budget and with
  `--check-equivalents`.
- Re-run the first group: its new tests were proved by hand only.
- Test files that no push gate has run: each push gate stops after 900 s. Run the
  left ones with `tools/test/run-ahk-wine-suite.cjs --files=<list> --budget=5400`
  before integrating (last such run, at 7f413b7ae9: 18393 passed, 0 failed,
  8 not executed).
- Two load-sensitive tests refused a push once and passed on rerun:
  `test_preview_window_reuse.ahk` (compares two durations) and
  `test_build_submenu.ahk` (a curl child still alive at the end).
- `test_base_delay.ahk` warns once per process, so it cannot run twice in one
  batch process and the mutants it reaches run apart.

## Decisions taken

- No guard of a configuration write, migration, restore or reset leaves the code,
  even one that decides nothing (parent's rule). `ReconcileOwnersLive` in
  `settings/engine/io.ahk` always returns true and was restored for that reason.
- Product fixes made by this lot, each in its own commit with its test: the
  bundled apps say which step failed, a forward-slash program name launches, a
  data-folder migration keeps the entry `paths.toml` names when it did not move.
- The fix keeping the comment of a line a settings save rewrites is the settings
  lot's (`mutation/settings`); it is not on this branch.

## Traps

- A case run twice in one process must boot a fresh configuration path: a boot is
  owned by its path for the whole process.
- The verdict cache (`.mutation-cache`) is not pushed; it lived in this session.
- A killed Windows run leaves Wine session folders and can leave
  `.ergopti_native_retirement_child_*.ahk` in the tests folder of the push
  worktree; `check-scans` then fails. Delete them, and never delete the session
  folder of a run still alive.
- Regenerate the site's file counts after adding test files.
- A background command stops at two hours; a rerun carries on from the cache.
- A shallow clone overflows the convention lint's commit listing: unshallow.

## Scores

| File                                                                   | Score at its last run | Open survivors | Not judged | Run       |
| ---------------------------------------------------------------------- | --------------------- | -------------- | ---------- | --------- |
| `{ergoptia.windows}/onboarding/ui/translate.ahk`                       | 100.00 % of 3         | 0              | 4          | translate |
| `{ergoptia.windows}/onboarding/engine/first_boot.ahk`                  | 100.00 % of 1         | 0              | 9          | group1    |
| `{i18n.package}/src/windows/product_names.ahk`                         | 100.00 % of 14        | 0              | 3          | group1    |
| `{ergoptia.windows}/onboarding/ui/core.ahk`                            | 0.00 % of 25          | 0              | 3          | group1    |
| `{ergoptia.windows}/onboarding/engine/import_request.ahk`              | 90.48 % of 42         | 0              | 0          | group1    |
| `{apps.package}/src/windows/strings.ahk`                               | 85.11 % of 47         | 0              | 0          | group1    |
| `{ergoptia.windows}/settings/engine/volume.ahk`                        | 87.93 % of 58         | 0              | 0          | group1    |
| `{ergoptia.windows}/dictionary/menu_rows.ahk`                          | 89.23 % of 65         | 0              | 0          | group1    |
| `{ergoptia.windows}/settings/engine/scope/global_scope.ahk`            | 100.00 % of 87        | 0              | 24         | group1    |
| `{apps.package}/src/windows/adapters/launcher.ahk`                     | 80.91 % of 110        | 0              | 2          | group1    |
| `{ergoptia.windows}/apps/ui/menu/apps.ahk`                             | 72.03 % of 143        | 0              | 0          | group1    |
| `{apps.package}/src/windows/adapters/bundled_apps_native.ahk`          | 88.62 % of 167        | 0              | 5          | group1    |
| `{ergoptia.windows}/settings/engine/preferences/personal_features.ahk` | 98.77 % of 163        | 0              | 23         | group1    |
| `{i18n.package}/src/windows/i18n.ahk`                                  | 95.50 % of 200        | 9              | 2          | group2    |
| `{ergoptia.windows}/onboarding/ui/gesture_registration.ahk`            | 68.87 % of 212        | 66             | 8          | group2    |
| `{ergoptia.windows}/settings/engine/shortcuts.ahk`                     | 84.19 % of 253        | 40             | 21         | group2    |
| `{apps.package}/src/windows/cloner_core.ahk`                           | 93.81 % of 291        | 18             | 0          | group2    |
| `{ergoptia.windows}/settings/engine/preferences/feature_io.ahk`        | 92.39 % of 276        | 21             | 18         | group2    |
| `{ergoptia.windows}/settings/engine/migration/migrate_respell.ahk`     | 100.00 % of 268       | 0              | 28         | group2    |
| `{ergoptia.windows}/onboarding/ui/finish.ahk`                          | 96.17 % of 261        | 10             | 44         | group2    |
| `{ergoptia.windows}/settings/engine/program_parameter.ahk`             | 100.00 % of 265       | 0              | 49         | group2    |
| `{ergoptia.windows}/settings/ui/cleanup.ahk`                           | 79.75 % of 316        | 64             | 2          | group2    |
| `{ergoptia.windows}/settings/engine/preferences/feature_state.ahk`     | 100.00 % of 189       | 0              | 133        | group2    |
| `{ergoptia.windows}/settings/engine/registry.ahk`                      | 72.54 % of 346        | 95             | 2          | group2    |

## Never measured by the repaired tool

- `{apps.package}/src/windows/bundled_app_entry.ahk` (4 mutants)
- `{apps.package}/src/windows/encryptor_core.ahk` (407 mutants)
- `{i18n.package}/src/windows/locale.ahk` (415 mutants)
- `{ergoptia.windows}/onboarding/engine/start_at_login.ahk` (430 mutants)
- `{ergoptia.windows}/settings/engine/publication/registry_cache.ahk` (510 mutants)
- `{ergoptia.windows}/onboarding/ui/answers.ahk` (531 mutants)
- `{dictionary.package}/src/windows/engine/layer.ahk` (540 mutants)
- `{apps.package}/src/windows/bundled_apps.ahk` (576 mutants)
- `{ergoptia.windows}/settings/engine/send_input_parameter.ahk` (588 mutants)
- `{apps.package}/src/windows/engine/picker.ahk` (685 mutants)
- `{ergoptia.windows}/settings/engine/publication/write_lease.ahk` (707 mutants)
- `{ergoptia.windows}/settings/engine/scope/scope.ahk` (718 mutants)
- `{ergoptia.windows}/settings/engine/migration/unused_keys.ahk` (745 mutants)
- `{ergoptia.windows}/settings/engine/migration/migrate_records.ahk` (753 mutants)
- `{ergoptia.windows}/settings/ui/paths_editor/init.ahk` (828 mutants)
- `{ergoptia.windows}/onboarding/ui/webview.ahk` (838 mutants)
- `{dictionary.package}/src/windows/engine/dictionary.ahk` (1171 mutants)
- `{ergoptia.windows}/settings/engine/migration/legacy_folder_migration.ahk` (1230 mutants)
- `{ergoptia.windows}/settings/engine/migration/transition_runtime.ahk` (1648 mutants)
- `{ergoptia.windows}/settings/engine/migration/transition.ahk` (2300 mutants)
- `{ergoptia.windows}/settings/engine/migration/migrate.ahk` (4111 mutants)
- `{ergoptia.windows}/settings/engine/io.ahk` (4173 mutants)

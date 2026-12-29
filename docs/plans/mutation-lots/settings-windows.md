# Mutation lot settings-windows: handover

Branch `mutation/settings-windows`. Lane `windows` (AutoHotkey, under Wine),
configuration `tools/mutation/modules/settings-windows.mutation.json`. Scope:
the `settings`, `onboarding`, `apps` and `dictionary` folders of the Windows
driver and the Windows sources of the apps, dictionary and i18n packages:
46 files, 28121 mutants.

## State on 29 December: start here

Branch `mutation/settings-windows-fin`, from `dev` acfc93334a with the repaired tool.

**No official score yet.** What is done:

- The 152 entries that waited for a second reading were read by two fresh readers told to refute them: 123 hold and are in the configuration, one mutant each;
  23 were code that decided nothing, removed; 6 were refuted and got a test or lost their code. The list itself is gone.
- `settings/engine/io.ahk` and `settings/engine/migration/`, 14,942 mutants that no equivalent covers: the batches killed 10,801. The full run was stopped there,
  before it judged the others alone. The others are open: a batch can miss a kill, so they are not all survivors.
- The 47 entries that covered 249 mutants at once are gone. 115 of these mutants are named one by one, each read twice; the other 134 are measured again, since
  several were no equivalents (a value read after it was never set, text put in front of the journal, an empty shortcut that raised).
- The tests of the shortcuts, keyboard, layouts, gestures and hotstrings packages that call these files now judge them too: they never did, so mutants they
  kill passed for survivors.

Left, in this order: the open mutants of `io.ahk` and `migration/` (`migrate.ahk`, `ConfigMigrateBoot` first), the files never measured,
then the final run with `--check-equivalents` and no budget.

The mutants of `registry_cache.ahk`, `encryptor_core.ahk` and `picker.ahk` that were known to be open now have a test or a reason; the measure of `picker.ahk`
still has to confirm the condition that reads a version.

Under way on 29 December, 18:45 (Paris): tests for the open mutants of `io.ahk`, `migration/transition.ahk`, `migration/transition_runtime.ahk`,
`migration/legacy_folder_migration.ahk` and `ConfigMigrateBoot`. They are written, not proven yet, so not on this branch. `migrate_records.ahk`,
`migrate_respell.ahk`, `unused_keys.ahk` and the rest of `migrate.ahk` are settled: every open mutant got a test or a reason a second reader tried to refute.

Bugs fixed, each with a test seen red first:

- the scan for unused keys raised at startup on a line of text in brackets inside a string;
- a bracket in a comment, a quoted key or an inline table above the schema number made the migration refuse the file, or drop the comment beside the number;
- the Encryptor left the decrypted text in memory when its file could not be written;
- start at login from the root of a drive used the current folder of that drive;
- the wizard got no answer when a gesture start lost its reservation;
- the application picker dropped a selected application whose window closed while the list was read;
- earlier: a registry delete under an unknown root raised; a lone half of a character swallowed the next one in « send text »; the cleanup window failed without a
  word; the magic key kept its old label when only its case changed; a login shortcut whose program is gone broke the search for conflicts.

Not a bug: a magic key « Ù » is kept when the default is « ù », since AutoHotkey folds the case of A to Z only. A test says so.

To try on a real machine: start at login for a driver placed at the root of a drive, then a new session.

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

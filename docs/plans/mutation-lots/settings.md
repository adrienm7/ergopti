# Mutation lot settings: handover

Branch `mutation/settings`. Scope: `{settings,onboarding,dictionary,apps}` of the
shared tree and of the Linux and macOS drivers (not the Encryptor), and the Lua of
the i18n, dictionary and apps packages. Windows belongs to another lot. Lanes
`linux` and `macos`, configuration `tools/mutation/modules/settings.mutation.json`.

## Exact command

```sh
node tools/mutation/run.cjs tools/mutation/modules/settings.mutation.json \
  --file='<glob>' --workers=4 --report=<report.json>
```

The globs used, one run each: `apps/ergoptia/src/linux/{onboarding,apps,dictionary}/**`
and its `macos` twin (one folder per run), `packages/**`,
`apps/ergoptia/src/_shared/{apps,dictionary,onboarding}/**`,
`apps/ergoptia/src/_shared/settings/**`, `apps/ergoptia/src/linux/settings/**`,
`apps/ergoptia/src/macos/settings/**`.

## State

- 40482 mutants in the lot: 30772 killed, 368 justified as equivalent,
  291 survive, 9051 have no verdict for the current source.
- Measured again in full on 26 December: 21701 mutants. Their open survivors are
  the 20 of `linux settings`.
- The two interrupted parts mix verdicts run again with verdicts of 25 December on
  unchanged sources. Those figures are upper bounds for survivors: tests added
  since were not all run against them.
- `survived` in `settings.survivors.tsv` is current; `survived-earlier-run` has
  not been run again.
- The figures come from the verdict cache and the configuration, not from one tool
  run over the whole lot. One kill added last (the tap-hold switch page of
  `answers.lua`) was proven by applying the mutant by hand: it counts as killed and
  is listed as `killed-by-later-test`. The 2 mutants of the shared apps,
  dictionary and onboarding part without a verdict do not parse (invalid).

## Scores

| Part                                | Mutants | Killed | Equivalent | Survive | No verdict | Killed of judged | Run again on 26 December                                            |
| ----------------------------------- | ------- | ------ | ---------- | ------- | ---------- | ---------------- | ------------------------------------------------------------------- |
| driver onboarding, apps, dictionary | 10232   | 10046  | 186        | 0       | 0          | 100.00 %         | all, 100 %                                                          |
| packages                            | 6054    | 5968   | 86         | 0       | 0          | 100.00 %         | all; 98.87 % at the run, its 68 survivors justified since           |
| shared apps, dictionary, onboarding | 2631    | 2618   | 11         | 0       | 2          | 100.00 %         | all; 99.58 % at the run, its 11 survivors killed or justified since |
| linux settings                      | 2784    | 2741   | 23         | 20      | 0          | 99.28 %          | all; 99.28 %                                                        |
| macos settings                      | 7364    | 4106   | 14         | 89      | 3155       | 97.88 %          | interrupted (last progress line: macos: 2536 of 7364 mutants run)   |
| shared settings                     | 11417   | 5293   | 48         | 182     | 5894       | 96.68 %          | interrupted early (about 250 Linux mutants run)                     |

## Survivors and unjudged mutants per file

| File                                                                           | Survive | No verdict | Mutants |
| ------------------------------------------------------------------------------ | ------- | ---------- | ------- |
| `{ergoptia.shared}/settings/engine/keys.lua`                                   | 99      | 517        | 708     |
| `{ergoptia.shared}/settings/engine/migration/migrate.lua`                      | 67      | 0          | 2914    |
| `{ergoptia.macos}/settings/engine/paths.lua`                                   | 39      | 0          | 788     |
| `{ergoptia.macos}/settings/engine/factory_reset_journal.lua`                   | 24      | 4          | 784     |
| `{ergoptia.macos}/settings/ui/cleanup.lua`                                     | 13      | 0          | 201     |
| `{ergoptia.shared}/settings/engine/migration/legacy_folder_rows.lua`           | 8       | 0          | 85      |
| `{ergoptia.linux}/settings/engine/paths.lua`                                   | 7       | 0          | 374     |
| `{ergoptia.macos}/settings/engine/registry_cache.lua`                          | 5       | 0          | 547     |
| `{ergoptia.macos}/settings/engine/scope/preferences_scope.lua`                 | 5       | 0          | 215     |
| `{ergoptia.linux}/settings/ui/dir_picker.lua`                                  | 4       | 0          | 102     |
| `{ergoptia.shared}/settings/engine/migration/respell.lua`                      | 4       | 0          | 334     |
| `{ergoptia.shared}/settings/engine/migration/obsolete_parents.lua`             | 3       | 0          | 181     |
| `{ergoptia.macos}/settings/engine/preferences/preferences.lua`                 | 2       | 2368       | 2604    |
| `{ergoptia.linux}/settings/engine/migration/legacy_folder_migration.lua`       | 2       | 0          | 437     |
| `{ergoptia.linux}/settings/engine/preferences/owned_programs.lua`              | 2       | 0          | 75      |
| `{ergoptia.linux}/settings/engine/preferences/program_binding_transaction.lua` | 1       | 0          | 423     |
| `{ergoptia.linux}/settings/engine/scope/global_scope.lua`                      | 1       | 0          | 105     |
| `{ergoptia.linux}/settings/engine/scope/script_scope.lua`                      | 1       | 0          | 205     |
| `{ergoptia.linux}/settings/ui/menu/configuration.lua`                          | 1       | 0          | 140     |
| `{ergoptia.linux}/settings/ui/paths_editor/bridge.lua`                         | 1       | 0          | 427     |
| `{ergoptia.macos}/settings/ui/menu/preferences_transaction.lua`                | 1       | 0          | 234     |
| `{ergoptia.shared}/settings/engine/migration/outdated.lua`                     | 1       | 0          | 269     |
| `{ergoptia.shared}/settings/engine/migration/unused_keys.lua`                  | 0       | 1147       | 1162    |
| `{ergoptia.shared}/settings/engine/scope/transaction.lua`                      | 0       | 834        | 836     |
| `{ergoptia.shared}/settings/engine/migration/legacy_folder_migration_core.lua` | 0       | 640        | 643     |
| `{ergoptia.macos}/settings/ui/menu/paths.lua`                                  | 0       | 636        | 638     |
| `{ergoptia.shared}/settings/engine/publication/defaults.lua`                   | 0       | 467        | 468     |
| `{ergoptia.shared}/settings/engine/scope/owner.lua`                            | 0       | 376        | 383     |
| `{ergoptia.shared}/settings/engine/scope/composition.lua`                      | 0       | 354        | 354     |
| `{ergoptia.shared}/settings/engine/scope/script_config_authority.lua`          | 0       | 352        | 353     |
| `{ergoptia.shared}/settings/engine/scope/fenced_transaction.lua`               | 0       | 280        | 280     |
| `{ergoptia.shared}/settings/engine/publication/binding_identity.lua`           | 0       | 240        | 240     |
| `{ergoptia.shared}/settings/engine/publication/keyboard_publication.lua`       | 0       | 197        | 198     |
| `{ergoptia.macos}/settings/engine/preferences/scalar_value_rules.lua`          | 0       | 147        | 147     |
| `{ergoptia.shared}/settings/engine/scope/file.lua`                             | 0       | 144        | 144     |
| `{ergoptia.shared}/settings/engine/migration/cleanup_session.lua`              | 0       | 129        | 129     |
| `{ergoptia.shared}/settings/engine/migration/conditions.lua`                   | 0       | 113        | 113     |
| `{ergoptia.shared}/settings/engine/program_parameter.lua`                      | 0       | 54         | 54      |
| `{ergoptia.shared}/settings/engine/publication/reset_failure.lua`              | 0       | 50         | 51      |
| `{ergoptia.shared}/onboarding/engine/answers.lua`                              | 0       | 2          | 559     |

## Decisions taken

- In safety, privacy, history and reset code no check is removed because no test
  reaches it: the case is played, or the mutant is listed with its reason.
- A shipped fix gets its own commit with its test.
- A new dead or unreachable branch found by this lot was left in the code.

## Traps

- An equivalence matches on file, source line, original and replacement: two
  identical lines of one file share one entry, and a package file and its mounted
  driver copy need one entry each.
- `apps` and `dictionary` driver folders are mounts of the packages: edit the
  package, then `node tools/build/build-module-mounts.cjs`.
- New Linux tests are listed in `tests/manifests/*.lua`; the macOS runner finds
  its tests itself. New test files need `npm run record:check-scans`, `npm run gen`,
  and must respect the folder bound.
- `_shared/settings` is by far the slowest part; give it a machine of its own.
- A Windows AHK run can leave `.ergopti_native_retirement_child_*.ahk` in
  `apps/ergoptia/src/windows/tests`; `check-scans` then fails. Delete them.
- The verdict cache is not pushed.

## Product work left

- `picker.lua` of the apps package: the `app_picker.no_app_excluded` row can never
  show, because the "add another app" row is always inserted first.
- The folder picker turns a whitespace-only answer into `/` (seen earlier in the
  campaign, minor, not fixed).
- `program_binding_transaction` has a latent weakness that no current caller
  reaches.

# Mutation lot hotstrings-macos: handover

Branch `mutation/hotstrings-macos`. Scope: `{hotstrings}/src/macos` and
`{ergoptia.macos}/hotstrings/ui`. Lane `macos`, configuration
`tools/mutation/modules/hotstrings-macos.mutation.json` (592 equivalents).

## Command

```sh
node tools/mutation/run.cjs tools/mutation/modules/hotstrings-macos.mutation.json \
  --workers=4 --file='<source>' --report=<report.json>
```

Measure one file at a time: the expander's eleven files took about five hours.
Engine files are judged by the tests under `tests/unit/hotstrings` (plus the
game chat mode test under `unit/layouts`): judging them with every test cost
several seconds a mutant. UI files also use `unit/menu` and `unit/settings`.

## State

- 68 source files, 26487 mutants.
- 11 files measured one by one (12269 mutants): 177 survivors, of which 170 are open.
- 14 template, matcher and adapter files (1538 mutants) measured together once: 81 survivors, each then given a test or an equivalent, never re-run.
- 43 files (12680 mutants) never measured in full.
- `hotstrings-macos.survivors.tsv` lists the survivors of each file's last run:
  `survived` (open), `equivalent-recorded`, `new-test-not-rerun`.

## Files measured one by one

| File                                                           | Mutants | Score    | Survivors | Open |
| -------------------------------------------------------------- | ------- | -------- | --------- | ---- |
| `{hotstrings}/src/macos/engine/expander/expander.lua`          | 1970    | 99.75 %  | 5         | 2    |
| `{hotstrings}/src/macos/engine/expander/game_chat_mode.lua`    | 462     | 100.00 % | 0         | 0    |
| `{hotstrings}/src/macos/engine/expander/init.lua`              | 3207    | 95.85 %  | 133       | 133  |
| `{hotstrings}/src/macos/engine/expander/registry.lua`          | 951     | 99.47 %  | 5         | 5    |
| `{hotstrings}/src/macos/engine/expander/registry_groups.lua`   | 1392    | 100.00 % | 0         | 0    |
| `{hotstrings}/src/macos/engine/expander/registry_index.lua`    | 687     | 99.85 %  | 1         | 0    |
| `{hotstrings}/src/macos/engine/expander/reminder.lua`          | 80      | 98.75 %  | 1         | 0    |
| `{hotstrings}/src/macos/engine/expander/state.lua`             | 159     | 100.00 % | 0         | 0    |
| `{hotstrings}/src/macos/engine/expander/tap_copy.lua`          | 341     | 99.41 %  | 2         | 0    |
| `{hotstrings}/src/macos/engine/expander/terminator_replay.lua` | 599     | 100.00 % | 0         | 0    |
| `{hotstrings}/src/macos/engine/expander/utils.lua`             | 2421    | 98.76 %  | 30        | 30   |

Scores are those of the last run. Tests added after it (reminder, tap copy,
expander) were not re-run through the tool.

## Never measured

- `{ergoptia.macos}/hotstrings/ui/hotstring_editor/init.lua` (899)
- `{ergoptia.macos}/hotstrings/ui/hotstring_editor/opening.lua` (5)
- `{ergoptia.macos}/hotstrings/ui/hotstring_editor/save_validation.lua` (205)
- `{ergoptia.macos}/hotstrings/ui/hotstring_palette.lua` (128)
- `{ergoptia.macos}/hotstrings/ui/hotstrings_config_window/init.lua` (1035)
- `{ergoptia.macos}/hotstrings/ui/menu/counter.lua` (226)
- `{ergoptia.macos}/hotstrings/ui/menu/custom.lua` (1027)
- `{ergoptia.macos}/hotstrings/ui/menu/hotstrings.lua` (667)
- `{ergoptia.macos}/hotstrings/ui/menu/language_rows.lua` (123)
- `{ergoptia.macos}/hotstrings/ui/menu/management.lua` (1284)
- `{ergoptia.macos}/hotstrings/ui/menu/programmatic_hotstrings.lua` (51)
- `{ergoptia.macos}/hotstrings/ui/menu/scope.lua` (783)
- `{ergoptia.macos}/hotstrings/ui/menu/status.lua` (81)
- `{ergoptia.macos}/hotstrings/ui/menu/typography_rows.lua` (32)
- `{ergoptia.macos}/hotstrings/ui/personal_info_editor/init.lua` (364)
- `{hotstrings}/src/macos/engine/access_grant.lua` (23)
- `{hotstrings}/src/macos/engine/action_runner.lua` (16)
- `{hotstrings}/src/macos/engine/catalogue/config.lua` (1696)
- `{hotstrings}/src/macos/engine/catalogue/config_schema.lua` (37)
- `{hotstrings}/src/macos/engine/catalogue/extension_live.lua` (276)
- `{hotstrings}/src/macos/engine/catalogue/extension_packs.lua` (354)
- `{hotstrings}/src/macos/engine/catalogue/import_sources.lua` (5)
- `{hotstrings}/src/macos/engine/catalogue/personal_hotstrings.lua` (272)
- `{hotstrings}/src/macos/engine/catalogue/personal_info_fields.lua` (56)
- `{hotstrings}/src/macos/engine/catalogue/studio_ports.lua` (44)
- `{hotstrings}/src/macos/engine/catalogue/typed_word_owner.lua` (101)
- `{hotstrings}/src/macos/engine/common_hotstrings_boot.lua` (18)
- `{hotstrings}/src/macos/engine/dynamic/init.lua` (180)
- `{hotstrings}/src/macos/engine/dynamic/personal_info.lua` (968)
- `{hotstrings}/src/macos/engine/dynamic/resolution_owner.lua` (42)
- `{hotstrings}/src/macos/engine/dynamic/rules_engine.lua` (857)
- `{hotstrings}/src/macos/engine/dynamic/typography/typography_output.lua` (52)
- `{hotstrings}/src/macos/engine/dynamic/typography/typography_settings.lua` (57)
- `{hotstrings}/src/macos/engine/dynamic/user_code.lua` (93)
- `{hotstrings}/src/macos/engine/expander/control_sentinels.lua` (67)
- `{hotstrings}/src/macos/engine/expander/game_chat_capture.lua` (127)
- `{hotstrings}/src/macos/engine/expander/insertion_tokens.lua` (89)
- `{hotstrings}/src/macos/engine/expander/language_filter.lua` (116)
- `{hotstrings}/src/macos/engine/expander/section_keys.lua` (13)
- `{hotstrings}/src/macos/engine/expander/selftest_gate.lua` (83)
- `{hotstrings}/src/macos/engine/expander/terminators.lua` (1)
- `{hotstrings}/src/macos/engine/expander/typed_text_erase.lua` (48)
- `{hotstrings}/src/macos/engine/magic_key_display.lua` (79)

Most have new tests whose effect no tool run has checked. The hotstring menu
files were measured by a throwaway runner at 92.2 % of 4,227 mutants. A first
partial run of the UI, before those tests, was near 61 %.

Also asked and not done: `{hotstrings}/src/common/catalogue/readable_source.lua`
of the finished common lot (configuration `hotstrings-common`; its commit
`cc4e41a945` is merged in this branch).

## Decisions taken

- No guard leaves the code because no test reaches it: it is played, or listed
  as equivalent after an input was tried, or left as a survivor.
- Every shipped change has its own `fix` or `refactor` commit.
- Some expander tests replace a collaborator with a double: they judge the
  keymap's decision, not the whole chain.

## Pitfalls

- The macOS sources are mounted byte for byte into the app: edit the package,
  then run `node tools/build/build-module-mounts.cjs`.
- `behaviors.json` pins the SHA-256 of the expander sources: repin and run
  `npm run gen` after changing them.
- New test files change the site data and the check-scan records: run
  `npm run record:check-scans`, `npm run record:check-scans -- js-0219` and
  `npm run gen` before a push.
- A failing test in the tree stops the next measure at its baseline.
- A shallow clone makes the commit hook fail with `ENOBUFS` after a merge.
- Several survivors in `registry.lua` only differ for a name equal to the
  tool's placeholder `mutated`.

## Product work left

- Switch `save_validation.lua` to the shared `keep_drafts` once `dev` has it
  (`fa415dec66`), in one commit; keep the macOS notification of a failed write.
- Reported to the common lot, state not checked here: the settings of a personal
  file's named sections are refused (`personal_metadata.lua`); typing `un "`,
  two Backspaces, then `mot` leaves a stray quotation mark.
- With the menu lot: the programmable delay row reads `500.0`.
- With the Linux and Windows lots: an expired hotstring still lets the reminder
  and the dictionary correction run (read in the code, not played).
- `registry.lua`: `defer_sort` called twice around a pending sort loses it; the
  only caller calls it once.
- Dead code kept: `utils.lua` lines 196, 816, 857, 863, 894, 943, 954, 990, 993,
  1032, 1132, 1138, 1139, 1306; `game_chat_mode.lua` line 299;
  `registry_groups.lua` lines 506 and 559.
- The Firefox `{url}` fix was not tried on a real Mac.

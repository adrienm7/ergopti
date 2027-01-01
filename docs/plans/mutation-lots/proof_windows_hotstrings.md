# Mutation lot: proof_windows_hotstrings

The hotstrings of Windows measured again from an empty cache, each kill confirmed alone in a fresh process, every
equivalent judged again (`--check-equivalents`). Configuration `hotstrings-windows`, which holds the entries of
`hotstrings-windows-b`. Left out: `engine/matcher`, which moves to Rust, and `engine/template` with
`engine/expander`, measured on `mutation/proof_windows_hotstrings_b`.

## Settled (1 January)

21,898 mutants in 47 files: 21,186 killed, 107 timeouts, 594 equivalents that hold, 11 invalid, 0 survived.
Each kill names its test, and none rests on one of the two tests known as unstable. The group is measured without a budget; a file is judged again after each change of its source or of its tests.

| File                                                                            | Mutants | Killed | Timeout | Equivalent | Invalid | Survived |
| ------------------------------------------------------------------------------- | ------: | -----: | ------: | ---------: | ------: | -------: |
| `{hotstrings}/src/windows/engine/catalogue/personal_toml_io.ahk`                |    2810 |   2630 |      34 |        144 |       2 |        0 |
| `{ergoptia.windows}/hotstrings/ui/menu/hotstrings.ahk`                          |    2036 |   1931 |      14 |         91 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/io.ahk`                              |    1148 |   1118 |       0 |         30 |       0 |        0 |
| `{ergoptia.windows}/hotstrings/ui/personal_toml_editor_webview.ahk`             |    1093 |   1073 |       1 |         18 |       1 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/cache.ahk`                           |    1075 |   1036 |       8 |         30 |       1 |        0 |
| `{hotstrings}/src/windows/engine/dynamic/typography/typography.ahk`             |    1005 |    978 |       7 |         20 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/catalogue.ahk`                       |     969 |    930 |       9 |         29 |       1 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/personal_toml_preservation.ahk`      |     885 |    846 |       0 |         39 |       0 |        0 |
| `{hotstrings}/src/windows/engine/dynamic/user_code.ahk`                         |     832 |    818 |       0 |         14 |       0 |        0 |
| `{ergoptia.windows}/hotstrings/ui/hotstrings_config_window/webview.ahk`         |     779 |    757 |       0 |         21 |       1 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/personal_file_controls.ahk`          |     755 |    744 |       3 |          7 |       1 |        0 |
| `{ergoptia.windows}/hotstrings/ui/personal_info_editor/init.ahk`                |     679 |    632 |       3 |         44 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/scope.ahk`                           |     654 |    641 |       3 |         10 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/distances.ahk`                       |     636 |    636 |       0 |          0 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/extension_packs.ahk`                 |     614 |    605 |       0 |          9 |       0 |        0 |
| `{ergoptia.windows}/hotstrings/ui/hotstring_palette.ahk`                        |     538 |    531 |       0 |          7 |       0 |        0 |
| `{hotstrings}/src/windows/data/catalogue/user_code.ahk`                         |     519 |    519 |       0 |          0 |       0 |        0 |
| `{ergoptia.windows}/hotstrings/ui/hotstrings_config_window/hcw_helpers.ahk`     |     454 |    447 |       2 |          5 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/language_conflicts.ahk`              |     408 |    402 |       0 |          4 |       2 |        0 |
| `{ergoptia.windows}/hotstrings/ui/hotstrings_config_window/hcw_mutations.ahk`   |     382 |    369 |       0 |         13 |       0 |        0 |
| `{hotstrings}/src/windows/adapters/template_desktop.ahk`                        |     371 |    366 |       5 |          0 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/personal_info_mask.ahk`              |     329 |    322 |       2 |          5 |       0 |        0 |
| `{hotstrings}/src/windows/engine/dynamic/hotstrings.ahk`                        |     284 |    283 |       0 |          1 |       0 |        0 |
| `{hotstrings}/src/windows/data/catalogue/personal_scope.ahk`                    |     239 |    238 |       0 |          1 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/common_autocorrection_migration.ahk` |     222 |    214 |       0 |          8 |       0 |        0 |
| `{hotstrings}/src/windows/engine/readable_source.ahk`                           |     201 |    181 |      13 |          5 |       2 |        0 |
| `{ergoptia.windows}/hotstrings/ui/hotstring_editor_shortcut.ahk`                |     200 |    198 |       2 |          0 |       0 |        0 |
| `{hotstrings}/src/windows/engine/dynamic/typography/layer.ahk`                  |     189 |    185 |       0 |          4 |       0 |        0 |
| `{hotstrings}/src/windows/data/catalogue/scope_overrides.ahk`                   |     178 |    172 |       0 |          6 |       0 |        0 |
| `{ergoptia.windows}/hotstrings/ui/hotstring_choice.ahk`                         |     167 |    162 |       0 |          5 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/helpers.ahk`                         |     154 |    153 |       0 |          1 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/personal_info_preview.ahk`           |     143 |    138 |       0 |          5 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/autocorrection.ahk`                  |     124 |    124 |       0 |          0 |       0 |        0 |
| `{hotstrings}/src/windows/data/magic_key.ahk`                                   |     123 |    117 |       0 |          6 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/category_glyph.ahk`                  |     105 |    105 |       0 |          0 |       0 |        0 |
| `{ergoptia.windows}/hotstrings/ui/menu/switches.ahk`                            |      93 |     89 |       0 |          4 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/text_expansion.ahk`                  |      91 |     91 |       0 |          0 |       0 |        0 |
| `{hotstrings}/src/windows/adapters/registry_notify.ahk`                         |      91 |     91 |       0 |          0 |       0 |        0 |
| `{hotstrings}/src/windows/engine/import_detection.ahk`                          |      56 |     56 |       0 |          0 |       0 |        0 |
| `{hotstrings}/src/windows/hotstrings.ahk`                                       |      55 |     55 |       0 |          0 |       0 |        0 |
| `{hotstrings}/src/windows/engine/magic_key_rules.ahk`                           |      47 |     44 |       0 |          3 |       0 |        0 |
| `{ergoptia.windows}/hotstrings/ui/personal_toml_editor.ahk`                     |      44 |     41 |       0 |          3 |       0 |        0 |
| `{hotstrings}/src/windows/engine/text_case.ahk`                                 |      38 |     37 |       1 |          0 |       0 |        0 |
| `{hotstrings}/src/windows/adapters/user_hotstrings_native.ahk`                  |      30 |     30 |       0 |          0 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/app_scope.ahk`                       |      21 |     20 |       0 |          1 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/personal.ahk`                        |      19 |     18 |       0 |          1 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/config.ahk`                          |      13 |     13 |       0 |          0 |       0 |        0 |

Nothing is left open. `node tools/mutation/broad-equivalents.cjs` lists none of these files.

## What changed

- **Two bugs of Windows alone, repaired, each with a test seen red first.** macOS and Linux, read in their shared rule, had neither:
  - when the system refuses the notice that names the damaged lines of a hotstring file, the user was never told: it is sent
    again at the next load;
  - a file emptied, then damaged at the same lines, was not told again.
- **`readable_source.ahk` had never been measured** (new on 29 December): 36 survivors, now held by
  `test_damaged_lines_reading.ahk`, which also counts how much of the file is read after each damaged line.
- **The survivors [hotstrings-windows](hotstrings-windows.md) explained are settled**, those of `engine/matcher` and `engine/template` aside:
  - the hold around the total of the menu (`menu/hotstrings.ahk` 84), by a value that notes, as it is replaced, whether
    another thread could run: the same trick serves wherever a held span only assigns;
  - the values the boot load replaces, by a process of its own that reads them first (`before_shared_defaults_body.ahk`);
  - a second look at a flag that hid the first (`cache.ahk`), removed.
- **Kept on purpose:** the scan of the additional personal files refuses one without a document, which its reader never
  gives today. It guards the user's file, so a test holds it with a reader that refuses.
- **Equivalents:** 11 new, each naming one mutant and read by a second reader told to refute it; one stale entry removed.

## To try on a real Windows

With « Do not disturb » on, damage one line of `personal_hotstrings.toml` and reload: note whether a notice comes, then
turn it off and reload again. Windows may hold a notice back and still answer that it was shown; the log names the line in every case.

## To resume

The branch no longer holds the verdicts: the checks that read every file refuse one they have no record of. Those of the
first round are in its history, in `e5dfde831e`; the files judged again after it are to measure again, 100 minutes in all.
As the user `runner`, before any change of a JSON, TOML or TSV file:

```sh
mkdir -p .mutation-cache
git show e5dfde831e:docs/plans/mutation-lots/proof_windows_hotstrings.verdicts.xz | xz -dc > .mutation-cache/3ccda32ba45ef961.jsonl
node tools/mutation/run.cjs tools/mutation/modules/hotstrings-windows.mutation.json \
	"--file=packages/features/hotstrings/src/windows/{hotstrings,engine/readable_source,engine/import_detection,engine/magic_key_rules,engine/text_case}.ahk" \
	--rejudge-unnamed --check-equivalents --workers=4 --report=<outside the checkout>
```

For another file, change `--file` alone. About 50 mutants a minute on four cores.

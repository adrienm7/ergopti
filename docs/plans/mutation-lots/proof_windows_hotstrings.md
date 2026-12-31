# Mutation lot: proof_windows_hotstrings

The hotstrings of Windows measured again from an empty cache, each kill confirmed alone in a fresh process, every
equivalent judged again (`--check-equivalents`). Configuration `hotstrings-windows`, which holds the entries of
`hotstrings-windows-b`. Left out: `engine/matcher`, which moves to Rust, and `engine/template` with
`engine/expander`, measured on `mutation/proof_windows_hotstrings_b`.

## Settled (31 December)

21,503 mutants in 42 files: 20,788 killed, 93 timeouts, 580 equivalents that hold, 9 invalid, 33 survived.
Each kill names its test, and none rests on one of the two tests known as unstable. No shipped line and no test changed.

| File                                                                            | Mutants | Killed | Timeout | Equivalent | Invalid | Survived |
| ------------------------------------------------------------------------------- | ------: | -----: | ------: | ---------: | ------: | -------: |
| `{hotstrings}/src/windows/engine/catalogue/personal_file_controls.ahk`          |     755 |    729 |       3 |          6 |       1 |       16 |
| `{hotstrings}/src/windows/engine/catalogue/config.ahk`                          |      13 |      7 |       0 |          0 |       0 |        6 |
| `{hotstrings}/src/windows/engine/catalogue/cache.ahk`                           |    1077 |   1036 |       8 |         28 |       1 |        4 |
| `{hotstrings}/src/windows/engine/catalogue/category_glyph.ahk`                  |     105 |    102 |       0 |          0 |       0 |        3 |
| `{ergoptia.windows}/hotstrings/ui/menu/hotstrings.ahk`                          |    2036 |   1930 |      14 |         91 |       0 |        1 |
| `{ergoptia.windows}/hotstrings/ui/hotstring_palette.ahk`                        |     538 |    531 |       0 |          6 |       0 |        1 |
| `{ergoptia.windows}/hotstrings/ui/hotstring_choice.ahk`                         |     167 |    162 |       0 |          4 |       0 |        1 |
| `{ergoptia.windows}/hotstrings/ui/personal_toml_editor.ahk`                     |      44 |     41 |       0 |          2 |       0 |        1 |
| `{hotstrings}/src/windows/engine/catalogue/personal_toml_io.ahk`                |    2810 |   2630 |      34 |        144 |       2 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/io.ahk`                              |    1148 |   1118 |       0 |         30 |       0 |        0 |
| `{ergoptia.windows}/hotstrings/ui/personal_toml_editor_webview.ahk`             |    1093 |   1073 |       1 |         18 |       1 |        0 |
| `{hotstrings}/src/windows/engine/dynamic/typography/typography.ahk`             |    1005 |    978 |       7 |         20 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/catalogue.ahk`                       |     969 |    930 |       9 |         29 |       1 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/personal_toml_preservation.ahk`      |     885 |    846 |       0 |         39 |       0 |        0 |
| `{hotstrings}/src/windows/engine/dynamic/user_code.ahk`                         |     832 |    818 |       0 |         14 |       0 |        0 |
| `{ergoptia.windows}/hotstrings/ui/hotstrings_config_window/webview.ahk`         |     779 |    757 |       0 |         21 |       1 |        0 |
| `{ergoptia.windows}/hotstrings/ui/personal_info_editor/init.ahk`                |     679 |    632 |       3 |         44 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/scope.ahk`                           |     654 |    641 |       3 |         10 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/distances.ahk`                       |     636 |    636 |       0 |          0 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/extension_packs.ahk`                 |     614 |    605 |       0 |          9 |       0 |        0 |
| `{hotstrings}/src/windows/data/catalogue/user_code.ahk`                         |     519 |    519 |       0 |          0 |       0 |        0 |
| `{ergoptia.windows}/hotstrings/ui/hotstrings_config_window/hcw_helpers.ahk`     |     454 |    447 |       2 |          5 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/language_conflicts.ahk`              |     408 |    402 |       0 |          4 |       2 |        0 |
| `{ergoptia.windows}/hotstrings/ui/hotstrings_config_window/hcw_mutations.ahk`   |     382 |    369 |       0 |         13 |       0 |        0 |
| `{hotstrings}/src/windows/adapters/template_desktop.ahk`                        |     371 |    366 |       5 |          0 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/personal_info_mask.ahk`              |     329 |    322 |       2 |          5 |       0 |        0 |
| `{hotstrings}/src/windows/engine/dynamic/hotstrings.ahk`                        |     284 |    283 |       0 |          1 |       0 |        0 |
| `{hotstrings}/src/windows/data/catalogue/personal_scope.ahk`                    |     239 |    238 |       0 |          1 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/common_autocorrection_migration.ahk` |     222 |    214 |       0 |          8 |       0 |        0 |
| `{ergoptia.windows}/hotstrings/ui/hotstring_editor_shortcut.ahk`                |     200 |    198 |       2 |          0 |       0 |        0 |
| `{hotstrings}/src/windows/engine/dynamic/typography/layer.ahk`                  |     189 |    185 |       0 |          4 |       0 |        0 |
| `{hotstrings}/src/windows/data/catalogue/scope_overrides.ahk`                   |     178 |    172 |       0 |          6 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/helpers.ahk`                         |     154 |    153 |       0 |          1 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/personal_info_preview.ahk`           |     143 |    138 |       0 |          5 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/autocorrection.ahk`                  |     124 |    124 |       0 |          0 |       0 |        0 |
| `{hotstrings}/src/windows/data/magic_key.ahk`                                   |     123 |    117 |       0 |          6 |       0 |        0 |
| `{ergoptia.windows}/hotstrings/ui/menu/switches.ahk`                            |      93 |     89 |       0 |          4 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/text_expansion.ahk`                  |      91 |     91 |       0 |          0 |       0 |        0 |
| `{hotstrings}/src/windows/adapters/registry_notify.ahk`                         |      91 |     91 |       0 |          0 |       0 |        0 |
| `{hotstrings}/src/windows/adapters/user_hotstrings_native.ahk`                  |      30 |     30 |       0 |          0 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/app_scope.ahk`                       |      21 |     20 |       0 |          1 |       0 |        0 |
| `{hotstrings}/src/windows/engine/catalogue/personal.ahk`                        |      19 |     18 |       0 |          1 |       0 |        0 |

## Open

- **Not finished: 400 mutants** of `hotstrings.ahk`, `engine/readable_source.ahk`, `engine/import_detection.ahk`,
  `engine/magic_key_rules.ahk` and `engine/text_case.ahk` (group `loose` below).
- **`personal_file_controls.ahk`, 16 survivors, to test.** All in the scan of the additional personal files:
  - lines 109 to 111, nine mutants, and line 101 (`Readable.document` to true): a file refused as
    `malformed-source`. See first whether `HotstringReadableSource.Read` can still answer without a document, now that
    it leaves damaged lines blank; if it cannot, the branch is dead code;
  - lines 39 (what `TOML_ParseKeyPath` is asked for a section name), 46 (the same, and `> 0` to `>= 0`), 65 (an
    unreadable file has no text) and 95 (the text of a file that has none).
- **One entry is stale:** `menu/hotstrings.ahk`, `or` to `and` in `if (!Result.OK or Result.Char == "") {`. A test kills it
  now: remove the entry. It waits because a change of a JSON file voids the kept verdicts.
- **17 survivors [hotstrings-windows](hotstrings-windows.md) already explains**, judged again and still alive:
  `cache.ahk` 645, 772, 778 and 837, `menu/hotstrings.ahk` 84 (order between threads, or a leftover file of a crashed run);
  `category_glyph.ahk` 24 to 26 and `catalogue/config.ahk` 21, 22, 34 and 72 twice (values the boot load replaces);
  `catalogue/config.ahk` 101 (needs `feature_state.ahk`, which the unit harness does not load); `hotstring_choice.ahk` 22 and
  `hotstring_palette.ahk` 116 (a session token compared with itself alone); `personal_toml_editor.ahk` 75
  (`priority.json` is ASCII by contract).

## To resume

The verdicts are in `proof_windows_hotstrings.verdicts.xz` beside this page, in the last commit of the branch. As the
user `runner`, before any change of a JSON, TOML or TSV file:

```sh
mkdir -p .mutation-cache
xz -dc docs/plans/mutation-lots/proof_windows_hotstrings.verdicts.xz > .mutation-cache/3ccda32ba45ef961.jsonl
node tools/mutation/run.cjs tools/mutation/modules/hotstrings-windows.mutation.json \
	"--file=packages/features/hotstrings/src/windows/{hotstrings,engine/readable_source,engine/import_detection,engine/magic_key_rules,engine/text_case}.ahk" \
	--rejudge-unnamed --check-equivalents --workers=4 --report=<outside the checkout>
```

For another file, change `--file` alone. About 50 mutants a minute on four cores.

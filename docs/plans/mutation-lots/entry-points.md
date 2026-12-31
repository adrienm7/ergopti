# Mutation lot: entry-points

Start-up files of the drivers and small shared owners no other lot holds. Branch `mutation/entry-points-fin`. Tests: per file. Rules: [README.md](README.md).

## State (31 December, repairs)

Branch `mutation/repairs_entry_points`, on `mutation/entry-points-fin` (`967f2c1e12`) with the last repairs of the measuring tool. The figures are those of
`tools/mutation/run.cjs`, the reports written outside the checkout.

| Files                                                                                                                                                                                  | Score                                                                                                                | Left                                                                                                                                                                    |
| -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| the macOS and Linux files, the Encryptor, the demo `menu.lua`                                                                                                                          | 100 %, as before                                                                                                     | nothing                                                                                                                                                                 |
| the lines changed on this branch in the Linux daemon, `keyboard_map.lua`, `remap_capability.lua`, `without_remapping.lua`, macOS `init.lua`, `deployed_tap.lua` and the macOS expander | 100 % (250 killed, 1 equivalent, 1 that does not compile); the 22 equivalents of `init.lua` judged again: 22 survive | nothing                                                                                                                                                                 |
| the small `.ahk` files                                                                                                                                                                 | 100 %, the 86 equivalents ran all their tests: 86 survive                                                            | nothing                                                                                                                                                                 |
| `layout_rows_policy.ahk`, `binding_identity.ahk`                                                                                                                                       | 412 killed, 19 equivalent of 431                                                                                     | nothing                                                                                                                                                                 |
| `diagnostics/engine/field_run/startup_smoke_boot.ahk` (new)                                                                                                                            | 100 % (159)                                                                                                          | nothing                                                                                                                                                                 |
| the Windows entry file                                                                                                                                                                 | 1,098 killed, 41 equivalent of 1,149                                                                                 | 10 not judged, listed in the TSV: one hook of the startup smoke no boot test arms (869, 1664, 1665), two numbers of line 865 and the end of the hotstrings stage (1586) |

- **The startup smoke left the entry file.** Its callers were found before it moved: the Windows CI job that starts the released executable, the startup check
  of the sources on Windows and under Wine, the AutoHotkey benchmarks and the live checks. It is `StartupSmokeBoot`, called through ports by its own tests.
- **The entry file in the configuration.** `{app.file_stem}` reads the name from `manifest/products.json`, so its equivalents are listed one by one like
  those of any file. The tool can still not judge a change outside a function in full (any of the 20,000 Windows tests could see it), so a run
  with `--check-equivalents` leaves those « not judged » and says so.
- **Second reader.** It upheld line 184 (nothing releases the mutex before the process ends) and refuted four entries of the former list, which have tests now:
  a checkout without `vendor/UIA.ahk` announced a screen reader it has not got, a pause pressed just before ready could leave the language row gray (twice), and a widget
  without its graph could be prepared one. The four of line 873 are gone with the numbers they changed.
- **Repaired.** Linux starts without remapping when the tap-holds cannot start, and says so once; a hook that kept the engine it refused still ends the
  start. macOS: the copy watch and the one-shot Shift do nothing without the remap engine, and a launcher guard that is no module is no guard. Windows: a key
  without a column and a slot list with a hole are refused in their own words.
- **Looked at, unchanged.** Windows without the shared tap-hold defaults reaches ready with the user's keys, writes nothing to `tap_hold.toml` and logs three errors,
  which open the error window.
- **Of another session.** `_ErrorDialog_Open` when `WebView_SharedEnvironment` raises: repaired by the session of `mutation/diagnostics-windows-diag-fin`, which owns the file.
- **To try on a real machine.** Windows: the pause shortcut in the second after the keys answer at start, with many hotstrings: the tray menu appears, paused, its language
  row can be opened, and the driver resumes; a number-row capture with no layout installed; Space, Alt or AltGr held while the layout changes. macOS: the refusal line with the launcher
  stopped; a start with the shared `tap_hold/data/defaults.toml` renamed: the menu appears with its tap-hold rows gray, one message, a setting saves, and copying text or a sticky Shift logs no
  error. Linux: the same start with the same file renamed: one message, the tray menu with the tap-hold row gray, hotstrings type, pause and resume work.
- Before removing this page and its TSV, run `npm run -s test:code-quality-ratchet` on the whole tree.

Resume (as a normal user, one measurement at a time, none during a push; add `--quick --prove-kept --mutant-budget=60`
for `.ahk` files, 130 for the entry file):

```bash
node tools/mutation/run.cjs tools/mutation/modules/entry-points.mutation.json --file=<path> --report=/tmp/<name>.json
```

## Files and number of mutants

The number of possible changes the tool lists in each file. `queries.lua`, `startup_tray_projection.ahk`,
`personal_info/defaults.lua`, `studio_ngrams_contract.lua` and `roi_policy_core.lua` are left out as generated:
their header says so.

| File                                                                             | Mutants |
| -------------------------------------------------------------------------------- | ------: |
| `apps/ergoptia/src/_shared/metrics/engine/queries.lua`                           |    4071 |
| `apps/ergoptia/src/macos/init.lua`                                               |    2371 |
| `apps/ergoptia/src/windows/Ergoptia.ahk`                                         |    1149 |
| `apps/ergoptia/src/_shared/menu/data/startup_tray_projection.ahk`                |    1203 |
| `apps/ergoptia/src/macos/tap_hold/ui/menu_tap_holds.lua`                         |    1192 |
| `packages/features/apps/src/linux/encryptor_core.lua`                            |     720 |
| `apps/ergoptia/src/_shared/settings/data/features/caps_word_auto_off_policy.ahk` |     538 |
| `apps/ergoptia/src/linux/tap_hold/ui/menu_tap_holds.lua`                         |     514 |
| `apps/ergoptia/src/_shared/settings/data/features/number_row_policy.ahk`         |     420 |
| `apps/ergoptia/src/_shared/core/network/data/failure.ahk`                        |     299 |
| `apps/ergoptia/src/_shared/settings/engine/publication/binding_identity.ahk`     |     299 |
| `packages/features/apps/src/linux/encryptor.lua`                                 |     144 |
| `apps/ergoptia/src/macos/tap_hold/ui/slot_picker.lua`                            |     137 |
| `apps/ergoptia/src/_shared/settings/data/features/layout_rows_policy.ahk`        |     124 |
| `apps/ergoptia/src/linux/tap_hold/ui/dance_rows.lua`                             |     121 |
| `apps/ergoptia/src/macos/tap_hold/ui/menu_tap_keys.lua`                          |     119 |
| `apps/ergoptia/src/macos/tap_hold/ui/tap_holds_status.lua`                       |     104 |
| `apps/ergoptia/src/_shared/settings/engine/migration/obsolete_parents.ahk`       |     101 |
| `apps/ergoptia/src/linux/tap_hold/ui/delay_prompts.lua`                          |      97 |
| `apps/ergoptia/src/linux/tap_hold/ui/keyboards_editor.lua`                       |      70 |
| `apps/ergoptia/src/macos/tap_hold/ui/dance_rows.lua`                             |      55 |
| `apps/ergoptia/src/macos/tap_hold/ui/keyboards_editor.lua`                       |      50 |
| `apps/ergoptia/src/_shared/settings/data/features/pause_switch_policy.ahk`       |      42 |
| `apps/ergoptia/src/linux/tap_hold/ui/remap_capability.lua`                       |      42 |
| `apps/ergoptia/src/macos/tap_hold/ui/home_row.lua`                               |      41 |
| `apps/ergoptia/src/_shared/settings/data/outdated.ahk`                           |      38 |
| `apps/ergoptia/src/_shared/hotstrings/engine/personal_info/defaults.lua`         |      31 |
| `apps/ergoptia/src/linux/tap_hold/ui/home_row.lua`                               |      30 |
| `apps/ergoptia/src/extensions/ergopti-demo/shortcuts/menu.lua`                   |      18 |
| `apps/ergoptia/src/_shared/metrics/engine/view/studio_ngrams_contract.lua`       |      17 |
| `apps/ergoptia/src/extensions/ergopti-demo/shortcuts/menu.ahk`                   |      17 |
| `apps/ergoptia/src/linux/tap_hold/ui/user_file.lua`                              |      15 |
| `packages/features/keyboard/src/macos/engine/absent.lua`                         |      10 |
| `apps/ergoptia/src/_shared/metrics/engine/privacy/roi_policy_core.lua`           |       9 |
| `apps/ergoptia/src/macos/core/fs/adapters/file_head.lua`                         |       7 |
| `apps/ergoptia/src/macos/core/fs/adapters/shared_file.lua`                       |       7 |

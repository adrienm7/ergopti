# Mutation lot: entry-points

Start-up files of the drivers and small shared owners no other lot holds. Branch `mutation/entry-points-fin`. Tests: per file. Rules: [README.md](README.md).

## State (29 December)

Branch `mutation/entry-points-fin`, on `dev` `acfc93334a` with the last repairs of the measuring tool. The figures are
those of `tools/mutation/run.cjs`, the reports written outside the checkout.

| Files                                                                                                                                                        | Score                                                              | Left                                                          |
| ------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------ | ------------------------------------------------------------- |
| `{ergoptia.macos}/tap_hold/ui/*.lua`                                                                                                                         | 100 % (1,687, 33 equivalent)                                       | nothing                                                       |
| `{ergoptia.macos}/init.lua`                                                                                                                                  | 100 % (2,356, 22 equivalent)                                       | nothing                                                       |
| `{ergoptia.macos}/core/fs/adapters/{file_head,shared_file}.lua`                                                                                              | 100 % (14)                                                         | nothing                                                       |
| the seven `{ergoptia.linux}/tap_hold/ui/*.lua`, the Encryptor and its core, demo `menu.lua`                                                                  | 100 % on 28 December (1,752)                                       | to run again over the new list of the tool                    |
| `outdated.ahk`, `pause_switch_policy.ahk`, `obsolete_parents.ahk`, `layout_rows_policy.ahk`, `failure.ahk`, `caps_word_auto_off_policy.ahk`, demo `menu.ahk` | 100 % (1,155, 63 equivalent, 1 that does not compile)              | nothing                                                       |
| `binding_identity.ahk`                                                                                                                                       | 289 killed, 3 equivalent of 299                                    | 7 equivalents whose last tests did not run in the time given  |
| `number_row_policy.ahk`                                                                                                                                      | 383 killed, 18 equivalent of 415                                   | 14 equivalents whose last tests did not run in the time given |
| the Windows entry file                                                                                                                                       | under way: 414 of 1,308 tried on 29 December, 227 killed, 187 left | the rest, and the changes left                                |

- **Windows entry file.** It runs in a child process that boots the real driver (about twenty seconds under Wine), so a
  mutant no test kills costs the whole budget. The changes left are in [entry-points.survivors.tsv](entry-points.survivors.tsv),
  most of them in code this host cannot run: the branches of a compiled build (updater recovery, extracted bundle, the
  former executable name) and what follows the end of the startup smoke. The tool can only say « not judged » for a change
  outside a function: any of the 20,000 Windows tests could see it. Its equivalent changes are not listed in the
  configuration, where the file's name would trip the product-name ratchet. Known ones: `A_MaxHotkeysPerInterval := 150`
  (the navigation layer overwrites it during the same load), the initial value of `_SecondLaunchReason`, the first owner
  of `CreateMutexW` and its wait of 0 or 1 ms.
- **Bug fixed, Windows:** a pause pressed while the first tray menu was built stopped the whole boot: no tray menu, no
  layout poll and no autocorrection until a restart. The keys are served before that menu, so the pause is reachable.
- **Decision of the maintainer, 29 December, macOS:** when `keyboard.engine` cannot be loaded, the app starts without
  remapping and says so; it ended the driver before, since `428bc6befa`. Nothing of the remapping is wired in that case, and
  the menu receives a stand-in (`absent.lua`) that is off, so it still saves, pauses and quits. An engine that loads and
  then refuses its start still ends the driver. The other systems: Windows has its engine in the script itself and starts
  without the shared tap-hold defaults when their file is missing; Linux stops the daemon when `TapHold.init` raises or
  refuses (`ergopti_hotstrings.lua`, « refusing input capture »), so it has no menu either: another lot's file, left as is.
- **Seen in that session, not fixed (other lots):** `deployed_tap.lua` requires the engine again at each watched copy, and
  `arm_one_shot_shift` asserts it is loaded: both raise into the log when it is absent.
- **Under way:** the measuring tool now lists statements it left out (`mutation/tools-maintainer-mutation-fin`); every file
  is to be judged over that new list.
- **Seen, not fixed:** in `layout_rows_policy.ahk`, a key of the registry whose `iso` record has no `row` raises instead of
  being passed over (the shipped registry has none). In `binding_identity.ahk`, a list with a hole is refused by the error of
  the loop that reads it, not by the sentence written for it. On `dev`, the Windows meta test `test_require_state_pattern.ahk`
  is red because of `hotstrings/engine/expander/typed_sum.ahk` (hotstrings lot).
- **To try on a real machine:** Windows, press the pause shortcut in the second after the keys answer at start, with a
  configuration of many hotstrings: the tray menu must appear, paused, and the driver must resume. Windows, a number-row
  capture with no layout installed. macOS, the refusal line with the launcher stopped. macOS, a start with the shared
  `tap_hold/data/defaults.toml` renamed: the menu must appear with its tap-hold rows gray, one message must say that the
  keyboard is not remapped, a setting must save, and no key may stay remapped by the previous session.
- Before removing this page and its TSV, run `npm run -s test:code-quality-ratchet` on the whole tree.

Resume (as a normal user, one measurement at a time, none during a push; add `--quick --mutant-budget=60` for
`.ahk` files, 90 for the entry file):

```bash
node -r <path>/nearest-killers.cjs tools/mutation/run.cjs tools/mutation/modules/entry-points.mutation.json --file=<path> --report=/tmp/<name>.json
```

## Files and number of mutants

The number of possible changes the tool lists in each file. `queries.lua`, `startup_tray_projection.ahk`,
`personal_info/defaults.lua`, `studio_ngrams_contract.lua` and `roi_policy_core.lua` are left out as generated:
their header says so.

| File                                                                             | Mutants |
| -------------------------------------------------------------------------------- | ------: |
| `apps/ergoptia/src/_shared/metrics/engine/queries.lua`                           |    4071 |
| `apps/ergoptia/src/macos/init.lua`                                               |    2355 |
| `apps/ergoptia/src/windows/Ergoptia.ahk`                                         |    1304 |
| `apps/ergoptia/src/_shared/menu/data/startup_tray_projection.ahk`                |    1203 |
| `apps/ergoptia/src/macos/tap_hold/ui/menu_tap_holds.lua`                         |    1185 |
| `packages/features/apps/src/linux/encryptor_core.lua`                            |     715 |
| `apps/ergoptia/src/_shared/settings/data/features/caps_word_auto_off_policy.ahk` |     536 |
| `apps/ergoptia/src/linux/tap_hold/ui/menu_tap_holds.lua`                         |     506 |
| `apps/ergoptia/src/_shared/settings/data/features/number_row_policy.ahk`         |     414 |
| `apps/ergoptia/src/_shared/core/network/data/failure.ahk`                        |     299 |
| `apps/ergoptia/src/_shared/settings/engine/publication/binding_identity.ahk`     |     299 |
| `packages/features/apps/src/linux/encryptor.lua`                                 |     144 |
| `apps/ergoptia/src/macos/tap_hold/ui/slot_picker.lua`                            |     137 |
| `apps/ergoptia/src/_shared/settings/data/features/layout_rows_policy.ahk`        |     122 |
| `apps/ergoptia/src/linux/tap_hold/ui/dance_rows.lua`                             |     118 |
| `apps/ergoptia/src/macos/tap_hold/ui/menu_tap_keys.lua`                          |     118 |
| `apps/ergoptia/src/macos/tap_hold/ui/tap_holds_status.lua`                       |     104 |
| `apps/ergoptia/src/_shared/settings/engine/migration/obsolete_parents.ahk`       |     101 |
| `apps/ergoptia/src/linux/tap_hold/ui/delay_prompts.lua`                          |      93 |
| `apps/ergoptia/src/linux/tap_hold/ui/keyboards_editor.lua`                       |      69 |
| `apps/ergoptia/src/macos/tap_hold/ui/dance_rows.lua`                             |      55 |
| `apps/ergoptia/src/macos/tap_hold/ui/keyboards_editor.lua`                       |      48 |
| `apps/ergoptia/src/_shared/settings/data/features/pause_switch_policy.ahk`       |      42 |
| `apps/ergoptia/src/linux/tap_hold/ui/remap_capability.lua`                       |      42 |
| `apps/ergoptia/src/macos/tap_hold/ui/home_row.lua`                               |      40 |
| `apps/ergoptia/src/_shared/settings/data/outdated.ahk`                           |      38 |
| `apps/ergoptia/src/_shared/hotstrings/engine/personal_info/defaults.lua`         |      31 |
| `apps/ergoptia/src/linux/tap_hold/ui/home_row.lua`                               |      29 |
| `apps/ergoptia/src/extensions/ergopti-demo/shortcuts/menu.lua`                   |      18 |
| `apps/ergoptia/src/_shared/metrics/engine/view/studio_ngrams_contract.lua`       |      17 |
| `apps/ergoptia/src/extensions/ergopti-demo/shortcuts/menu.ahk`                   |      17 |
| `apps/ergoptia/src/linux/tap_hold/ui/user_file.lua`                              |      15 |
| `apps/ergoptia/src/_shared/metrics/engine/privacy/roi_policy_core.lua`           |       9 |
| `apps/ergoptia/src/macos/core/fs/adapters/file_head.lua`                         |       7 |
| `apps/ergoptia/src/macos/core/fs/adapters/shared_file.lua`                       |       7 |

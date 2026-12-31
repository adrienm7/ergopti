# Mutation lot: entry-points

Start-up files of the drivers and small shared owners no other lot holds. Branch `mutation/entry-points-fin`. Tests: per file. Rules: [README.md](README.md).

## Doubtful kills judged again (31 December, branch `mutation/doubtful_kills_macos`)

Lua files only. The mutants reached by a test that could fail beside others
([diagnostics-menu-lua-fin.md](diagnostics-menu-lua-fin.md), « Tests that fail beside themselves », and
`test_encryptor_handles.lua`) were judged again without any kept verdict, each kill confirmed by a second run: 599 mutants (55
in the macOS lane, 544 in the Linux one), 580 killed, 19 listed equivalents alive again. No kill fell. Ten kills rest on such a
test alone, five on `test_home_row_window.lua` and five on `test_encryptor_handles.lua` once repaired: by hand, red five times
out of five with each mutant, green five out of five without.

On the repaired tool, 69 of the 91 listed Lua equivalents were judged again against every test that reaches them: all alive.
The 22 of `apps/ergoptia/src/macos/init.lua` belong to `mutation/repairs_entry_points`, which changes that file. The 8 mutants
on lines changed since `a5048321d3` are killed.

## State (31 December)

Branch `mutation/entry-points-fin`, on `dev` `acfc93334a` with the last repairs of the measuring tool. The figures, over its new list of mutants, are
those of `tools/mutation/run.cjs`, the reports written outside the checkout.

| Files                                                                                                                              | Score                                                 | Left                                                                                |
| ---------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------- | ----------------------------------------------------------------------------------- |
| `{ergoptia.macos}/tap_hold/ui/*.lua`                                                                                               | 100 % (1,698, 33 equivalent)                          | nothing                                                                             |
| `{ergoptia.macos}/init.lua`                                                                                                        | 100 % (2,371, 22 equivalent)                          | nothing                                                                             |
| `{ergoptia.macos}/core/fs/adapters/{file_head,shared_file}.lua`, `{keyboard.package}/src/macos/engine/absent.lua`                  | 100 % (24)                                            | nothing                                                                             |
| the seven `{ergoptia.linux}/tap_hold/ui/*.lua`                                                                                     | 100 % (889, 16 equivalent)                            | nothing                                                                             |
| the Encryptor and its core, demo `menu.lua`                                                                                        | 100 % (882, 20 equivalent)                            | nothing                                                                             |
| `outdated.ahk`, `pause_switch_policy.ahk`, `obsolete_parents.ahk`, `failure.ahk`, `caps_word_auto_off_policy.ahk`, demo `menu.ahk` | 100 % (1,035, 54 equivalent, 1 that does not compile) | nothing                                                                             |
| `layout_rows_policy.ahk`                                                                                                           | 115 killed, 9 equivalent of 124                       | the equivalents: all their tests ran on the list before the repair, not on this one |
| `binding_identity.ahk`                                                                                                             | 289 killed, 10 equivalent of 299                      | 7 of the equivalents, whose last tests did not run in the time given                |
| `number_row_policy.ahk`                                                                                                            | 388 killed, 32 equivalent of 420                      | 14 of the equivalents, whose last tests did not run in the time given               |
| the Windows entry file                                                                                                             | 1,155 killed of 1,309 (88.2 %)                        | 154, each with its reason below                                                     |

- **Kills judged again.** The 1,763 kills of the small `.ahk` files kept from earlier runs were proved again with
  `--prove-kept`: none fell, and no change survives. In that run 76 listed equivalents did not have all their tests run
  in the 60 seconds given. The 55 macOS changes the 22 doubtful tests reach were judged again without cache and without
  the retired `nearest-killers.cjs`: 55 killed. No Linux change is reached by them.
- **Windows entry file.** The boot tests run the real driver in a child process. Every kill comes from the last three
  passes; the last two test commits (`56f72ed93f`, `da7c1fe381`) came after the second one and only add to what the boots
  check. The boot tests run first (`entry-first`, a preload of that session). The tool can only say
  « not judged » for a change outside a function, as any of the 20,000 Windows tests could see it, and the file cannot be
  named in the configuration (product-name ratchet), so what is left is not written there as equivalent. It is in
  [entry-points.survivors.tsv](entry-points.survivors.tsv), whose « state » column gives the group:
  - **no difference (50):** nothing a user or a caller could see changes. An initial value overwritten before it is read
    (181, 1214, 1233, 1295, 1410), a guard whose other side is unreachable or checks the same thing itself (527, but for a
    source checkout without `vendor/UIA.ahk`, 571, 778, 986 to 990, 1121, 1146, 1960), the folder AutoHotkey already starts
    in (43), a mutex never released before the process ends (184), a port that `HasMethod` refuses as 0 or 1 alike (873).
    A second reader who tried to refute them upheld all but 184 and 873, which had one reader.
  - **smoke only (86):** the code of the startup smoke, which no user runs: the texts and limits of its refusals.
  - **delay (7):** 1 ms, or 1 ms more or less, on a timer (190, 1412, 1413, 1716, 1911, 1914, 1973).
  - **other (11):** 451, `A_MaxHotkeysPerInterval`, which the navigation layer sets again in the same load (a personal
    shortcut firing 71 to 150 times in 2 seconds during the load would tell); 1412 removed, which matters only if the
    watchdog rebuilds a menu root a pause refused; 1704, no boot here reaches a difference; 1286 and 1297, values no
    contract depends on; 1315 and 1317, a log text beginning with a character of two units; 2028 twice, which needs a key
    held by hand; 2035, the name a slow layout poll has in the stall log.
- **Boot tests repaired:** a test process killed during a boot left the checkout as the boot had it, and every later boot
  failed there. The next boot now puts it back first.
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
- **Seen, not fixed:** in `layout_rows_policy.ahk`, a key of the registry whose `iso` record has no `row` raises instead of
  being passed over (the shipped registry has none). In `binding_identity.ahk`, a list with a hole is refused by the error of
  the loop that reads it, not by the sentence written for it. On `dev`, the Windows meta test `test_require_state_pattern.ahk`
  is red because of `hotstrings/engine/expander/typed_sum.ahk` (hotstrings lot).
- **Seen on 30 December, not fixed (other lots):** in `diagnostics/ui/error_dialog.ahk`, when `WebView_SharedEnvironment`
  itself raises, the error escapes `_ErrorDialog_Open` and no message box replaces the window. On macOS, `init.lua` stops
  if `launcher_guard` loads as something else than a table.
- **To try on a real machine:** Windows, press the pause shortcut in the second after the keys answer at start, with a
  configuration of many hotstrings: the tray menu must appear, paused, and the driver must resume. Windows, a number-row
  capture with no layout installed. macOS, the refusal line with the launcher stopped. macOS, a start with the shared
  `tap_hold/data/defaults.toml` renamed: the menu must appear with its tap-hold rows gray, one message must say that the
  keyboard is not remapped, a setting must save, and no key may stay remapped by the previous session. Windows, hold Space, Alt or AltGr while the
  layout changes: the driver must wait for the key to be released before it follows the new layout (line 2028).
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

| File                                                                            | Mutants |
| ------------------------------------------------------------------------------- | ------: |
| `apps/ergoptia/src/common/metrics/engine/queries.lua`                           |    4071 |
| `apps/ergoptia/src/macos/init.lua`                                              |    2371 |
| `apps/ergoptia/src/windows/Ergoptia.ahk`                                        |    1309 |
| `apps/ergoptia/src/common/menu/data/startup_tray_projection.ahk`                |    1203 |
| `apps/ergoptia/src/macos/tap_hold/ui/menu_tap_holds.lua`                        |    1192 |
| `packages/features/apps/src/linux/encryptor_core.lua`                           |     720 |
| `apps/ergoptia/src/common/settings/data/features/caps_word_auto_off_policy.ahk` |     538 |
| `apps/ergoptia/src/linux/tap_hold/ui/menu_tap_holds.lua`                        |     514 |
| `apps/ergoptia/src/common/settings/data/features/number_row_policy.ahk`         |     420 |
| `apps/ergoptia/src/common/core/network/data/failure.ahk`                        |     299 |
| `apps/ergoptia/src/common/settings/engine/publication/binding_identity.ahk`     |     299 |
| `packages/features/apps/src/linux/encryptor.lua`                                |     144 |
| `apps/ergoptia/src/macos/tap_hold/ui/slot_picker.lua`                           |     137 |
| `apps/ergoptia/src/common/settings/data/features/layout_rows_policy.ahk`        |     124 |
| `apps/ergoptia/src/linux/tap_hold/ui/dance_rows.lua`                            |     121 |
| `apps/ergoptia/src/macos/tap_hold/ui/menu_tap_keys.lua`                         |     119 |
| `apps/ergoptia/src/macos/tap_hold/ui/tap_holds_status.lua`                      |     104 |
| `apps/ergoptia/src/common/settings/engine/migration/obsolete_parents.ahk`       |     101 |
| `apps/ergoptia/src/linux/tap_hold/ui/delay_prompts.lua`                         |      97 |
| `apps/ergoptia/src/linux/tap_hold/ui/keyboards_editor.lua`                      |      70 |
| `apps/ergoptia/src/macos/tap_hold/ui/dance_rows.lua`                            |      55 |
| `apps/ergoptia/src/macos/tap_hold/ui/keyboards_editor.lua`                      |      50 |
| `apps/ergoptia/src/common/settings/data/features/pause_switch_policy.ahk`       |      42 |
| `apps/ergoptia/src/linux/tap_hold/ui/remap_capability.lua`                      |      42 |
| `apps/ergoptia/src/macos/tap_hold/ui/home_row.lua`                              |      41 |
| `apps/ergoptia/src/common/settings/data/outdated.ahk`                           |      38 |
| `apps/ergoptia/src/common/hotstrings/engine/personal_info/defaults.lua`         |      31 |
| `apps/ergoptia/src/linux/tap_hold/ui/home_row.lua`                              |      30 |
| `apps/ergoptia/src/extensions/ergopti-demo/shortcuts/menu.lua`                  |      18 |
| `apps/ergoptia/src/common/metrics/engine/view/studio_ngrams_contract.lua`       |      17 |
| `apps/ergoptia/src/extensions/ergopti-demo/shortcuts/menu.ahk`                  |      17 |
| `apps/ergoptia/src/linux/tap_hold/ui/user_file.lua`                             |      15 |
| `packages/features/keyboard/src/macos/engine/absent.lua`                        |      10 |
| `apps/ergoptia/src/common/metrics/engine/privacy/roi_policy_core.lua`           |       9 |
| `apps/ergoptia/src/macos/core/fs/adapters/file_head.lua`                        |       7 |
| `apps/ergoptia/src/macos/core/fs/adapters/shared_file.lua`                      |       7 |

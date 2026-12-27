# Mutation lot: entry-points

Start-up files of the drivers and small shared owners no other lot holds. Drop generated files when their header says so. Branch `mutation/entry-points`. Tests: per file. Rules: [README.md](README.md).

## State (27 December, 07:10)

Branch `mutation/entry-points-tests` (unfinished work: `mutation/entry-points-wip`).

| Files                                                                                  | Score                                                               | Left                                     |
| -------------------------------------------------------------------------------------- | ------------------------------------------------------------------- | ---------------------------------------- |
| `{apps.package}/src/linux/encryptor.lua`                                               | 100 % (144 of 144)                                                  | nothing                                  |
| `encryptor_core.lua`                                                                   | 96.0 % (697 of 726), before its last three kills                    | 26 equivalents to list                   |
| `{ergoptia.linux}/tap_hold/ui/{delay_prompts,home_row,remap_capability,user_file}.lua` | 100 %, against the tap-hold tests only                              | confirm with the lot configuration       |
| `dance_rows.lua`, `keyboards_editor.lua`, `menu_tap_holds.lua` (Linux)                 | 99.2 %, 98.6 %, 96.6 %                                              | 18 equivalents to list (below)           |
| `{ergoptia.macos}/tap_hold/ui/*.lua`, `shared_file.lua`, `file_head.lua`               | no verdict after two hours with the lot configuration               | measuring against their own test folders |
| `{ergoptia.macos}/init.lua`, `Ergoptia.ahk`, the shared `.ahk` files, both demo menus  | tests written (not `caps_word_auto_off_policy.ahk`), never measured | measure                                  |

- In `menu_tap_holds.lua` of macOS the guardian, legacy rules, close-other-Karabiner and owned runtime rows have no
  new test.
- `Ergoptia.ahk`: the compiled-only branches (about 88 mutants) and the code after the smoke exit (about 100) are out
  of reach of a source run. Measure it alone against `tests/unit/core/lifecycle/entry_boot/*.ahk`, with
  `--quick --mutant-budget=90`, in shards.
- **Bugs fixed:** a Linux Encryptor file name holding a line break was cut; the macOS refusal line reported a launcher
  that is not running as « unknown »; the number row policy of Windows threw on a capture with no layout instead of
  refusing it.
- **Windows measurements:** the tool loses the sources a skipped test under `packages/` includes; until it is
  repaired, survivors of an AutoHotkey run whose log names failing tests are provisional (`conversation.md`).
- **Push:** from a clean checkout, `git` as one user only; the first full check takes about 45 minutes.
- **Suspected, not proven:** the Windows entry file throws when `BuildTrayMenuDeferred()` returns false, which
  `lifecycle.ahk` expects when a pause is restored during the build. **Question:** the comments of the macOS
  `init.lua` promise a session without remapping when `keyboard.engine` fails to load; the boot exits instead.
- **Commit trap:** a commit that adds tests regenerates the two site JSON files of
  `apps/site/src/web/content/data/_generated`: add them to the same commit. The scope `entry-points` is refused.

Resume (as a normal user, one measurement at a time; `--quick --mutant-budget=60` for the `.ahk` files):

```bash
node tools/mutation/run.cjs tools/mutation/modules/entry-points.mutation.json --file=<path> --report=/tmp/<name>.json
```

Equivalents to confirm with `--check-equivalents` and list in the configuration:

- Linux `dance_rows.lua` 84 `"none"` → `""`: the branch only runs for a non-empty value.
- Linux `menu_tap_holds.lua` 57 and 60 (the `""` and `"none"` of the « none » option): `options[1]` gives the same
  result. 106 (both), 200, 221: the call fails inside a `pcall` with the same answer. 112: the last
  `ports_current()` still refuses. 125, 137: the returned value is discarded. 173, 249: the fallback is never
  reached. 280: the added rows are hidden on Linux. 375, 396: no row uses a command or getter of the context.
  418: a category name used in debug logs only.
- `encryptor_core.lua`: `close()` at 59, 159, 169, 180; `""` at 168, 179, 212; `8` → `9` at 196; `os.remove` at
  229 and 230; the `0` arguments of `read_bytes` at 283, 288, 299.
- `Ergoptia.ahk` 451 `A_MaxHotkeysPerInterval := 150`: `nav_layer.ahk` overwrites it during the same load.

Before removing this page and its TSV, run `npm run -s test:code-quality-ratchet` on the whole tree: the TSV
quotes names that the dead-export count reads.

## Work to do

Measured in a non-root copy, Lua files only, with the test folders of the configuration. « sample »
is one mutant in eight (`--shard=1/8`): its counts are about an eighth of each file's. The survivors
are in [entry-points.survivors.tsv](entry-points.survivors.tsv).

**Not measured:** every AutoHotkey file of the table below (no Wine lane was set up): `Ergoptia.ahk`,
the `*_policy.ahk`, `failure.ahk`, `binding_identity.ahk`, `obsolete_parents.ahk`, `outdated.ahk`, the
demo extension's `menu.ahk`. **Left out as generated** (their header says so): `queries.lua`,
`startup_tray_projection.ahk`, `personal_info/defaults.lua`, `studio_ngrams_contract.lua`,
`roi_policy_core.lua`.

| File                                                    | Run                |  Judged | Score | Survivors | No test reaches |
| ------------------------------------------------------- | ------------------ | ------: | ----: | --------: | --------------: |
| `{ergoptia.macos}/init.lua`                             | sample             |     295 |   0 % |         0 |             295 |
| `{ergoptia.linux}/tap_hold/ui/menu_tap_holds.lua`       | sample             |      64 |  19 % |        52 |               0 |
| `{ergoptia.macos}/tap_hold/ui/menu_tap_holds.lua`       | sample             |     149 |  76 % |        36 |               0 |
| `{apps.package}/src/linux/encryptor_core.lua`           | sample             |      89 |  73 % |        24 |               0 |
| `{ergoptia.linux}/tap_hold/ui/dance_rows.lua`           | sample             |      14 |   7 % |        13 |               0 |
| `{apps.package}/src/linux/encryptor.lua`                | 100 % (144 of 144) | nothing |
| `{ergoptia.linux}/tap_hold/ui/delay_prompts.lua`        | sample             |      12 |   0 % |        12 |               0 |
| `{ergoptia.macos}/tap_hold/ui/slot_picker.lua`          | sample             |      17 |  71 % |         5 |               0 |
| `{ergoptia.macos}/tap_hold/ui/menu_tap_keys.lua`        | sample             |      14 |  71 % |         4 |               0 |
| `{ergoptia.extensions}/ergopti-demo/shortcuts/menu.lua` | sample             |       3 |   0 % |         3 |               0 |
| `{ergoptia.macos}/tap_hold/ui/dance_rows.lua`           | sample             |       6 |  67 % |         2 |               0 |
| `{ergoptia.macos}/tap_hold/ui/keyboards_editor.lua`     | sample             |       6 |  83 % |         1 |               0 |
| `{ergoptia.macos}/tap_hold/ui/home_row.lua`             | sample             |       5 |  80 % |         1 |               0 |
| `{ergoptia.macos}/core/fs/adapters/shared_file.lua`     | sample             |       1 |   0 % |         1 |               0 |
| `{ergoptia.linux}/tap_hold/ui/remap_capability.lua`     | sample             |       5 |  80 % |         1 |               0 |
| `{ergoptia.macos}/tap_hold/ui/tap_holds_status.lua`     | sample             |      13 | 100 % |         0 |               0 |
| `{ergoptia.macos}/core/fs/adapters/file_head.lua`       | sample             |       1 | 100 % |         0 |               0 |
| `{ergoptia.linux}/tap_hold/ui/user_file.lua`            | sample             |       2 | 100 % |         0 |               0 |
| `{ergoptia.linux}/tap_hold/ui/keyboards_editor.lua`     | sample             |       8 | 100 % |         0 |               0 |
| `{ergoptia.linux}/tap_hold/ui/home_row.lua`             | sample             |       4 | 100 % |         0 |               0 |

Total: 726 judged, score 36.4 %, 167 survivors, 295 no test reaches, 0 not run.

`{ergoptia.macos}/init.lua`: no unit test executes the file as this tool sees it. Some tests
compile parts of its source text, which line coverage cannot attribute to it, so « no test reaches »
overstates the gap. Treat it as its own design task (load the boot through stubbed ports), not as a
list of assertions.

### Tasks, one agent each

New test files only. Linux tests are under `{ergoptia.linux}/tests/unit/`, macOS ones under
`{ergoptia.macos}/tests/unit/`.

**1. Linux tap-hold menu** — `{ergoptia.linux}/tap_hold/ui/menu_tap_holds.lua`, `remap_capability.lua`;
new `keyboard/tap_hold/test_tap_hold_menu_*.lua`; imitate `keyboard/tap_hold/test_capability.lua`.

- Rows and captions per binding kind, « native » and « none », the lone-tap delay off.
- A missing picker, webview, setter or capture port refuses without changing anything.
- A commit marks the reload and refreshes once.

**2. Linux tap-hold prompts and rows** — `dance_rows.lua`, `delay_prompts.lua`; new `keyboard/tap_hold/test_delay_prompts_*.lua`, `test_dance_rows_*.lua`;
imitate `keyboard/tap_hold/test_home_row_window.lua`.

- A stale or absent guard writes nothing and reports unchanged.
- Refused typed values are logged; « inherit » clears; the typed value reaches the setter in milliseconds.
- Tap counts offered from two to the maximum.

**3. Linux Encryptor** — `{apps.package}/src/linux/encryptor.lua`, `encryptor_core.lua`;
new `apps/test_encryptor_*.lua`; imitate `apps/test_encryptor_write_close.lua`.

- Each failure names its reason and removes the parameter and staging files.
- Malformed format or envelope (sizes, iterations, salt) refused before writing; the user's file is never overwritten by a partial one.
- Empty or unconfirmed password, canceled dialogs, command line errors and exit codes.

**4. macOS tap-hold menu** — `{ergoptia.macos}/tap_hold/ui/*.lua`; new `menu/ui/tap_holds/test_tap_hold_menu_*.lua`;
imitate `menu/ui/tap_holds/test_tap_dance_rows.lua`, `test_hand_sections.lua`.

- Refused commits report why; typed delays and captions; unreadable tap-hold file.
- Picker trees: unlisted and own entries, cache key by language and state.

**5. Small owners** — `core/fs/adapters/shared_file.lua`, `{ergoptia.extensions}/ergopti-demo/shortcuts/menu.lua`.

- A missing shared file raises with its path; the demo menu adds its entries and opens its page.

**6. macOS start-up** — `{ergoptia.macos}/init.lua`.

- Boot with each dependency refusing: what is torn down, what the user is told.
- Teardown order and owners that cannot stop.

No bug is confirmed by the measurement.

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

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

# Mutation lot: shortcuts-lua

Linux shortcuts and the shared shortcut rules. Branch `mutation/shortcuts-lua`. Tests: linux; common files in both Lua lanes. Rules: [README.md](README.md).

## State on 27 December, 05:41 UTC

Branch `mutation/shortcuts-lua-tests` (the branch name below is the older one).

**Tests are written and committed for every file of the lot.** What is left is
the official measurement, then killing what it still shows.

Scores by hand-run mutant loops (own tests of each owner only, not
`tools/mutation/run.cjs`):

| Files                                                 | Survivors, all held equivalent unless said    |
| ----------------------------------------------------- | --------------------------------------------- |
| `linux/manager.lua`                                   | 36 of 1451 (97.52 %)                          |
| `linux/keyboard_shortcuts.lua`                        | 72 of 1305                                    |
| `linux/tap_keys.lua`                                  | 30                                            |
| `linux/accented_shortcuts.lua`, `star_key_source.lua` | 2 and 1                                       |
| `linux/config_load.lua`                               | 0                                             |
| `common/sequences/*`                                  | 48 of 1925 (2 were the scoped bug, now fixed) |
| `common/keep_awake/*`                                 | about 40, mostly `auto_click_matcher.lua`     |
| the files directly in `common/engine/`                | equivalents only                              |
| the other `linux/` files                              | checked on the one-in-eight sample only       |

- **Official figures** (latest full run of each file):

| File                                       | Mutants | Score    | Survived |
| ------------------------------------------ | ------: | -------- | -------: |
| `common/menu_counts.lua`                   |      29 | 100.00 % |        0 |
| `common/physical_availability.lua`         |      62 | 100.00 % |        0 |
| `linux/sequences_start.lua`                |      28 | 100.00 % |        0 |
| `common/physical_conflicts.lua`            |     114 | 97.37 %  |        3 |
| `common/sequences/release_chord.lua`       |      53 | 96.23 %  |        2 |
| `linux/timed_pause_owner.lua`              |      50 | 100.00 % |        0 |
| `common/keep_awake/menu.lua`               |      28 | 96.43 %  |        1 |
| `common/assignment.lua`                    |      93 | 100.00 % |        0 |
| `common/sequences/listing.lua`             |      72 | 100.00 % |        0 |
| `common/timed_pause.lua`                   |      82 | 96.34 %  |        3 |
| `linux/config_load.lua`                    |      70 | 100.00 % |        0 |
| `common/sequences/display.lua`             |      93 | 100.00 % |        0 |
| `common/keep_awake/auto_click_policy.lua`  |     115 | 100.00 % |        0 |
| `common/keep_awake/auto_click_session.lua` |     110 | 97.27 %  |        3 |
| `common/sequences/check.lua`               |     198 | 98.48 %  |        3 |
| `common/catalogue.lua`                     |      86 | 100.00 % |        0 |
| `linux/star_key_source.lua`                |     159 | 99.37 %  |        1 |
| `linux/personal_shortcuts.lua`             |      72 | 100.00 % |        0 |
| `common/sequences/config.lua`              |     150 | 100.00 % |        0 |
| `common/slot_roles.lua`                    |     168 | 100.00 % |        0 |
| `common/star_slot_core.lua`                |     226 | 100.00 % |        0 |
| `common/personal_features.lua`             |     169 | 98.82 %  |        2 |
| `common/sequences/driver.lua`              |     145 | 99.31 %  |        1 |
| `common/sequences/grammar.lua`             |     263 | 99.24 %  |        2 |
| `common/keep_awake/library.lua`            |     128 | 98.44 %  |        2 |
| `common/keep_awake/text_target.lua`        |     314 | 99.04 %  |        3 |
| `common/sequences/session.lua`             |     198 | 100.00 % |        0 |
| `linux/sequences.lua`                      |     209 | 100.00 % |        0 |
| `common/keep_awake/library_host.lua`       |     338 | 99.41 %  |        2 |
| `linux/accented_shortcuts.lua`             |     272 | 99.26 %  |        2 |
| `linux/keep_awake.lua`                     |     343 | 100.00 % |        0 |
| `common/physical_slots.lua`                |     479 | 99.37 %  |        3 |
| `common/sequences/editor.lua`              |     377 | 97.07 %  |       11 |
| `common/keep_awake/presets.lua`            |     422 | 100.00 % |        0 |
| `common/sequences/engine.lua`              |     380 | 96.05 %  |       15 |
| `linux/scope.lua`                          |     864 | 99.76 %  |        2 |
| `linux/tap_keys.lua`                       |     581 | 94.84 %  |       30 |
| `linux/script_chords.lua`                  |     543 | 76.80 %  |      126 |
| `linux/keyboard_shortcuts.lua`             |    1305 | 95.02 %  |       65 |
| `linux/manager.lua`                        |    1451 | 97.52 %  |       36 |
| `common/keep_awake/auto_click_matcher.lua` |     744 | 96.64 %  |       25 |

- **Since those runs:** survivors of most files have a test or a reasoned entry in
  the `equivalents` of `tools/mutation/modules/shortcuts-lua.mutation.json`
  (checked by hand runs; measure again to close a file). Under way:
  `script_chords`, `keyboard_shortcuts`, `tap_keys`. Not measured with their new
  tests: `auto_click_matcher`, `manager`.
- **Faster measuring:** preload `nearest-killers.cjs` of the `coordination`
  branch: `node -r <absolute path>/nearest-killers.cjs tools/mutation/run.cjs …`.
- **Fixed here, each with a test seen red:** a lone modifier tap ignored after a
  pause (`55741b5c`, Linux); keep-awake left off after a second pause during the
  cleanup of the first (`5864ad59`, Linux); a sequence scoped to one application
  never firing when a longer one of another application shares its prefix
  (`4cdb8512`, both Lua drivers); a keep-awake image target that no scale can
  search now says so (`4adad769`, both); the keep-awake child run with `sh` and
  `cat` looked up in `PATH` (`db498722`, Linux); a submenu restore or clear
  refused over an older parameter row (`76ad84bb`, Linux).
- **For other lots, by reading:** the modifier tap on macOS
  (`engine/sequences.lua`) and Windows (`sequences/runtime.ahk`); the scoped
  sequence in Windows `sequences/engine.ahk` and in the page script
  `_shared/ui/shortcut_sequences_engine.js`; the unsearchable target in
  `auto_click_matcher.ahk`.
- **Not judged:** a queued ordinary or ★ chord is refused when `opts.admission`
  was replaced after its claim, a physical-key chord is judged by the current
  reader.
- **Linux tests** must be listed in
  `apps/ergoptia/src/linux/tests/manifests/shortcuts_contracts.lua`.
- **Measure** one file at a time, small files first (about 5 mutants a second on
  four free cores, several hours for the lot):
  `node tools/mutation/run.cjs tools/mutation/modules/shortcuts-lua.mutation.json --file=packages/features/shortcuts/src/<file> --report=<outside the checkout>/<name>.json`

## Work to do

Sources are in `packages/features/shortcuts/src/`. The drivers load mounted
copies (`linux/shortcuts/engine/`, `_shared/shortcuts/engine/`): edit the source
in the package and regenerate the mount.

### How it was measured

Only one mutant in eight was measured (`--shard=1/8`): no file is measured in
full, and a file's score below is an estimate from its sample.

Sample: 1443 of 1,444 sampled mutants judged, 1002 killed (69.4 %), 441 survived or unreached, 0 not run.

- Configuration: `tools/mutation/modules/shortcuts-lua.mutation.json`, as a
  normal user. Linux test folders: `shortcuts/`, `gestures/engine/`,
  `settings/scope/`, `platform/system/vision/`, `keyboard/tap_hold/` and the
  keep-awake library bridge. macOS, for the common files: `shortcuts/` and the
  keep-awake library tests of the menu.
- `menu/shortcuts/` was left out: one of its files does not finish in minutes
  under the coverage hook. A few survivors may die there.
- Every sampled mutant was judged, a common file's survivors in both lanes.
- `shortcuts-lua.survivors.tsv`, beside this page, lists the surviving and
  unreached mutants of the sample only. Run a file whole before closing it.
- The tool takes every `.json`, `.toml` and `.tsv` file of the checkout as test
  data: changing one, a TSV included, forgets all verdicts.

<!-- scores -->

| File (below `src/`)                        | Judged | Score | Survived | No test | Not run |
| ------------------------------------------ | -----: | ----- | -------: | ------: | ------: |
| `linux/manager.lua`                        |    181 | 65 %  |       64 |       0 |       0 |
| `linux/keyboard_shortcuts.lua`             |    164 | 62 %  |       63 |       0 |       0 |
| `linux/scope.lua`                          |    108 | 66 %  |       37 |       0 |       0 |
| `linux/script_chords.lua`                  |     68 | 63 %  |       25 |       0 |       0 |
| `common/keep_awake/auto_click_matcher.lua` |     91 | 75 %  |       23 |       0 |       0 |
| `linux/keep_awake.lua`                     |     41 | 49 %  |       21 |       0 |       0 |
| `common/keep_awake/library_host.lua`       |     42 | 62 %  |       16 |       0 |       0 |
| `linux/tap_keys.lua`                       |     73 | 78 %  |       16 |       0 |       0 |
| `common/keep_awake/text_target.lua`        |     40 | 70 %  |       12 |       0 |       0 |
| `linux/accented_shortcuts.lua`             |     34 | 65 %  |       12 |       0 |       0 |
| `common/keep_awake/presets.lua`            |     52 | 81 %  |       10 |       0 |       0 |
| `common/sequences/config.lua`              |     19 | 47 %  |       10 |       0 |       0 |
| `common/physical_slots.lua`                |     60 | 85 %  |        9 |       0 |       0 |
| `common/keep_awake/library.lua`            |     16 | 50 %  |        8 |       0 |       0 |
| `common/personal_features.lua`             |     21 | 62 %  |        8 |       0 |       0 |
| `common/sequences/display.lua`             |     11 | 27 %  |        8 |       0 |       0 |
| `common/sequences/driver.lua`              |     19 | 58 %  |        8 |       0 |       0 |
| `common/sequences/editor.lua`              |     47 | 83 %  |        8 |       0 |       0 |
| `linux/star_key_source.lua`                |     19 | 58 %  |        8 |       0 |       0 |
| `common/physical_conflicts.lua`            |     14 | 50 %  |        7 |       0 |       0 |
| `common/sequences/grammar.lua`             |     33 | 79 %  |        7 |       0 |       0 |
| `common/sequences/session.lua`             |     25 | 72 %  |        7 |       0 |       0 |
| `common/slot_roles.lua`                    |     21 | 67 %  |        7 |       0 |       0 |
| `linux/sequences.lua`                      |     26 | 73 %  |        7 |       0 |       0 |
| `common/assignment.lua`                    |     11 | 55 %  |        5 |       0 |       0 |
| `common/keep_awake/auto_click_session.lua` |     14 | 71 %  |        4 |       0 |       0 |
| `common/star_slot_core.lua`                |     28 | 86 %  |        4 |       0 |       0 |
| `common/keep_awake/menu.lua`               |      4 | 25 %  |        3 |       0 |       0 |
| `common/menu_counts.lua`                   |      3 | 0 %   |        3 |       0 |       0 |
| `common/sequences/check.lua`               |     25 | 88 %  |        3 |       0 |       0 |
| `common/sequences/engine.lua`              |     47 | 94 %  |        3 |       0 |       0 |
| `linux/personal_shortcuts.lua`             |      9 | 67 %  |        3 |       0 |       0 |
| `linux/timed_pause_owner.lua`              |      6 | 50 %  |        3 |       0 |       0 |
| `common/timed_pause.lua`                   |     10 | 80 %  |        2 |       0 |       0 |
| `linux/config_load.lua`                    |      9 | 78 %  |        2 |       0 |       0 |
| `common/catalogue.lua`                     |     11 | 91 %  |        1 |       0 |       0 |
| `common/keep_awake/auto_click_policy.lua`  |     14 | 93 %  |        1 |       0 |       0 |
| `common/physical_availability.lua`         |      8 | 88 %  |        1 |       0 |       0 |
| `common/sequences/listing.lua`             |      9 | 89 %  |        1 |       0 |       0 |
| `common/sequences/release_chord.lua`       |      6 | 83 %  |        1 |       0 |       0 |
| `linux/sequences_start.lua`                |      4 | 100 % |        0 |       0 |       0 |

<!-- /scores -->

### Tasks for six agents

Each agent owns its source files and writes new test files only. A common file
is tested once, in a contract of `_shared/tests/lua/shortcuts/` that both
drivers' runners load. Run each file whole first (`--file=`), then write.

#### 1. Text actions and CapsWord (Linux)

Files: `linux/engine/manager.lua`. New folder `shortcuts/manager/` of the Linux
tests. Imitate `shortcuts/text_actions/test_wrap_on_type.lua` and
`test_case_transforms.lua`.

- A wrap symbol typed over a selection wraps it; with none it types itself.
- Case transforms change the selection and give the clipboard back.
- CapsWord capitalizes the next word and ends on a separator, a pointer, a touch or a timeout.
- Line actions (select, delete to start or end, parentheses) press their keys in order and stop on a refusal.
- Plain paste types the clipboard text only, and refuses an empty clipboard.
- A disabled manager or a held configuration refuses every action.

#### 2. What a pressed key runs (Linux)

Files: `keyboard_shortcuts.lua`, `tap_keys.lua`, `accented_shortcuts.lua`,
`star_key_source.lua`, `config_load.lua` (all under `linux/engine/`). Imitate
`shortcuts/keyboard/test_manager.lua` and `test_accented_shortcuts.lua`.

- A bound chord runs its action once and never reaches the application; an unbound one does.
- A plain tap of a number-row key runs its action; a modifier, AltGr or no assignment lets it through.
- A chord on an accented key acts as the chosen letter, and follows a layout switch.
- The star slot binds only a key that types the real star at its base level.
- A failed configuration read is never retried by a key, only by the tick once the delay passed.

#### 3. Lifecycle and system owners (Linux)

Files: `scope.lua`, `script_chords.lua`, `keep_awake.lua`, `personal_shortcuts.lua`,
`sequences.lua`, `sequences_start.lua`, `timed_pause_owner.lua`. Imitate
`settings/scope/`, `shortcuts/keyboard/test_script_chords.lua` and
`shortcuts/sequences/test_sequences_adapter.lua`.

- Restore and clear change only their rows, and a refused write leaves file and dispatch as they were.
- AltGr chords run their slot's action; off or paused, only script management stays.
- The idle inhibitor is released only once its process, group and handles settled.
- The personal file is created from the template once and never overwritten.

#### 4. Double taps and sequences (common)

Files: `common/engine/sequences/`. Imitate the contracts
`sequences_contract.lua`, `sequence_session_contract.lua` and
`sequence_editor_contract.lua`.

- A trigger id is parsed or refused with its reason.
- The engine swallows, replays or fires each step of the shared vectors, and times out.
- A conflicting or duplicate binding is dropped and reported; a reserved chord only reported.
- The editor writes sparse rows and answers what was read back; a refused write changes nothing.
- Lone modifier releases count only alone, short and both released.

#### 5. Anti-sleep mode (common)

Files: `common/engine/keep_awake/`. Imitate the Linux
`shortcuts/test_auto_click_contract.lua` and `test_auto_click_module.lua`.

- Never click when locked, paused, in a secure field, outside the allowed apps or on an unreadable answer.
- One scan in flight, one click per tick, a cooldown between clicks, nothing after a stop.
- The matcher finds the pinned corpus targets within tolerance, at each scale, first in reading order.
- Text targets ignore case, accents and punctuation, within their edit distance.
- A broken presets file is left untouched and reported; each accepted edit is written atomically.
- The library window imports and exports presets and refuses what the store refuses.

#### 6. Slots, catalogs and small owners (common)

Files: the other files of `common/engine/`. Imitate
`shortcuts/test_physical_slots.lua` and the contracts
`timed_pause_contract.lua` and `personal_features_contract.lua`.

- Slot ids resolve to each driver's modifiers and back; unknown, repeated or misordered roles are refused.
- A physical slot is admitted only with a proven source, no collision and an output.
- A manual resume cancels the timed pause; a second pause replaces the first.
- A personal switch is lowercased, must be a bare key, and is saved.
- A missing or malformed tap-key list raises.

### Suspected bugs

None found: these sources were not reviewed line by line.

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                                              | Mutants |
| --------------------------------------------------------------------------------- | ------: |
| `packages/features/shortcuts/src/linux/engine/manager.lua`                        |    1451 |
| `packages/features/shortcuts/src/linux/engine/keyboard_shortcuts.lua`             |    1305 |
| `packages/features/shortcuts/src/linux/engine/scope.lua`                          |     864 |
| `packages/features/shortcuts/src/common/engine/keep_awake/auto_click_matcher.lua` |     728 |
| `packages/features/shortcuts/src/linux/engine/tap_keys.lua`                       |     581 |
| `packages/features/shortcuts/src/linux/engine/script_chords.lua`                  |     543 |
| `packages/features/shortcuts/src/common/engine/physical_slots.lua`                |     479 |
| `packages/features/shortcuts/src/common/engine/keep_awake/presets.lua`            |     422 |
| `packages/features/shortcuts/src/common/engine/sequences/editor.lua`              |     377 |
| `packages/features/shortcuts/src/common/engine/sequences/engine.lua`              |     376 |
| `packages/features/shortcuts/src/common/engine/keep_awake/library_host.lua`       |     338 |
| `packages/features/shortcuts/src/linux/engine/keep_awake.lua`                     |     330 |
| `packages/features/shortcuts/src/common/engine/keep_awake/text_target.lua`        |     314 |
| `packages/features/shortcuts/src/linux/engine/accented_shortcuts.lua`             |     272 |
| `packages/features/shortcuts/src/common/engine/sequences/grammar.lua`             |     263 |
| `packages/features/shortcuts/src/common/engine/star_slot_core.lua`                |     226 |
| `packages/features/shortcuts/src/linux/engine/sequences.lua`                      |     210 |
| `packages/features/shortcuts/src/common/engine/sequences/check.lua`               |     198 |
| `packages/features/shortcuts/src/common/engine/sequences/session.lua`             |     198 |
| `packages/features/shortcuts/src/common/engine/personal_features.lua`             |     169 |
| `packages/features/shortcuts/src/common/engine/slot_roles.lua`                    |     168 |
| `packages/features/shortcuts/src/linux/engine/star_key_source.lua`                |     159 |
| `packages/features/shortcuts/src/common/engine/sequences/config.lua`              |     150 |
| `packages/features/shortcuts/src/common/engine/sequences/driver.lua`              |     145 |
| `packages/features/shortcuts/src/common/engine/keep_awake/library.lua`            |     128 |
| `packages/features/shortcuts/src/common/engine/keep_awake/auto_click_policy.lua`  |     115 |
| `packages/features/shortcuts/src/common/engine/physical_conflicts.lua`            |     114 |
| `packages/features/shortcuts/src/common/engine/keep_awake/auto_click_session.lua` |     110 |
| `packages/features/shortcuts/src/common/engine/assignment.lua`                    |      93 |
| `packages/features/shortcuts/src/common/engine/sequences/display.lua`             |      93 |
| `packages/features/shortcuts/src/common/engine/catalogue.lua`                     |      86 |
| `packages/features/shortcuts/src/common/engine/timed_pause.lua`                   |      82 |
| `packages/features/shortcuts/src/common/engine/sequences/listing.lua`             |      72 |
| `packages/features/shortcuts/src/linux/engine/personal_shortcuts.lua`             |      72 |
| `packages/features/shortcuts/src/linux/engine/config_load.lua`                    |      70 |
| `packages/features/shortcuts/src/common/engine/physical_availability.lua`         |      62 |
| `packages/features/shortcuts/src/common/engine/sequences/release_chord.lua`       |      53 |
| `packages/features/shortcuts/src/linux/engine/timed_pause_owner.lua`              |      50 |
| `packages/features/shortcuts/src/common/engine/menu_counts.lua`                   |      29 |
| `packages/features/shortcuts/src/common/engine/keep_awake/menu.lua`               |      28 |
| `packages/features/shortcuts/src/linux/engine/sequences_start.lua`                |      28 |

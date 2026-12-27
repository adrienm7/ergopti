# Mutation lot: tap-hold-windows

Tap-hold engine, its settings writer and menus. Branch `mutation/tap-hold-windows`. Tests: windows. Rules: [README.md](README.md).

## Work to do

Measured with `--quick --mutant-budget=5`, one run per file (not the 60 s of the rules: with 60 s a single run could not finish in the session). « Not judged » mutants outlived 5 s of their nearest tests: treat them as survivors. Score = killed over killed, survived and unreached. Over the 11 files: 67.7 % (5,626 killed, 2,313 survivors, 366 unreached, 581 not judged, 70 invalid). No verdict cache branch was pushed: the pre-push hook refuses an orphan branch.

| File                                      | Mutants |  Score | Survived | No test reaches | Not judged |
| ----------------------------------------- | ------: | -----: | -------: | --------------: | ---------: |
| `engine/writer.ahk`                       |    2471 | 71.5 % |      530 |              80 |        312 |
| `ui/menu_taphold.ahk`                     |     949 | 50.6 % |      361 |              85 |         40 |
| `engine/tap_dance.ahk`                    |    1076 | 59.2 % |      405 |              28 |          0 |
| `engine/loader.ahk`                       |    1099 | 82.5 % |      158 |               0 |        179 |
| `engine/home_row.ahk`                     |     655 | 58.5 % |      211 |              59 |          1 |
| `engine/roll.ahk`                         |     590 | 64.4 % |      155 |              45 |         27 |
| `engine/home_row_input.ahk`               |     482 | 71.1 % |      121 |              16 |          2 |
| `engine/migration.ahk`                    |     556 | 79.5 % |      110 |               0 |         17 |
| `ui/home_row_window.ahk`                  |     376 | 67.2 % |       69 |              53 |          3 |
| `shared/buffered_data_snapshot_owner.ahk` |     461 | 73.3 % |      123 |               0 |          0 |
| `engine/home_row_settings.ahk`            |     241 | 70.7 % |       70 |               0 |          0 |

`roll_keys.ahk` (2 mutants) was not run: it is a block of static hotkeys that no test includes, by design.

[tap-hold-windows.survivors.tsv](tap-hold-windows.survivors.tsv) lists every survivor, unreached and not-judged mutant. Paths there use the manifest ids of `manifest/paths.json`.

Read before writing:

- The lane takes unit tests only. `tests/meta/keyboard/tap_hold/test_corpus_home_row.ahk` and `test_corpus_tap_dance.ahk` replay the shared corpora through `HomeRowMachine` and `TapDanceMachine`, so most survivors of those two machines are not judged by them. A unit file replaying the same corpus is the cheapest first step of agents 2 and 3.
- Engine sources are edited in `{tap_hold.package}/src/windows/`; the copies under `apps/ergoptia/src/windows/tap_hold/engine/` are generated mounts.
- A new test file must be included by `run_all.ahk` (skill `meta-test`).

### What no unit test enters

| File                        | Never entered by a unit test                                                                                                                                                       |
| --------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `engine/writer.ahk`         | `WriteTapDanceSlot`, `_TH_BuildTapDanceCandidate`, `WriteTapHoldBatch`; `_TH_BuildKeyDefs`, `_TH_BuildHoldOptions`, `_TH_EnumerateHoldModifierCombos` run only as the script loads |
| `engine/tap_dance.ahk`      | `TapDanceMachine.IsDance`, `_TapDanceReadPressTouched`, `_TapDanceJudgeActivity`                                                                                                   |
| `engine/roll.ahk`           | `TapHoldOwnHoldModifier`, `TapHoldOwnHoldLayer`, `_TapHoldRollOwnModifier`, `_TapHoldRollOwnLayer`; `_TapHoldReadRollKeys` runs only as the script loads                           |
| `engine/home_row.ahk`       | `_StartOneShot`, `Reconcile`                                                                                                                                                       |
| `engine/home_row_input.ahk` | `_HomeRowPressOwned`, `_HomeRowReleaseOwned`, `_HomeRowStillHeld`, `_HomeRowReport`                                                                                                |
| `ui/menu_taphold.ahk`       | `_TH_ResetAllToDefaults`, `_TH_DisableAll`, `_TH_ApplyTap`, `_TH_ApplyDanceSlot`, `_TH_NoneHoldOpt`, the `Call` of the disable, tap picker, dance picker and delay row classes     |
| `ui/home_row_window.ahk`    | `HomeRowWindow_Open`, `_HomeRowWindowPush`, `HomeRowWindow_Deliver`, `_HomeRowWindowFingering`                                                                                     |

### Agent 1: writer

Source: `engine/writer.ahk`. New files `test_writer_*.ahk` in `keyboard/engine/tap_hold/`; imitate `test_global_transaction.ahk` there (its injected writer, replace and authorize ports) and `test_duration_transaction.ahk`.

- A tap-dance slot is written, emptied and refused (unknown field, unknown action, empty key); an emptied slot stays `""` over inherited defaults and is removed otherwise.
- The menu shows the current hold of a key: a modifier, a combination, the layer, none, and a hand-written hold the picker does not offer; the picker marks the same one.
- A commit is refused and publishes nothing when the lease is lost, the file path changed, the live state was replaced, or `AuthorizeFn` answers anything but 1, before and after it runs.
- While the Tap-Holds category is off, a commit keeps the intent and leaves the runtime keys empty.
- A rejected stage file is deleted, and a failed deletion is told.
- The wizard import: only the named keys take the preset's fields; a customized, duplicate or unknown key refuses the whole import; the backup is byte for byte.
- A hold that brings the navigation layer creates `layers.toml` once, and undo removes only what it created.
- Scope restore and clear: refused without live state; after a commit the menu is followed once.

### Agent 2: tap dance

Source: `engine/tap_dance.ahk`. Imitate `test_tap_dance.ahk` (its clock and sender seams).

- A unit replay of the tap-dance corpus against `TapDanceMachine`.
- A press during which another key, a click or the wheel was used is no tap (through the real `_TapDanceReadPressTouched`, not the `_TapDancePressTouched` seam).
- Ctrl struck as AltGr's fake LCtrl while a dance holds it: counted taps run, the hold goes up, AltGr gets its own LCtrl, released with the key.
- The key each dance key types, and which keys are modifiers (held with nothing configured, they still are).
- A dance is rebuilt after a configuration edit; one under way finishes as it began.
- Pause: no modifier stays down and the next press starts at count 1.

### Agent 3: home row decisions

Sources: `engine/home_row.ahk`, `engine/home_row_settings.ahk`. New files; the machine is pure, give it a recording host.

- A unit replay of `_shared/tests/corpus/home_row/vectors.json` and `settings.json`.
- One-shot on the layer: armed by an unused tap, wraps the next key, canceled by the same modifier, forgotten by Escape.
- A release the lock screen took ends the key and its modifier (`Reconcile`).
- A modifier pressed alone and short types its letter; past the lone tap window it types nothing.
- Why a letter goes out at once: a modifier already held, the other hand's hold, a one-shot, a quick second tap, typing flow.
- `ReleaseAll` types what waits, lifts modifiers newest first, and swallows the releases that follow.
- Invalid settings are refused by the constructor, naming the field.

### Agent 4: home row input and window

Sources: `engine/home_row_input.ahk`, `ui/home_row_window.ahk`. Imitate `test_home_row.ahk` (`_THR_Play`) and `test_home_row_window.ahk`.

- A modifier whose press is refused is not held, and its release sends nothing.
- A lone Alt or Win release is masked so no menu opens; a used one is not masked.
- The delay timer and the watch are armed while a key is down and canceled after it; pause cancels both.
- Every key is itself when the Tap-Holds switch is off, in a listed game, in game mode and while a shortcut is recorded.
- After an event that throws, later keys are still heard.
- A release the key ledger reports lets the modifier go (the `watch` event).
- The window opens, receives the settings, and delivers a message to the page.

### Agent 5: rolled typing keys and snapshots

Sources: `engine/roll.ahk`, `shared/buffered_data_snapshot_owner.ahk`. Imitate `test_roll.ahk` (`_THR_World`) and `core/lifecycle/engine/test_buffered_data_snapshot_owner.ahk`.

- `TapHoldOwnHoldModifier` and `TapHoldOwnHoldLayer`: a typing key goes to the roll owner, every other key takes its hold at key-down.
- The list of rolled typing keys is read from the shared defaults; an unreadable list is logged and every hold is taken at key-down.
- A hold decided by the order of the releases presses the modifier or the layer, keeps it until the key comes up, then lets it go.
- Pause or a lost owner at each step: nothing is typed, pressed or replayed.
- A tap typed while the key is still down: nothing more until it is up.
- A hotkey name without a scan code is refused.
- Each substituted method or prototype makes the snapshot owner refuse (see the TSV).

### Agent 6: loader, migration and menu

Sources: `engine/loader.ahk`, `engine/migration.ahk`, `ui/menu_taphold.ahk`. Imitate `test_loader.ahk`, `test_migration.ahk` and `test_hand_sections.ahk`.

- Each malformed `tap_hold.toml` field keeps the rest of the file and says what was dropped.
- Migration refuses, and leaves the file untouched, when another transaction owns it, it is not UTF-8, its version is newer, the backup cannot be verified or publication fails.
- A malformed migration registry is refused, naming the step and the op.
- Menu: disable a key, pick a tap, fill and empty a dance slot, disable all, reset to defaults; each follows the change live, and a refused write follows nothing.
- Reset: refused without live state or path, or while another transaction runs; an authorization or deletion failure deletes and reloads nothing.
- A broker that cannot follow a change reloads instead.

### Suspected bugs and dead code

No bug was confirmed. No production code calls `IsTapHoldTapActive`, `_TH_NoneHoldOpt` or `WriteTapHoldBatch` (a no-op stub): decide whether to delete them rather than test them.

## Progress

### 27 December, 22:00 (Paris): judged again with the repaired tool, then stopped

Branch `mutation/tap-hold-windows-end`, merged with `dev` `7d751e4b96`. The merge took `dev`'s home row reader
(`HomeRowSections`, which reads inline and dotted tables), so the lot's own fix of inline tables gave way to it and its
two tests read the file as the driver does. Each file below ran alone with the tool of `dc04c85e66`,
`--check-equivalents --rejudge-unnamed --workers=2`, no time budget:

| File                           | Mutants | Killed | Timeout | Equivalent | Left                                                  |
| ------------------------------ | ------: | -----: | ------: | ---------: | ----------------------------------------------------- |
| `buffered_data_snapshot_owner` |     461 |    449 |       3 |          9 | 0                                                     |
| `home_row_settings`            |     272 |    269 |       0 |          1 | 2, since killed by a test and listed as an equivalent |
| `home_row_window`              |     376 |    366 |       2 |          7 | 0 (1 invalid)                                         |
| `migration`                    |     556 |    538 |       0 |         17 | 0 (1 invalid)                                         |
| `home_row_input`               |     484 |    453 |       6 |         12 | 2 survived, since tested and listed; 2 not judged     |
| `roll`                         |     586 |    509 |      10 |         67 | 0                                                     |
| `home_row`                     |     641 |    624 |       1 |         16 | 0                                                     |

The 2 not judged of `home_row_input` are the names of `_HomeRowYield`'s timing (line 452): the global is set as the script
loads, so `--quick` cannot judge them; the earlier note says `test_home_row_input_modifiers.ahk` kills them by hand.
Not judged again: `menu_taphold`, `tap_dance`, `loader`, `roll_keys`, `writer` (stopped part-way through
`menu_taphold`). Under the decision of 21:20 (the tap-hold engine moves to the Rust core) the lot lands what is
finished and does not chase its last survivors.

### 27 December, 09:30 (Paris)

Written 27 December, 09:30 (Paris): stopped before the end because the quota ran out. Branch
`mutation/tap-hold-windows-tests`, tests in `packages/features/keyboard/tests/windows/unit/engine/tap_hold/`. The tables
above and [tap-hold-windows.survivors.tsv](tap-hold-windows.survivors.tsv) are the measure made before this work.

**No survivor is known, but the 100 % is not confirmed.** The tool used so far believed one red run, which a loaded host
can cause by itself. The corrected tool (`56288bac93`, branch `mutation/tools-maintainer-mutation-tests`) counts a kill
only when the same test fails twice with the mutant and passes without it.

| File                           | Score with the earlier tool, equivalents judged | Kills never confirmed | Confirmed |
| ------------------------------ | ----------------------------------------------- | --------------------: | --------- |
| `home_row_settings`            | 100 %                                           |                     0 | yes       |
| `buffered_data_snapshot_owner` | 100 %                                           |                     3 | no        |
| `home_row`                     | 100 %                                           |                     9 | no        |
| `home_row_window`              | 100 %                                           |                    21 | no        |
| `migration`                    | 100 %                                           |                    21 | no        |
| `roll`                         | 100 %                                           |                    51 | no        |
| `menu_taphold`                 | 100 %                                           |                    88 | no        |
| `home_row_input`               | 100 %                                           |                   136 | no        |
| `tap_dance`                    | 100 %                                           |                   152 | no        |
| `loader`                       | not finished, 18 mutants without a verdict      |                    39 | no        |
| `writer`                       | not finished, 65 mutants without a verdict      |                    83 | no        |
| `roll_keys`                    | 100 % with its own test only (2 mutants)        |                     2 | no        |

The verdicts were in a container that is gone: the next run judges everything again. `loader`, `writer`, `roll` and
`roll_keys` take hours, because a mutant of code that runs at load meets the whole suite (about 10 minutes each).

To resume:

1. `bash tools/dev/install-cloud-host.sh`, `npm ci`, then work as the user `runner`.
2. Take the tool of `56288bac93` or later without committing it, and leave `tools/mutation/modules/` out: its copy of
   this lot's configuration is an old one. Not needed once that tool is on `dev`.
3. One file at a time, without a time budget:
   `node tools/mutation/run.cjs tools/mutation/modules/tap-hold-windows.mutation.json --file='**/<file>.ahk' --check-equivalents --report=<path outside the checkout>`.
   Two runs of two workers fill four cores; more makes tests unstable.
4. A survivor gets a deterministic test, or an entry in `equivalents` once reviewed. Each of the 309 entries names one
   mutant (checked by script).
5. One whole run without `--file`: only that one lists the stale entries. Then « Writing », step 5, of the README.

`test_copilot_chord.ahk` fails under Wine without any mutant, so it judges nothing here; this can only hide a kill.

Bugs corrected, each with a test seen red first (macOS and Linux are not concerned): a tap-dance press heard late lost its
modifier (`bab955fb`); inline home row tables were ignored in silence (`222b9e46`); a home row release only the key ledger
saw cost the next press its modifier (`0b70f863`).

Seen and not corrected, outside this lot:

- Windows `ParseTomlFile` keeps a dotted key whole: `keys.KeyF = "ctrl"` under `[home_row]` works on macOS and Linux, and
  is refused on Windows.
- `keyboard/ui/keyboard_map_window.ahk:124` still passes the `IsHold` argument of `_TH_MakeDancePickerFn`, read by nothing.
- `Machine:reconcile` in the shared `home_row.lua` has no production caller on macOS or Linux.
- `test:ahk-home-row-live` failed once in four runs on a loaded host (« ff » instead of « ffff »); cause not proven.

The last push left 1,235 Windows test files to CI (time budget of the hook).

### State of each part, as its author left it

#### Agent 1: writer.ahk (finished)

- All 8 shards, `--quick --mutant-budget=25`: 2382 killed (timeouts included) / 66 survived / 3 unreached / 9 not judged / 11 invalid of 2471. The 66 are listed equivalents; the 9 have a test committed since, each seen red by hand; the 3 were in `WriteTapHoldBatch`, deleted since.
- Bugs: none. Log wording only: two messages end with two dots, and `test_writer_commit` and `test_writer_stage` pin them.

#### Agent 2: engine/tap_dance.ahk

- HEAD of local/thw-2: b5a9946f test(tap-hold): strike the first dance key of a new process
- Score: 95.03 % at e24a583e (1007 killed, 53 survived, 7 timeout, 8 invalid, 0 unreached, 0 not judged; --quick --mutant-budget=60 --check-equivalents, 63 verdicts kept from cache). 51 of the 53 are the equivalents the lead accepted.
- Bug fixed: a press heard after its wait ended but before the timer ran lost its modifier (Ctrl+click = click). Seen red, then green.
  Linux: dance_down (dance_keys.lua) has the same order, but the daemon ticks at each event's own time before it
  (keyboard_hook.lua, \_tick_remapper before process), so a user should not meet it: read in the code, not run. macOS: Karabiner rules, no such code.
- Equivalents proposed: `equiv-tap_dance.json.` 51 entries, accepted by the lead.
- The other two, line 297 (queue) and line 594 (none), are killed by later commits: checked BY HAND, mutant applied, test red, source put back.
  No full measurement since: run one with the equivalents in the configuration.
- Line 297 needs a child process (fixtures/platform_child_tap_dance.ahk); running, active and dances were checked by hand the same way.
- Left: nothing known.
- Dead code: none found.

#### Agent 3: home row decisions (finished)

- `engine/home_row_settings.ahk`: 264 killed / 1 survived / 0 unreached / 0 not judged (`--quick --mutant-budget=60`). The survivor is a proposed equivalent.
- `engine/home_row.ahk`: last tool run, at `e8015ef0`, same options: 618 killed + 1 timeout / 22 survived / 14 unreached / 0 not judged. The 14 were all in `Forget`, deleted since. Of the 22, 16 are proposed equivalents; the other 6 were applied by hand one by one at `a5befdaf` and each turns a test red.
- Equivalents: `equiv-home_row.json` (16), `equiv-home_row_settings.json` (1), beside this file, not in the configuration yet. `--check-equivalents` not run.
- Left: one tool run of both files to confirm (the lead does it). Every file is committed.
- Bug fixed (`ce1b2d6c`): inline `keys = { … }` and `hands = { … }` under `[home_row]` were ignored in silence on Windows. macOS and Linux read them (run through their decoder and reader).
- Bug left: dotted `keys.KeyF = "ctrl"` under `[home_row]` is told unknown and not applied on Windows, applied on macOS and Linux. `ParseTomlFile` keeps a dotted key whole.
- Dead code: `HomeRowMachine.Forget` and its test deleted in `15da5152`; no caller anywhere in the repository.

#### Agent 4: home row input and window — done (commits 67c3e5e1, df277d7a, 966ec3ed; plus 17d302d0 of agent 5 on the modifiers test, not in worktree 4)

- `home_row_input.ahk`: 97.41 %, 452 killed (7 by timeout), 12 survived, 0 unreached, 2 not judged, 9 invalid (`--quick --mutant-budget=60`).
  The 12 are proposed in `equiv-home_row_input.json`. The 2 not judged (l.434, names of the yield's timing) are killed by `test_home_row_input_modifiers.ahk`, checked by hand.
- `home_row_window.ahk`: 97.87 %, 367 killed (5 by timeout), 8 survived, 0 unreached, 0 not judged, 1 invalid (same options), measured before 966ec3ed.
  7 are proposed in `equiv-home_row_window.json`; the 8th (l.335, condition true) is killed by 966ec3ed, checked by hand.
- Left: nothing by function. A run with the equivalents in the configuration (`--check-equivalents`) has not been done.
- Bug fixed (67c3e5e1, commit without a body, written before that rule): a release only the key ledger saw left its mark, so the next press of that key,
  when the ledger does not hold it (a remapper's), lost its modifier after one watch (1 s).
  macOS and Linux: not concerned, neither calls `Machine:reconcile` nor has a ledger watch; the macOS home row is Karabiner rules.
- Dead code: `Machine:reconcile` in the shared `home_row.lua` has no caller in the macOS or Linux production code.
- To know: `HomeRowKeysNeedReload` is not in the suite, so `test_home_row_window_open.ahk` defines a stand-in for it.

#### Agent 5: roll, snapshots, roll keys (finished)

- `roll.ahk`: 88.27 % before the equivalents (519 killed / 69 survived / 2 not judged; `--quick --mutant-budget=60`). All that is left is a listed equivalent. The unread field "name" of its state was removed after that run.
- `buffered_data_snapshot_owner.ahk`: 98.05 % (452 killed / 9 survived), same options. The 9 are listed equivalents.
- `roll_keys.ahk`: 2 killed of 2 with its own test alone (`test_roll_keys_hotkeys.ahk`, which strikes real keys in a child script). With the lot's configuration the tool takes a hotkey body for load-time code and queues every test: judge it without a time budget.
- To know: « a key held past the bounded wait is waited for again » (`test_roll_holds.ahk`) injects a mouse button. On a real Windows it may answer « not executed ».
- Bugs: none found.

#### Agent 6: migration, loader, menu_taphold (updated after the menu run)

- Tests written, green, `testgates` clean, committed (HEAD f5a427f1): test*migration*{registry,boot}, test*loader*{refusals,merge,tables,answers}, test*menu_taphold*{rows,commands,reset,prompts}.
- `migration.ahk`: **97.28 %** (537 killed / 15 survived / 0 unreached / 3 not judged, 1 invalid; `--quick --mutant-budget=60`). 17 of the 18 left are equivalents: equiv-migration.json. Line 108 `!(Registry is Map)` -> `(false)` is real and ran out of time: judge it with a larger budget.
- `loader.ahk`: **97.33 %** (1054 killed + 3 timeouts / 29 survived / 0 unreached / 12 not judged, 1 invalid; same options). 36 equivalents: equiv-loader.json. Lines 314, 348 and 464 got their test in e539f550, AFTER that run: to confirm. Line 734 (two, load-time) has a test, ran out of time.
- `menu_taphold.ahk`: **96.70 %** (876 killed + 33 timeouts / 31 survived / 0 unreached / 0 not judged; same options). 29 equivalents: equiv-menu_taphold.json. The two of line 250 got their test in f5a427f1 after the run, each seen red by hand.
- Left: nothing to write. The final judgment with --check-equivalents is the lead's.
- Bugs: none found.
- Dead code deleted in 1cf0384a: `_TH_NoneHoldOpt`, the stored `IsHold`, the « writer not loaded » branch of `_TH_DisableAll`. Left: the `IsHold` ARGUMENT of `_TH_MakeDancePickerFn` is read by nothing, but `keyboard/ui/keyboard_map_window.ahk:124` (lot keyboard-windows) passes it.

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                                             | Mutants |
| -------------------------------------------------------------------------------- | ------: |
| `packages/features/tap-hold/src/windows/engine/writer.ahk`                       |    2471 |
| `packages/features/tap-hold/src/windows/engine/loader.ahk`                       |    1099 |
| `packages/features/tap-hold/src/windows/engine/tap_dance.ahk`                    |    1076 |
| `apps/ergoptia/src/windows/tap_hold/ui/menu_taphold.ahk`                         |     949 |
| `packages/features/tap-hold/src/windows/engine/home_row.ahk`                     |     655 |
| `packages/features/tap-hold/src/windows/engine/roll.ahk`                         |     590 |
| `packages/features/tap-hold/src/windows/engine/migration.ahk`                    |     556 |
| `packages/features/tap-hold/src/windows/engine/home_row_input.ahk`               |     482 |
| `packages/features/tap-hold/src/windows/shared/buffered_data_snapshot_owner.ahk` |     461 |
| `apps/ergoptia/src/windows/tap_hold/ui/home_row_window.ahk`                      |     376 |
| `packages/features/tap-hold/src/windows/engine/home_row_settings.ahk`            |     241 |
| `packages/features/tap-hold/src/windows/engine/roll_keys.ahk`                    |       2 |

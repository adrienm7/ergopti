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
| `engine/home_row.ahk`       | `_StartOneShot`, `Forget`, `Reconcile`                                                                                                                                             |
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

No bug was confirmed. No production code calls `HomeRowMachine.Forget`, `IsTapHoldTapActive`, `_TH_NoneHoldOpt` or `WriteTapHoldBatch` (a no-op stub): decide whether to delete them rather than test them.

## Progress

Written 27 December, 01:09 (Paris). Branch `mutation/tap-hold-windows-tests`, tests in
`packages/features/keyboard/tests/windows/unit/engine/tap_hold/`. The tables above are the measure made before this work.

To resume: `bash tools/dev/install-cloud-host.sh`, `npm ci`, then as the user `runner`, one source file at a time:
`node tools/mutation/run.cjs tools/mutation/modules/tap-hold-windows.mutation.json --file='**/<file>.ahk' --quick --mutant-budget=60 --report=<path outside the checkout>`.
The first run measures the coverage of every test (about 8 minutes on four cores); the next ones start in 40 s.
Kill what each report lists or enter it in `equivalents`, then follow « Writing », step 5, of the README.

The proposed equivalents already in the configuration still need the final run with `--check-equivalents`. A note that
names an `equiv-*.json` file speaks of a working copy of these entries.

### State of each part, as its author left it

#### Agent 1: writer.ahk

- Tests committed (10 files, all green under Wine): `test_writer_commands`, `_commit`, `_stage`, `_delay`, `_model`, `_layer`, `_import`, `_catalog`, `_picker`, `_scope`.ahk. Every function of the source has been written for.
- Measured, `--quick --mutant-budget=25`: shards 1 to 3 of 8: 885 killed / 34 survived / 0 unreached / 4 not judged / 5 invalid of 927 or so. 33 of the 38 are proposed equivalents, the other 5 were killed by tests committed since.
- Under way: shards 4 to 8, same options (reports `writer-s<i>.json`). 68 equivalents in `equiv-writer.json`.
- Left: read those reports and kill what is left.
- Bugs: none confirmed. Log wording only: « Building tap-hold change … failed: The tap-hold source cannot be captured.. » ends with two dots.
- Dead code: `WriteTapHoldBatch`; the hold eviction of `_TH_KeyReportDocument` changes no answer (lines 1750-1753).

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

#### Agent 5 (branch local/thw-5)

- Last commit 581c09d7: no closure in the loop of test_roll_press. 17d302d0 before it: test_home_row_input_modifiers.ahk no longer leaves LShift in the ledger of owed releases (it turned six test_roll_holds tests red).
- `roll.ahk`: run finished, 88.27 % (519 killed, 69 survived, 0 unreached, 2 not judged; --quick --mutant-budget=60). The 71 left are all in equiv-roll.json with a reason (not run with --check-equivalents).
- `buffered_data_snapshot_owner.ahk`: tests written (test_buffered_data_snapshot_ports, \_leaves). Its run waits for a slot, no score yet.
- `roll_keys.ahk`: behavioral test written (test_roll_keys_hotkeys + fixtures/platform_child_roll_keys.ahk). Runs after the snapshot owner, no score yet.
- `roll.ahk` is not to be measured again (lead). Left: read those two runs, kill what survives, write equiv-buffered_data_snapshot_owner.json.
- Bugs: none found. Dead code: State["name"] of roll.ahk is written and never read.
- Red and not ours to hide: test_duration_transaction.ahk:417 fails here even in a run without the other agents' files.

#### Agent 6: migration, loader, menu_taphold (updated 01:45 Paris)

- Tests written, green, committed (HEAD 9619bdc3): test*migration*{registry,boot}, test*loader*{refusals,merge,tables,answers}, test*menu_taphold*{rows,commands,reset,prompts}.
- `loader` run (60 s) is queued or under way, then `menu_taphold`: their scores below are still the page's (5 s).
- `migration.ahk`: **97.28 %** measured (537 killed / 15 survived / 0 unreached / 3 not judged, 1 invalid; `--quick --mutant-budget=60`). 17 of the 18 left are equivalents, in equiv-migration.json. Line 108 `!(Registry is Map)` -> `(false)` is a real mutant that ran out of time: judge it with a larger budget.
- `loader.ahk`: page score 82.5 % (158 survived, 179 not judged). Same.
- `menu_taphold.ahk`: page score 50.6 % (361 survived, 85 unreached, 40 not judged). Same.
- Expected equivalents, to confirm by the run before any entry is written: `.Get(x, "")` or `.Get(x, 0)` defaults that only feed a type check; port defaults `0` -> `1` read by `HasMethod`; values of maps used as sets; `Authorized/Deleted/Released/Reloaded := false` overwritten before they are read (`_TH_ResetTapHoldConfig`).
- Left by function: whatever the three runs show. equiv-loader.json and equiv-menu_taphold.json are not written yet.
- Bugs: none found.
- Dead code: `_TH_NoneHoldOpt` (no caller); `_TH_DancePickerFnObj.IsHold` (stored, never read); in `_TH_DisableAll` the branch « writer is not loaded » (`IsSet` of a function is always true).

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

# Mutation lot: tap-hold-windows

Tap-hold engine, its settings writer and menus. Branch `mutation/tap-hold-windows`. Tests: windows. Rules: [README.md](README.md).

## Work to do

Measured with `--quick --mutant-budget=5`, one run per file (not the 60 s of the rules: with 60 s a single run could not finish in the session). « Not judged » mutants outlived 5 s of their nearest tests: treat them as survivors. Score = killed over killed, survived and unreached. Over the 11 files: 67.7 % (5,626 killed, 2,313 survivors, 366 unreached, 581 not judged, 70 invalid). The verdicts are on the branch `mutation/tap-hold-windows-cache`: copy its file into `.mutation-cache/` to keep the kills.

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

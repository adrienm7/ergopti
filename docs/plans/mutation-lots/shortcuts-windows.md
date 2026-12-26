# Mutation lot: shortcuts-windows

Shortcuts and the action picker. Branch `mutation/keyboard-windows`, which carries the three Windows lots measured together (keyboard, gestures, shortcuts). Tests: windows. Rules: [README.md](README.md).

## Status, 27 December 00:40 (Paris)

Tests are on `mutation/shortcuts-windows-tests` (not on `mutation/keyboard-windows`).

- **Written, green under Wine**: tasks 2 (anti-sleep library), 4 (action picker) and 6 (shortcut delivery).
- **Under way**: tasks 1 (auto-clicker), 3 (sequences) and 5 (menu and sequence editor).
- **Measured**: only task 6 (`physical_delivery`, `physical_slots`, `text_target`, `star_slot`, `timed_pause`, `utils`):
  1565 mutants, 1471 killed, 2 timeouts, 80 survivors, 12 not judged (94.85 %). Every survivor was read as equivalent
  except `physical_delivery.ahk` line 511, `"RAlt"`, seen only with a key physically held. None is in the configuration yet.
  Every other file is still to measure.
- **Bugs fixed (Windows only)**: an anti-sleep preset number written as a string was accepted; a refused anti-sleep
  image stayed on disk; an image entry that is an object raised in the import; a failed save gave the page no reason.
- **Bugs to check**: a modifier held at pause makes the first tap after resume ignored (`sequences/runtime.ahk`);
  a sequence limited to one app waits when a longer one exists only for another app (`sequences/engine.ahk`).

To resume, from a clean checkout of the branch, as a normal user (`tools/dev/install-cloud-host.sh`), one file at a time:

```bash
node tools/mutation/run.cjs tools/mutation/modules/shortcuts-windows.mutation.json --file=<source> --quick --mutant-budget=60 --report=../<name>.json
```

`node_modules` must be a real folder: a symlinked one stops the tool with `EEXIST`.

## Work to do

Measured by coverage and mutation under Wine with every unit test file that names something of the three lots (269 files). The meta tests are not part of the lane: a file that only a meta test reads counts as reached by none.

« No test reaches » is a mutant in a function no unit test enters (or in a file no unit test loads). « Not judged » is a mutant not run yet, or one whose tests could not be replayed in time. Every survivor listed in the TSV beside this page needs a test or a reasoned equivalent.

`tests/unit/` paths below are under `apps/ergoptia/src/windows/`. To measure again, get the campaign tool as the rules say and run `tools/mutation/modules/<lot>-windows.mutation.json`.

Scores are a first measure with `--quick --mutant-budget=20`, and without these test files, too slow to replay per mutant: `core/lifecycle/engine/reload/test_suspend_prefetch_receipt.ahk`, `core/ui/webview/test_editor_early_show_owner.ahk`, `core/ui/webview/test_error_dialog_startup_owner.ahk`, `core/ui/webview/test_model_browser_close_pause_owner.ahk`, `core/ui/webview/test_prompt_startup_owner.ahk`, `diagnostics/adapters/crash_report/test_screenshot_layered_native.ahk`, `gestures/engine/test_cycle_pause_owner.ahk`, `gestures/engine/test_keywatcher_owner.ahk`, `gestures/engine/test_pause_admission.ahk`, `gestures/engine/test_system_action_inflight_lifecycle.ahk`, `gestures/engine/test_system_action_lifecycle_timer.ahk`, `gestures/engine/test_user_command_lifecycle_owner.ahk`, `layouts/engine/emulation/test_number_row_native_hkl.ahk`, `layouts/engine/registry/test_rows_policy.ahk`, `platform/input/test_one_shot_rearm_admission.ahk`, `platform/input/test_suppressive_capture_settlement.ahk`, `settings/engine/persistence/test_feature_state_boot.ahk`, `test_config_scope_manifest.ahk` (below `tests/unit/`). A survivor may therefore be killed by one of them: run it before writing a test. A score counts killed over killed, survived and unreached; mutants not judged are left out of it.

**Read « ≤ » as an upper bound.** Where mutants are « not judged », most of them lived through a shared process and their replay alone never ran: expect them to be survivors, not kills. The TSV lists them with the state `not judged`; some of them may in fact be killed, since a kill seen only in a run that was cut short is not kept.

| File                                     | Mutants | Score        | Survivors | No test reaches | Not judged | Functions no test enters | Unit test files reaching it |
| ---------------------------------------- | ------- | ------------ | --------- | --------------- | ---------- | ------------------------ | --------------------------- |
| `shortcuts/ui/action_picker_webview.ahk` | 1305    | not measured | -         | 83              | 1222       | 6/34                     | 8                           |
| `engine/sequences/engine.ahk`            | 1073    | 85.2 %       | 150       | 9               | 0          | 1/34                     | 5                           |
| `engine/auto_click_matcher.ahk`          | 865     | not measured | -         | 0               | 865        | 0/23                     | 3                           |
| `engine/sequences/runtime.ahk`           | 834     | not measured | -         | 286             | 548        | 17/38                    | 5                           |
| `shortcuts/ui/menu/shortcuts.ahk`        | 756     | not measured | -         | 135             | 621        | 9/43                     | 13                          |
| `shortcuts/ui/sequences_editor.ahk`      | 743     | not measured | -         | 135             | 608        | 9/37                     | 1                           |
| `engine/physical_delivery.ahk`           | 604     | ≤ 100.0 %    | 0         | 0               | 230        | 0/20                     | 4                           |
| `engine/keep_awake_presets.ahk`          | 575     | not measured | -         | 3               | 572        | 1/21                     | 1                           |
| `engine/keep_awake_library_window.ahk`   | 477     | not measured | -         | 376             | 101        | 12/17                    | 1                           |
| `engine/auto_click.ahk`                  | 310     | not measured | -         | 212             | 98         | 22/28                    | 2                           |
| `engine/text_target.ahk`                 | 310     | 75.2 %       | 71        | 6               | 0          | 1/9                      | 1                           |
| `shared/star_slot.ahk`                   | 301     | not measured | -         | 0               | 301        | 0/6                      | 9                           |
| `engine/physical_slots.ahk`              | 259     | not measured | -         | 27              | 232        | 3/12                     | 7                           |
| `engine/auto_click_session.ahk`          | 212     | not measured | -         | 4               | 208        | 1/7                      | 1                           |
| `engine/auto_click_policy.ahk`           | 152     | not measured | -         | 0               | 152        | 0/5                      | 2                           |
| `shortcuts/ui/action_picker/init.ahk`    | 121     | not measured | -         | 12              | 109        | 2/7                      | 6                           |
| `engine/sequences/listing.ahk`           | 115     | not measured | -         | 0               | 115        | 0/2                      | 2                           |
| `engine/sequences/release_runtime.ahk`   | 99      | not measured | -         | 0               | 99         | 0/6                      | 4                           |
| `engine/timed_pause.ahk`                 | 77      | not measured | -         | 0               | 77         | 0/6                      | 5                           |
| `engine/sequences/release_chord.ahk`     | 61      | not measured | -         | 0               | 61         | 0/4                      | 3                           |
| `engine/sequences/layout_switch.ahk`     | 45      | not measured | -         | 0               | 45         | 0/4                      | 2                           |
| `engine/utils.ahk`                       | 14      | not measured | -         | 9               | 5          | 1/2                      | 2                           |

Not measured (only the coverage is known): `shortcuts/ui/action_picker_webview.ahk`, `engine/auto_click_matcher.ahk`, `engine/sequences/runtime.ahk`, `shortcuts/ui/menu/shortcuts.ahk`, `shortcuts/ui/sequences_editor.ahk`, `engine/keep_awake_presets.ahk`, `engine/keep_awake_library_window.ahk`, `engine/auto_click.ahk`, `shared/star_slot.ahk`, `engine/physical_slots.ahk`, `engine/auto_click_session.ahk`, `engine/auto_click_policy.ahk`, `shortcuts/ui/action_picker/init.ahk`, `engine/sequences/listing.ahk`, `engine/sequences/release_runtime.ahk`, `engine/timed_pause.ahk`, `engine/sequences/release_chord.ahk`, `engine/sequences/layout_switch.ahk`, `engine/utils.ahk`.

Paths are below `packages/features/shortcuts/src/windows/`, or below `apps/ergoptia/src/windows/` when they start with `shortcuts/`.

### Tasks

#### 1. Anti-sleep mode and auto-clicker

- Sources: `engine/auto_click.ahk`, `engine/auto_click_session.ahk`, `engine/auto_click_policy.ahk`, `engine/auto_click_matcher.ahk`.
- New test files in: `tests/unit/shortcuts/engine/`.
- Imitate: `tests/unit/shortcuts/engine/test_auto_click_session.ahk`.
- Start runs the active preset and ends with the keep-awake session; no click on a locked session, under Suspend or on a secure field.
- An edit is saved only when the store accepts it, by sibling file then replace; problems of the document are listed to the user.
- Status rows and the menu show the running preset; the switch toggles persist.
- A tick clicks where the image matched and puts the pointer back.

#### 2. Anti-sleep library

- Sources: `engine/keep_awake_library_window.ahk`, `engine/keep_awake_presets.ahk`.
- New test files in: `tests/unit/shortcuts/engine/`.
- Imitate: `tests/unit/shortcuts/engine/test_keep_awake_library_window.ahk`.
- Each message of \_shared/shortcuts/data/keep_awake_library.json gets its answer; an unknown one gets onFailure.
- Add, keep and reuse an image; a file that is not a PNG is converted or refused.
- Export then import gives the same preset with JSON booleans; a taken id or image name gets a fresh one; a foreign file is refused.

#### 3. Double taps and chord sequences

- Sources: `engine/sequences/runtime.ahk`, `engine/sequences/engine.ahk`, `engine/sequences/listing.ahk`, `engine/sequences/release_runtime.ahk`, `engine/sequences/release_chord.ahk`, `engine/sequences/layout_switch.ahk`.
- New test files in: `tests/unit/shortcuts/engine/sequences/`.
- Imitate: `tests/unit/shortcuts/engine/sequences/test_sequences_corpus.ahk`.
- Start binds only the first chords and nothing while Shortcuts is off; a second start is refused; reload and stop unbind all.
- A sequence captures the next keys, shows hints after the delay, cancels on Escape, a click or the timeout, and replays what it must.
- A lone modifier tap counts only within the time and with no other key.
- Step labels name the Windows keys; an unreadable step is refused; every callback does nothing under Suspend.

#### 4. The action picker

- Sources: `shortcuts/ui/action_picker_webview.ahk`, `shortcuts/ui/action_picker/init.ahk`.
- New test files in: `tests/unit/shortcuts/ui/`.
- Imitate: `tests/unit/shortcuts/engine/test_program_providers.ahk`.
- Each page message does what it names; a new workflow is created and bound to the slot that asked for it.
- The page receives its data once it has loaded, and a refused navigation closes without assigning.
- Picking a slot for a keyboard shortcut opens the picker on that slot.

#### 5. The menu and the sequence editor

- Sources: `shortcuts/ui/menu/shortcuts.ahk`, `shortcuts/ui/sequences_editor.ahk`.
- New test files in: `tests/unit/shortcuts/ui/`.
- Imitate: `tests/unit/shortcuts/ui/test_sequences_editor.ahk`.
- The submenu holds each block with its switch state; each toggle writes the setting and rebuilds.
- The wrap symbol prompt accepts, refuses and cancels.
- The editor lists triggers with their labels, warns on claimed modifiers, suspends the hotkeys while it captures and restores them, and saves what was picked.

#### 6. Delivering a shortcut to the right text

- Sources: `engine/physical_delivery.ahk`, `engine/physical_slots.ahk`, `engine/text_target.ahk`, `shared/star_slot.ahk`, `engine/timed_pause.ahk`, `engine/utils.ahk`.
- New test files in: `tests/unit/shortcuts/engine/`.
- Imitate: `tests/unit/shortcuts/engine/test_physical_shortcut_delivery.ahk`.
- A shortcut follows the key's physical position on each layout and drops when its owner is gone.
- Find-all in a text target returns every occurrence.
- A timed pause ends by itself and once.
- AddShortcut refuses a duplicate.

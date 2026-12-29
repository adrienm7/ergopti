# Mutation lot: gestures-windows

Gestures, screenshots, their settings. Branch `mutation/keyboard-windows`, which carries the three Windows lots measured together (keyboard, gestures, shortcuts). Tests: windows. Rules: [README.md](README.md).

## Work to do

Measured by coverage and mutation under Wine with every unit test file that names something of the three lots (269 files). The meta tests are not part of the lane: a file that only a meta test reads counts as reached by none.

« No test reaches » is a mutant in a function no unit test enters (or in a file no unit test loads). « Not judged » is a mutant not run yet, or one whose tests could not be replayed in time. Every survivor listed in the TSV beside this page needs a test or a reasoned equivalent.

`tests/unit/` paths below are under `apps/ergoptia/src/windows/`. To measure again, get the campaign tool as the rules say and run `tools/mutation/modules/<lot>-windows.mutation.json`.

Scores are a first measure with `--quick --mutant-budget=20`, and without these test files, too slow to replay per mutant: `core/lifecycle/engine/reload/test_suspend_prefetch_receipt.ahk`, `core/ui/webview/test_editor_early_show_owner.ahk`, `core/ui/webview/test_error_dialog_startup_owner.ahk`, `core/ui/webview/test_model_browser_close_pause_owner.ahk`, `core/ui/webview/test_prompt_startup_owner.ahk`, `diagnostics/adapters/crash_report/test_screenshot_layered_native.ahk`, `gestures/engine/test_cycle_pause_owner.ahk`, `gestures/engine/test_keywatcher_owner.ahk`, `gestures/engine/test_pause_admission.ahk`, `gestures/engine/test_system_action_inflight_lifecycle.ahk`, `gestures/engine/test_system_action_lifecycle_timer.ahk`, `gestures/engine/test_user_command_lifecycle_owner.ahk`, `layouts/engine/emulation/test_number_row_native_hkl.ahk`, `layouts/engine/registry/test_rows_policy.ahk`, `platform/input/test_one_shot_rearm_admission.ahk`, `platform/input/test_suppressive_capture_settlement.ahk`, `settings/engine/persistence/test_feature_state_boot.ahk`, `test_config_scope_manifest.ahk` (below `tests/unit/`). A survivor may therefore be killed by one of them: run it before writing a test. A score counts killed over killed, survived and unreached; mutants not judged are left out of it.

**Read « ≤ » as an upper bound.** Where mutants are « not judged », most of them lived through a shared process and their replay alone never ran: expect them to be survivors, not kills. The TSV lists them with the state `not judged`; some of them may in fact be killed, since a kill seen only in a run that was cut short is not kept.

| File                             | Mutants | Score        | Survivors | No test reaches | Not judged | Functions no test enters | Unit test files reaching it |
| -------------------------------- | ------- | ------------ | --------- | --------------- | ---------- | ------------------------ | --------------------------- |
| `engine/config.ahk`              | 1749    | ≤ 53.5 %     | 135       | 497             | 390        | 19/57                    | 67                          |
| `adapters/screenshots.ahk`       | 1564    | ≤ 89.1 %     | 0         | 90              | 738        | 6/58                     | 10                          |
| `adapters/touchpad_registry.ahk` | 526     | not measured | -         | 19              | 507        | 1/24                     | 6                           |
| `adapters/raw_touchpad.ahk`      | 449     | ≤ 50.8 %     | 125       | 94              | 1          | 9/34                     | 12                          |
| `adapters/touchpad_hid.ahk`      | 445     | ≤ 77.6 %     | 99        | 0               | 3          | 0/20                     | 3                           |
| `engine/click.ahk`               | 321     | not measured | -         | 0               | 321        | 0/9                      | 11                          |
| `gestures/ui/menu/gestures.ahk`  | 313     | not measured | -         | 5               | 308        | 1/18                     | 9                           |
| `adapters/window_cycle.ahk`      | 289     | not measured | -         | 3               | 286        | 1/10                     | 5                           |
| `engine/init.ahk`                | 229     | not measured | -         | 41              | 188        | 2/8                      | 8                           |
| `adapters/virtual_desktops.ahk`  | 218     | not measured | -         | 0               | 218        | 0/7                      | 1                           |
| `engine/incremental_tracker.ahk` | 201     | not measured | -         | 0               | 201        | 0/4                      | 2                           |
| `gestures/ui/conflicts.ahk`      | 197     | not measured | -         | 3               | 194        | 1/17                     | 9                           |
| `engine/direction.ahk`           | 174     | not measured | -         | 0               | 174        | 0/10                     | 3                           |
| `engine/incremental.ahk`         | 52      | not measured | -         | 0               | 52         | 0/6                      | 3                           |
| `engine/terminal_chords.ahk`     | 49      | not measured | -         | 0               | 49         | 0/5                      | 7                           |
| `engine/constants.ahk`           | 36      | not measured | -         | 0               | 36         | 0/3                      | 16                          |

Not measured (only the coverage is known): `adapters/touchpad_registry.ahk`, `engine/click.ahk`, `gestures/ui/menu/gestures.ahk`, `adapters/window_cycle.ahk`, `engine/init.ahk`, `adapters/virtual_desktops.ahk`, `engine/incremental_tracker.ahk`, `gestures/ui/conflicts.ahk`, `engine/direction.ahk`, `engine/incremental.ahk`, `engine/terminal_chords.ahk`, `engine/constants.ahk`.

Paths are below `packages/features/gestures/src/windows/`, or below `apps/ergoptia/src/windows/` when they start with `gestures/`.

### Tasks

#### 1. Choosing what a gesture does

- Sources: `engine/config.ahk`.
- New test files in: `tests/unit/gestures/engine/`.
- Imitate: `tests/unit/gestures/engine/test_binding_identity.ahk`.
- Each parameter picker (command, workflow, menu item, vision backend, application) stores the choice, and canceling stores nothing.
- A missing parameter is asked once; the assignment is refused without it.
- Saving all assignments writes exactly the changed slots, and a refused write keeps the old file.
- The touchpad restart is reserved once, aborted on failure, and runs elevated only when asked.
- Setup instructions and shortcut texts name the keys really configured; auto-configuration reports its end.

#### 2. Screenshots

- Sources: `adapters/screenshots.ahk`.
- New test files in: `tests/unit/gestures/adapters/`.
- Imitate: `tests/unit/gestures/engine/test_system_actions.ahk`.
- Window and full-screen captures are written under the screenshots folder with a free name, and the completion says where.
- A direct path outside the folder is refused.
- The clipboard is restored and a failed capture leaves no file and no success notice.

#### 3. The precision touchpad

- Sources: `adapters/raw_touchpad.ahk`, `adapters/touchpad_hid.ahk`, `adapters/touchpad_registry.ahk`.
- New test files in: `tests/unit/gestures/adapters/`.
- Imitate: `tests/unit/gestures/adapters/test_raw_touchpad_owner.ahk`.
- Raw input start, device learning and removal; the watchdog restarts a silent device once.
- An invalid setting is reported once and the minimum of each mode applies.
- HID reports of each shape give the right contacts; a short or foreign report gives none.
- The registry snapshot restores exactly what was there, absent values included.

#### 4. Recognizing a gesture

- Sources: `engine/click.ahk`, `engine/direction.ahk`, `engine/incremental.ahk`, `engine/incremental_tracker.ahk`, `engine/init.ahk`, `engine/terminal_chords.ahk`, `engine/constants.ahk`.
- New test files in: `tests/unit/gestures/engine/`.
- Imitate: `tests/unit/gestures/engine/test_incremental_direction_matrix.ahk`.
- Every direction at and around each threshold, diagonals included.
- Incremental gestures repeat once per step and stop on reversal.
- A configured shortcut text is parsed and sent with its modifiers released after it; a text it cannot read sends nothing.
- Click zones and their timings.

#### 5. Windows and desktops

- Sources: `adapters/window_cycle.ahk`, `adapters/virtual_desktops.ahk`.
- New test files in: `tests/unit/gestures/engine/`.
- Imitate: `tests/unit/gestures/engine/test_cycle_candidates.ahk`.
- Cycling order, windows left out, and the hook removed when the cycle ends.
- Switching past the first or last desktop, and a system without the interface.

#### 6. The menu and the system's own gestures

- Sources: `gestures/ui/menu/gestures.ahk`, `gestures/ui/conflicts.ahk`.
- New test files in: `tests/unit/gestures/engine/`.
- Imitate: `tests/unit/gestures/engine/test_swipe_slot_menu.ahk`.
- Each slot row shows its action; its picker stores the choice and rebuilds the menu.
- The master toggle flips every binding and keeps the assignments.
- A conflicting Windows gesture is shown, and the watch of the menu ends when it closes.

## Progress

Updated 27 December, 06:15 (Paris). Every test file is committed and passes under Wine. No file
has had the final run (`--check-equivalents`, no budget), so the scores below come from narrowed
runs, some of them completed by hand. The configuration holds 398 equivalents from those runs; those of `config.ahk`
were read again by a second agent, by reading consumers and probing, without a mutation run.

| File                                                       | State                                                                                         |
| ---------------------------------------------------------- | --------------------------------------------------------------------------------------------- |
| `virtual_desktops.ahk`                                     | 214 killed, 1 invalid, 3 equivalent, of 218                                                   |
| `window_cycle.ahk`                                         | 246 killed, 28 timeout, 3 invalid, 12 left (11 equivalent), of 289                            |
| `gestures/ui/conflicts.ahk`                                | 176 killed, 21 equivalent                                                                     |
| `gestures/ui/menu/gestures.ahk`                            | 302 killed, 11 equivalent                                                                     |
| `raw_touchpad`, `touchpad_hid`, `_registry`                | 1364 of 1420 killed, the rest equivalent                                                      |
| `constants`, `terminal_chords`                             | all killed                                                                                    |
| `direction`, `incremental`, `incremental_tracker`, `click` | only equivalents left                                                                         |
| `engine/init.ahk`                                          | done but line 382 (`WINEVENT_SKIPOWNTHREAD`), which Wine cannot observe                       |
| `engine/config.ahk`                                        | 91.2 % of 1749: 1559 killed, 152 survived (77 in the PowerShell worker), 22 not judged        |
| `adapters/screenshots.ahk`                                 | 1564 mutants: 1331 killed, 29 timeout, 13 invalid, 188 equivalent, 2 not judged within budget |

Bug fixed: saving a region capture threw on the first clipboard poll (`ClipWait` mode 2), in
`adapters/screenshots.ahk`, with a test seen red first.

Still open for `screenshots.ahk`: the `--check-equivalents` run has covered shard 1 of 6 only; 17 of
its equivalents rest on reading the uses, not on a try. The default keystroke of the clipboard mode has
no test (`InputHook` does not see it under Wine). Task 2 asks that a direct path outside the
screenshots folder be refused: the code has no such check and none was added.

In `config.ahk`, the PowerShell restart worker (lines 1262-1307, 77 survivors) is not equivalent: it
is only observed by running the script. To try on a real Windows: measure those lines there with
`tests/unit/gestures/engine/test_restart_worker_device_tree.ahk`.

Before the final measure, merge `origin/dev` (`a8492b5ee3` or newer).

Every measure ran before the repair of the Windows runner (`tools/mutation/ahk-runner.cjs` of
`9111a20c`): measure again with it.

To try on a real Windows, neither killed nor equivalent (8 mutants):

- `GestureScreenshotRegion` in `adapters/screenshots.ahk`, the guard right after the capture is
  published (7 mutants): only another thread ending the capture at that instant tells them apart.
- `engine/init.ahk`, the `hmodWinEventProc` argument of `SetWinEventHook` given 1 instead of 0.

The final run with `--check-equivalents --rejudge-unnamed` and the tool of `56288bac93` was stopped
part-way for lack of quota.

To resume: check out the branch, run `npm ci`, and measure with a copy of
`tools/mutation/modules/gestures-windows.mutation.json` kept outside the checkout and narrowed to
one source file and the gesture tests that reach it (the coverage pass of the full configuration
takes more than an hour):
`node tools/mutation/run.cjs <copy> --quick --mutant-budget=60 --report=<file outside the checkout>`.

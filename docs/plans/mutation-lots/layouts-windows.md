# Mutation lot layouts-windows: handover

Branch `mutation/layouts-windows`. Scope: `{ergoptia.windows}/layouts` (the lot brief
also named `menu` and `diagnostics`, never started). Lane `windows` (AutoHotkey v2
under Wine), configuration `tools/mutation/modules/layouts-windows.mutation.json`.

## Command

```sh
NODE_PATH=node_modules node tools/mutation/run.cjs \
  tools/mutation/modules/layouts-windows.mutation.json \
  --workers=3 --budget=6600 --mutant-budget=10 --report=<report.json>
```

The final run of the module drops `--mutant-budget` and adds `--check-equivalents`.
Keep `.mutation-cache/`: kills and coverage are reused.

## State

- Last run of the whole module: 23940 mutants, killed 18741, timeout 43, not run 4315, equivalent 27, survived 45, invalid 4, equivalent, not re-run 85, not judged 594, uncovered 86.
  A mutant without a verdict is not counted in any score below: these are not
  the score of the module.
- Install and register files (`adapters`, `engine/system_layout_install.ahk`,
  `engine/keylayout/registry*.ahk`, `ui/layout_manager/kbd_register*.ahk` and
  `composer*.ahk`): 97.09 % of 3720 mutants at their last complete run, before
  the last five tests.
- `not run` mutants are those the batches did not settle before the budget ran
  out, doubtful ones included: some of them will turn out to survive.
- The last run used the uncommitted speed repair of `f534da20ba`
  (`mutation/tool-ahk`, `ahk-batch.cjs` and `ahk-compose.cjs`).
- Never judged: `layouts/engine/layout.ahk` and
  `ui/layout_manager/kbd_register.ahk`.
- 0 files have every mutant judged and none open; 2 were never judged.
- `layouts-windows.survivors.tsv` lists the open and time-limited mutants of the
  last run.

## Scores

| File                                                                    | Score of judged mutants | Open | No verdict | Measure                              |
| ----------------------------------------------------------------------- | ----------------------- | ---- | ---------- | ------------------------------------ |
| `{ergoptia.windows}/layouts/adapters/keyboard_layout_install.ahk`       | 82.89 % of 152          | 26   | 5          | partial: 5 mutants without verdict   |
| `{ergoptia.windows}/layouts/adapters/keyboard_layout_switch.ahk`        | 95.83 % of 144          | 6    | 0          | complete                             |
| `{ergoptia.windows}/layouts/engine/accented_shortcuts.ahk`              | 100.00 % of 163         | 0    | 77         | partial: 77 mutants without verdict  |
| `{ergoptia.windows}/layouts/engine/digit_row_bindings.ahk`              | 100.00 % of 163         | 0    | 89         | partial: 89 mutants without verdict  |
| `{ergoptia.windows}/layouts/engine/emulation/number_row_send.ahk`       | 100.00 % of 47          | 0    | 30         | partial: 30 mutants without verdict  |
| `{ergoptia.windows}/layouts/engine/emulation/pause_layout_switch.ahk`   | 100.00 % of 135         | 0    | 27         | partial: 27 mutants without verdict  |
| `{ergoptia.windows}/layouts/engine/keylayout/catalogue.ahk`             | 100.00 % of 739         | 0    | 135        | partial: 135 mutants without verdict |
| `{ergoptia.windows}/layouts/engine/keylayout/catalogue_refresh.ahk`     | 100.00 % of 179         | 0    | 76         | partial: 76 mutants without verdict  |
| `{ergoptia.windows}/layouts/engine/keylayout/emulation.ahk`             | 99.16 % of 2255         | 19   | 651        | partial: 651 mutants without verdict |
| `{ergoptia.windows}/layouts/engine/keylayout/emulation_recents.ahk`     | 100.00 % of 71          | 0    | 30         | partial: 30 mutants without verdict  |
| `{ergoptia.windows}/layouts/engine/keylayout/extension.ahk`             | 100.00 % of 271         | 0    | 23         | partial: 23 mutants without verdict  |
| `{ergoptia.windows}/layouts/engine/keylayout/game_chat.ahk`             | 100.00 % of 326         | 0    | 63         | partial: 63 mutants without verdict  |
| `{ergoptia.windows}/layouts/engine/keylayout/game_chat_mode.ahk`        | 96.23 % of 398          | 15   | 116        | partial: 116 mutants without verdict |
| `{ergoptia.windows}/layouts/engine/keylayout/game_chat_vision.ahk`      | 100.00 % of 509         | 0    | 92         | partial: 92 mutants without verdict  |
| `{ergoptia.windows}/layouts/engine/keylayout/game_chat_vision_loop.ahk` | 99.28 % of 418          | 3    | 126        | partial: 126 mutants without verdict |
| `{ergoptia.windows}/layouts/engine/keylayout/game_keys.ahk`             | 96.96 % of 626          | 19   | 220        | partial: 220 mutants without verdict |
| `{ergoptia.windows}/layouts/engine/keylayout/parser.ahk`                | 100.00 % of 623         | 0    | 219        | partial: 219 mutants without verdict |
| `{ergoptia.windows}/layouts/engine/keylayout/registry.ahk`              | 100.00 % of 366         | 0    | 25         | partial: 25 mutants without verdict  |
| `{ergoptia.windows}/layouts/engine/keylayout/registry_download.ahk`     | 98.33 % of 419          | 7    | 0          | complete                             |
| `{ergoptia.windows}/layouts/engine/keylayout/source_emulation.ahk`      | 100.00 % of 1282        | 0    | 150        | partial: 150 mutants without verdict |
| `{ergoptia.windows}/layouts/engine/keylayout/tables.ahk`                | 100.00 % of 85          | 0    | 21         | partial: 21 mutants without verdict  |
| `{ergoptia.windows}/layouts/engine/layout.ahk`                          | -                       | -    | all        | not measured                         |
| `{ergoptia.windows}/layouts/engine/registry/altgr.ahk`                  | 100.00 % of 148         | 0    | 84         | partial: 84 mutants without verdict  |
| `{ergoptia.windows}/layouts/engine/registry/emulation_hotkeys.ahk`      | 100.00 % of 95          | 0    | 44         | partial: 44 mutants without verdict  |
| `{ergoptia.windows}/layouts/engine/registry/ergopti.ahk`                | 100.00 % of 485         | 0    | 337        | partial: 337 mutants without verdict |
| `{ergoptia.windows}/layouts/engine/registry/poll_helper.ahk`            | 99.40 % of 166          | 1    | 39         | partial: 39 mutants without verdict  |
| `{ergoptia.windows}/layouts/engine/registry/shift_caps.ahk`             | 98.83 % of 515          | 6    | 275        | partial: 275 mutants without verdict |
| `{ergoptia.windows}/layouts/engine/registry/watch.ahk`                  | 99.21 % of 126          | 1    | 70         | partial: 70 mutants without verdict  |
| `{ergoptia.windows}/layouts/engine/shortcut_layout.ahk`                 | 97.16 % of 176          | 5    | 90         | partial: 90 mutants without verdict  |
| `{ergoptia.windows}/layouts/engine/system_layout_install.ahk`           | 97.26 % of 73           | 2    | 0          | complete                             |
| `{ergoptia.windows}/layouts/ui/emulation_picker.ahk`                    | 100.00 % of 173         | 0    | 24         | partial: 24 mutants without verdict  |
| `{ergoptia.windows}/layouts/ui/layout_manager/composer.ahk`             | 99.93 % of 1345         | 1    | 2          | partial: 2 mutants without verdict   |
| `{ergoptia.windows}/layouts/ui/layout_manager/composer_check.ahk`       | 100.00 % of 492         | 0    | 6          | partial: 6 mutants without verdict   |
| `{ergoptia.windows}/layouts/ui/layout_manager/editor_window.ahk`        | 99.54 % of 1313         | 6    | 248        | partial: 248 mutants without verdict |
| `{ergoptia.windows}/layouts/ui/layout_manager/init.ahk`                 | 99.93 % of 1400         | 1    | 336        | partial: 336 mutants without verdict |
| `{ergoptia.windows}/layouts/ui/layout_manager/kbd_register.ahk`         | -                       | -    | all        | not measured                         |
| `{ergoptia.windows}/layouts/ui/layout_manager/kbd_register_core.ahk`    | 99.50 % of 597          | 3    | 5          | partial: 5 mutants without verdict   |
| `{ergoptia.windows}/layouts/ui/layout_manager/source_store.ahk`         | 99.32 % of 1479         | 10   | 182        | partial: 182 mutants without verdict |
| `{ergoptia.windows}/layouts/ui/menu/layout.ahk`                         | 100.00 % of 911         | 0    | 292        | partial: 292 mutants without verdict |
| `{ergoptia.windows}/layouts/ui/typing_trainer_window.ahk`               | 100.00 % of 50          | 0    | 14         | partial: 14 mutants without verdict  |

## Decisions taken

- An equivalent is recorded only after a real input was tried; what only Wine
  hides (short rename records, keyboard loading, WOW64 redirection) stays open.
- No test opens the Windows settings or installs an input profile.

## Traps

- The test framework stubs `MsgBox`: answer it with `TestMsgBoxResponder`. Capture
  log lines with `LoggerSetTestSink` and tray tips with `_NotifierDisplaySink`.
- A child script that fails to load hangs on an error window under Wine instead of
  printing: capture the display when a child never settles. A new call in
  `layout.ahk` needs a stub in `tests/fixtures/layouts/layout_engine_ports.ahk`.
- The `ahk-suite` gate stops after 900 s and still passes: run the files it lists
  as left, with `--budget=5400`.
- After merging `dev`, take its `tools/data/check-scans.json` before recording, and
  regenerate the site content and data keys after adding tracked files.
- The measurement runs in its own detached worktree so commits and pushes can go on.

## Product work left

- None found beyond the fixes already committed on this branch (the elevated
  keyboard registration entry loaded the wrong files).
- 64-bit AutoHotkey under Wine cannot reach the WOW64 branches of
  `adapters/keyboard_layout_install.ahk`: they need a 32-bit or real Windows run.

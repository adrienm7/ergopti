# Mutation lot: actions-macos-shortcuts

Text, application, system and mouse actions. Branch `mutation/actions-macos-shortcuts`. Tests: macos. Rules: [README.md](README.md).

## Status, 27 December (to resume from GitHub alone)

Branch `mutation/actions-macos-shortcuts-tests` (this replaces the name above). New tests are in
`packages/features/shortcuts/tests/macos/unit/engine/{apps_actions,keep_awake,mouse_and_pixel,screenshots,text_actions/transform,text_actions/wrap}/`.

- Tests written and committed for every file of the lot.
- Measured on 27 December, every file, two rounds of tests: 8,444 of 9,237 mutants killed (91.41 %).
  `text_dispatch.lua`, `text_continuation.lua`, `text_transform_grace.lua` 100 %,
  `screen_capture_flow.lua` 98.64 % (4 alive), `auto_click.lua` 96.25 % (6), `system.lua` 94.93 % (58),
  `ocr_capture.lua` 94.87 % (2), `apps.lua` 91.45 % (113), `system_mouse.lua` 90.79 % (117),
  `text.lua` 90.31 % (304), `screenshot_save.lua` 89.17 % (101), `system_pixel.lua` 87.10 % (88).
- Left: the 793 rows of the TSV. Reading the code, nearly all look unobservable (ids and counters where
  only uniqueness counts, return values no caller reads, a second guard doing the same job, dead state
  written and never read). Each still needs an input tried before it is listed in `equivalents`; a run
  with `--check-equivalents` then ends the lot.
- To judge: `M._cursor_steps` in `text.lua` has no reader (dead export). `text.lua` and `system_mouse.lua`
  log `table: 0x…` instead of `false` when a timer is handed back uncommitted (diagnostic only).
  A wrap or paste may stay pending if registering a completion callback raises and the first cancel is
  refused; the real adapter raises there only on a programming error, so it was not reproduced.
- Bugs fixed, each with its test: the plain paste replaced a clipboard holding no text (an image, a file)
  with an empty string and sent Cmd+V; a screen reading never answered when `sips` refused to start.
  Windows and Linux do not have either.

To measure one file, as a normal user, without the TSV in the working tree:

```bash
rm docs/plans/mutation-lots/actions-macos-shortcuts.survivors.tsv
node tools/mutation/run.cjs tools/mutation/modules/actions-macos-shortcuts.mutation.json \
	--file='packages/features/actions/src/macos/engine/shortcuts/<name>.lua' --report=/tmp/<name>.json
git checkout docs/plans/mutation-lots/actions-macos-shortcuts.survivors.tsv
```

## Work to do

Sources are in `packages/features/actions/src/macos/engine/shortcuts/`. The
driver loads identical mounted copies from
`apps/ergoptia/src/macos/shortcuts/engine/actions/`: tests require
`shortcuts.engine.actions.<name>`, and the tool changes both copies. Edit a source
in the package and regenerate the mount, never the copy alone.

### How it was measured

- Configuration: `tools/mutation/modules/actions-macos-shortcuts.mutation.json`,
  as a normal user. Test folders: `shortcuts/`, `gestures/engine/actions/`,
  `ai/engine/features/`, `ai/engine/prediction/selection/`, `platform/system/`
  and the keep-awake library tests of `menu/ui/shortcuts/`.
- Tests that only load these modules (menus, keyboard, hotstrings) were left out
  to keep the run short. On a spread sample of 250 mutants, the wider set killed
  2 of the 103 survivors: expect about 2 % of the listed ones to die there.
- A score counts killed and timed out mutants over killed, survived and
  unreached ones. Overall: 5,128 killed of 9,205 (55.7 %).
- `ocr_capture.lua` is required by no test: its 39 mutants are all unreached.
- `screenshot_save.lua` has a test that fails as root (a refused unlink is not
  refused there): run everything as a normal user.
- Every file is mutated in full: nothing was sampled or left out.
- `actions-macos-shortcuts.survivors.tsv`, beside this page, lists every
  surviving or unreached mutant of the measured files; its `file` column is
  relative to the source folder above.
- The tool takes every `.json`, `.toml` and `.tsv` file of the checkout as test
  data: changing one, this lot's TSV included, forgets all verdicts. No cache
  branch was pushed for that reason. Delete the TSV from the working tree while
  measuring.

<!-- scores -->

| File                       | Mutants | Score  | Survived | No test | Not run |
| -------------------------- | ------: | ------ | -------: | ------: | ------: |
| `text.lua`                 |    3116 | 54.4 % |     1421 |       0 |       0 |
| `apps.lua`                 |    1321 | 55.1 % |      593 |       0 |       0 |
| `system_mouse.lua`         |    1270 | 49.9 % |      636 |       0 |       0 |
| `system.lua`               |    1143 | 64.4 % |      407 |       0 |       0 |
| `screenshot_save.lua`      |     921 | 61.5 % |      355 |       0 |       0 |
| `system_pixel.lua`         |     682 | 54.8 % |      308 |       0 |       0 |
| `screen_capture_flow.lua`  |     294 | 66.7 % |       98 |       0 |       0 |
| `auto_click.lua`           |     160 | 32.5 % |      108 |       0 |       0 |
| `text_continuation.lua`    |      96 | 74.0 % |       25 |       0 |       0 |
| `text_transform_grace.lua` |      88 | 44.3 % |       49 |       0 |       0 |
| `text_dispatch.lua`        |      75 | 49.3 % |       38 |       0 |       0 |
| `ocr_capture.lua`          |      39 | 0.0 %  |        0 |      39 |       0 |

<!-- /scores -->

### Tasks for six agents

Each agent owns its source files and writes new test files only, under
`apps/ergoptia/src/macos/tests/unit/shortcuts/engine/`. The fixtures of
`tests/support/core/system_actions_fixture.lua` and
`tests/support/shortcuts/initial_clipboard_fixture.lua` load these modules with
native doubles.

#### 1. Text transforms: what replaces the user's selection

Files: `text.lua` (`do_transform`, lines 800 to 1190), `text_dispatch.lua`,
`text_transform_grace.lua`, `text_continuation.lua`. New folder
`text_actions/transform/`. Imitate `text_actions/test_text_pause_ownership.lua`.

- A transform copies the selection, pastes the result, reselects it and gives the previous clipboard back, in that order.
- Nothing selected: nothing is pasted, the clipboard is restored, `on_empty` runs once.
- A callback that returns false, raises or returns a non-string pastes nothing and restores the clipboard.
- A second transform, or a sibling parent's one, is refused while one owns the clipboard.
- A refused timer, clipboard clear, clipboard write or key stroke ends the transform and restores the clipboard.
- A refused restore is retried until it succeeds; the owner is kept and successors are refused meanwhile.
- A focus change, or a continuation that answers false or raises, stops the next stage and never revives.
- The reselection covers the composed characters of the result and stops at the maximum length.
- A pause after the paste handoff keeps the pasted clipboard for the full delay, then restores it.
- `text_dispatch`: a refused admission or seal cancels the transaction; a late completion of an old one is ignored; a pending payload refuses a new one.
- `text_continuation`: no tracker, or an unclassified destination (no pid, window, generation or element), gives no receipt.

#### 2. Plain paste, wraps and the public text actions

File: `text.lua` (lines 1 to 800 and 1190 to the end). New folder
`text_actions/wrap/`. Imitate
`text_actions/test_wrap_selection_atomic_transaction.lua`,
`text_actions/clipboard/test_plain_paste_ownership.lua` and
`system_actions/test_wrap_decisions.lua`.

- Plain paste sends the text flavor only and restores the rich clipboard afterwards, unless the user copied something else meanwhile.
- Plain paste is refused without a classified destination and aborts, clipboard restored, when focus moves.
- `wrap_selection` returns true only when paste and restore are both armed; every refusal returns false and leaves the clipboard as it was.
- A pause during a wrap keeps cleanup debt until the paste producer ends; resume reopens admission only then.
- `surround_with_parens` types both parentheses around the line, and retries a refused closing one.
- `select_line` and `select_word` send their two strokes in order and nothing while paused or while a text action owns the sink.
- `selection_uppercase`, `lowercase`, `titlecase` and the toggles change accented letters as the shared case vectors say.
- `wrap_copied_selection` refuses empty delimiters; `read_copied_selection` and `replace_copied_selection` refuse wrong argument types and never paste over another selection.
- The active pairs: a disabled pair owns no key, custom symbols wrap from both delimiters, a pair shipped off never wraps by default.
- Pause, resume and stop: one parent never settles the other's work, and a repeated pause or resume changes nothing.

#### 3. Applications, paths and the web search

File: `apps.lua`. New folder `apps_actions/`. Imitate
`text_actions/test_copy_or_open_clipboard_transaction.lua`,
`text_actions/test_open_target_vectors.lua` and
`system_actions/test_apps_pause_ownership.lua`.

- In a file manager the shortcut copies the path and tells which; if the clipboard stays empty it falls back to the selection.
- Elsewhere it copies the selection, restores the clipboard and opens what the text names, or searches the web for plain text.
- A clipboard another program changed after the read is never overwritten by the old snapshot.
- A missing path, a bare file name or a Windows path is notified and never searched.
- Downloads: an existing Finder window is focused; otherwise a file manager is started, then the folder opened after the delay.
- A running file manager is preferred over a launch, in the list's order.
- System Settings falls back to System Preferences.
- A refused timer, process or observer leaves the parent closed until the handle settles; resume then reopens it.
- The sibling parent keeps working while one is paused.

#### 4. Screenshots and text capture

Files: `screenshot_save.lua`, `screen_capture_flow.lua`, `ocr_capture.lua`.
New folder `screenshots/`. Imitate
`system_actions/test_screenshot_save_capture_verdicts.lua`,
`system_actions/test_screen_recording_stale_reset.lua` and
`gestures/engine/actions/test_screen_reading_capture.lua`.
`ocr_capture.lua` has no test at all: start with it.

- OCR: no permission, Escape, a failed capture, an unavailable selector and a saved region each answer their own reason; the temporary file is removed; the notice names the number of lines.
- Without Screen Recording the first refusal resets the stale entry once, prompts and opens the pane; later ones only explain.
- Verdicts: cancel is silent, a non-zero exit with output fails, a copy by held Control counts, a success needs a non-empty file or a verified clipboard.
- A saved screenshot names one file per display for a whole-screen capture and fails if one is missing.
- A clipboard capture never targets `-c` and announces success only after the image is read back.
- A screen reading returns the image, « cancelled » or « failed », downscales only above the maximum edge, sends the original when `sips` fails, and leaves no file.
- A pause drops the result, keeps the parent closed until processes and files are gone, and resume reopens without replaying.

#### 5. Keep-awake, event taps and the auto-clicker

Files: `system.lua`, `auto_click.lua`. New folder `keep_awake/`. Imitate
`system_actions/test_keep_awake.lua`,
`system_actions/test_system_eventtap_transaction.lua` and
`system_actions/test_auto_click_contract.lua` (the latter is very slow under
coverage: write small cases in new files).

- Real input ends keep-awake and shows the end notice once; its own events, modified keys, the first second and moves within the jitter do not.
- A refused watcher or timer refuses the activation and leaves no banner; retained debt blocks the next one.
- Pause then resume restores keep-awake only when it was on.
- The layer wheel consumes a bound turn only while the layer is held, once per notch; other turns scroll.
- The wrap tap swallows the key only when the replacement is scheduled; Cmd or Ctrl, no selection or a bad pair pass it through; a consumed selection is not wrapped twice.
- Auto-click: a preset with nothing warns and refuses; the toggle stops both halves; the clicker ends with the keep-awake session; each click counts in the menu row.

#### 6. Mouse, displays and the pixel color

Files: `system_mouse.lua`, `system_pixel.lua`. New folder `mouse_and_pixel/`.
Imitate `system_actions/test_system_mouse_pause_ownership.lua`,
`system_actions/test_system_pixel_pause_ownership.lua` and
`system_actions/test_pixel_png_filters.lua`.

- Teleport goes to the center of the next screen, wraps after the last, and warns with one screen.
- The spotlight draws a circle on the cursor's screen and a cross on every other, ends on a mouse move or after its duration, and is announced.
- Display mirroring offers Python when none is native, tells a single screen apart, and refuses a second toggle while one runs.
- Screen lock and emoji picker answer false when the native call refuses.
- The pixel color is read at the cursor, copied and announced; a failed capture, decode or clipboard write notifies and copies nothing.
- The interactive screenshot reports copied, canceled and failed apart, and removes its temporary file.
- A pause terminates the running process and keeps admission closed until it exits.

### Suspected bugs

To confirm with a failing test first (read in the code, not reproduced):

- `text.lua`, `M.paste_as_plain_text`: a clipboard holding no text (an image, a
  file) is replaced by an empty string and Cmd+V is still sent, which may delete
  the selection. Windows (`GesturePastePlain`) keeps the native paste for such a
  clipboard and Linux (`paste_plain`) refuses with a warning. Task 2.

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                                            | Mutants |
| ------------------------------------------------------------------------------- | ------: |
| `packages/features/actions/src/macos/engine/shortcuts/text.lua`                 |    3116 |
| `packages/features/actions/src/macos/engine/shortcuts/apps.lua`                 |    1321 |
| `packages/features/actions/src/macos/engine/shortcuts/system_mouse.lua`         |    1270 |
| `packages/features/actions/src/macos/engine/shortcuts/system.lua`               |    1143 |
| `packages/features/actions/src/macos/engine/shortcuts/screenshot_save.lua`      |     921 |
| `packages/features/actions/src/macos/engine/shortcuts/system_pixel.lua`         |     682 |
| `packages/features/actions/src/macos/engine/shortcuts/screen_capture_flow.lua`  |     294 |
| `packages/features/actions/src/macos/engine/shortcuts/auto_click.lua`           |     160 |
| `packages/features/actions/src/macos/engine/shortcuts/text_continuation.lua`    |      96 |
| `packages/features/actions/src/macos/engine/shortcuts/text_transform_grace.lua` |      88 |
| `packages/features/actions/src/macos/engine/shortcuts/text_dispatch.lua`        |      75 |
| `packages/features/actions/src/macos/engine/shortcuts/ocr_capture.lua`          |      39 |

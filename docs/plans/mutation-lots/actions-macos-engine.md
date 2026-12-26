# Mutation lot: actions-macos-engine

Action dispatcher, clicks, Apple Shortcuts. Branch `mutation/actions-macos-engine`. Tests: macos. Rules: [README.md](README.md).

## Work to do

914 of 9286 mutants judged: 63.3 % killed, 332 survived, 3 unreached.

Measured on a uniform 1/10 sample (`--shard=1/10`), which reached every Lua file.
A score is that of the sampled mutants; expect about ten times as many survivors
in the whole file. The TSV lists the survivors seen; run your own files with
`--file=` to get all of theirs. `apple_shortcuts_query.js` is not measured: the
macOS Lua lane cannot judge JavaScript. The configuration runs the action,
platform/system and system_actions unit tests and the unit tests elsewhere that
name these modules. Paths below use the placeholders of `manifest/paths.json`.

Run the tool as a normal user. Any change to a JSON, TOML or TSV file of the
checkout discards every cached verdict and coverage: keep one checkout for
measuring, apart from the one where the page and the configuration are edited.

### Tasks

Six agents, each with its own source files and new test files under
`{ergoptia.macos}/tests/unit/gestures/engine/actions/` unless said otherwise.

1. **Typing and searching** (`actions.lua`: lookup, search capture and clipboard,
   `send_input_action`, `type_text`, `request_prompt_prediction`; imitate
   `test_search_acquisition.lua`, `test_lookup_transaction.lua`, `test_send_input_actions.lua`).
   - The user's clipboard is restored after a search, on success, timeout, refusal and pause.
   - A search or prediction that loses its window or is paused types nothing.
2. **Windows, spaces and layers** (`actions.lua`: spaces, dock, application switch,
   native switcher, navigation layer, mouse actions; imitate `test_apps_layer_actions.lua`,
   `test_system_layer_actions.lua`).
   - Next and previous space wrap; a missing space answers nothing done.
   - The navigation layer is set and cleared, and cleared on every exit.
3. **Parameters and dispatch** (`actions.lua`: parameter prompt, errors and guards,
   `run_program`, cleanup and resume; `user_actions.lua`; imitate `test_run_program.lua`,
   `test_user_actions.lua`, `test_save_reload.lua`).
   - Each invalid parameter is refused with its own message and nothing is saved.
   - An action captured before a change of parameter or of window is not delivered.
4. **Held clicks** (`actions_click.lua`; imitate `test_click_acquisition_transaction.lua`,
   `test_click_mouseup_construction_failure.lua`, `test_snap_rclick.lua`).
   - Every failure while taking a held click releases the mouse button and every tap.
   - A key or the other side's tap releases the click; toggling twice leaves no button down.
5. **Timers and child processes** (`actions_aux_owner.lua`; imitate
   `test_aux_deadline_publication.lua`, `test_aux_pause_ownership.lua`).
   - A timer or command that cannot start, stop or be released is reported and retried; pause settles all.
6. **System, shortcuts and pointer** (`system_actions.lua`, `apple_shortcut_action.lua`,
   `apple_shortcuts*.lua`, `mouse_control.lua`, `screen_text_native.lua` and the small action files;
   imitate `test_system_actions.lua`, `platform/system/test_apple_shortcuts.lua`,
   `platform/system/test_mouse_position_admission.lua`, `desktop_actions/test_pointer_actions.lua`).
   - Mute, force quit, centering the mouse, new file and terminal in the Finder folder: done, and each refusal said.
   - Apple Shortcuts: listing, running, delivering the output, temporary file removed, each bad reply refused.
   - The screen under the pointer and its frame, on one and several screens; a button held is seen.
   - `screen_text_native.lua` is reached by no test.

No bug is suspected from this measurement.

### Measured per file

| File                                                      | Listed | Judged |        Score | Survived | Unreached |
| --------------------------------------------------------- | -----: | -----: | -----------: | -------: | --------: |
| `{actions}/src/macos/engine/actions.lua`                  |   3818 |    381 |         64 % |      138 |         0 |
| `{actions}/src/macos/engine/actions_click.lua`            |   1114 |    111 |         51 % |       54 |         0 |
| `{actions}/src/macos/engine/actions_aux_owner.lua`        |   1055 |    106 |         61 % |       41 |         0 |
| `{actions}/src/macos/adapters/apple_shortcuts.lua`        |    648 |     65 |         80 % |       13 |         0 |
| `{actions}/src/macos/adapters/apple_shortcuts_native.lua` |    512 |     52 |         79 % |       11 |         0 |
| `{actions}/src/macos/engine/apple_shortcut_action.lua`    |    415 |     42 |         62 % |       16 |         0 |
| `{actions}/src/macos/engine/system_actions.lua`           |    395 |     40 |         50 % |       20 |         0 |
| `{actions}/src/macos/adapters/mouse_control.lua`          |    278 |     27 |         52 % |       13 |         0 |
| `{actions}/src/macos/adapters/apple_shortcuts_cli.lua`    |    262 |     26 |         77 % |        6 |         0 |
| `{actions}/src/macos/engine/user_actions.lua`             |    179 |     17 |         59 % |        7 |         0 |
| `{actions}/src/macos/engine/app_switch.lua`               |    168 |     17 |         76 % |        4 |         0 |
| `{actions}/src/macos/adapters/apple_shortcuts_query.js`   |    155 |      0 | not measured |        0 |         0 |
| `{actions}/src/macos/engine/action_confirm.lua`           |     59 |      6 |        100 % |        0 |         0 |
| `{actions}/src/macos/engine/session_actions.lua`          |     58 |      6 |         83 % |        1 |         0 |
| `{actions}/src/macos/engine/pointer_actions.lua`          |     43 |      4 |         25 % |        3 |         0 |
| `{actions}/src/macos/engine/ai_actions.lua`               |     42 |      4 |         50 % |        2 |         0 |
| `{actions}/src/macos/engine/window_actions.lua`           |     41 |      5 |         60 % |        2 |         0 |
| `{actions}/src/macos/engine/speech_actions.lua`           |     22 |      2 |         50 % |        1 |         0 |
| `{actions}/src/macos/adapters/screen_text_native.lua`     |     22 |      3 |          0 % |        0 |         3 |

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                                      | Mutants |
| ------------------------------------------------------------------------- | ------: |
| `packages/features/actions/src/macos/engine/actions.lua`                  |    3818 |
| `packages/features/actions/src/macos/engine/actions_click.lua`            |    1114 |
| `packages/features/actions/src/macos/engine/actions_aux_owner.lua`        |    1055 |
| `packages/features/actions/src/macos/adapters/apple_shortcuts.lua`        |     648 |
| `packages/features/actions/src/macos/adapters/apple_shortcuts_native.lua` |     512 |
| `packages/features/actions/src/macos/engine/apple_shortcut_action.lua`    |     415 |
| `packages/features/actions/src/macos/engine/system_actions.lua`           |     395 |
| `packages/features/actions/src/macos/adapters/mouse_control.lua`          |     278 |
| `packages/features/actions/src/macos/adapters/apple_shortcuts_cli.lua`    |     262 |
| `packages/features/actions/src/macos/engine/user_actions.lua`             |     179 |
| `packages/features/actions/src/macos/engine/app_switch.lua`               |     168 |
| `packages/features/actions/src/macos/adapters/apple_shortcuts_query.js`   |     155 |
| `packages/features/actions/src/macos/engine/action_confirm.lua`           |      59 |
| `packages/features/actions/src/macos/engine/session_actions.lua`          |      58 |
| `packages/features/actions/src/macos/engine/pointer_actions.lua`          |      43 |
| `packages/features/actions/src/macos/engine/ai_actions.lua`               |      42 |
| `packages/features/actions/src/macos/engine/window_actions.lua`           |      41 |
| `packages/features/actions/src/macos/engine/speech_actions.lua`           |      22 |
| `packages/features/actions/src/macos/adapters/screen_text_native.lua`     |      22 |

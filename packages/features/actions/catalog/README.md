<!-- packages/features/actions/catalog/README.md -->

# @ergopti/actions-catalog

The actions any Ergoptia binding can run on each system: their ids, menu order, emitted keys, values and confirmations, and the slots and chords that carry them.

## Purpose

The single source of truth for every bindable action: gestures, keyboard
slots, tap-holds, the magic key, hotstrings, menus and workflows all offer the
same catalogue. No driver reads it at runtime.
`tools/codegen/actions/codegen-action-catalogue.cjs` turns `actions.toml` into one
catalogue per driver, already filtered to that driver's platform, with the
picker order, heading levels and locale keys resolved. The code that runs an
action stays in the app.

The drivers and the generators still read these files from the app's shared
tree: `common/shortcuts/data/actions/` is a generated mount of `common/` and
`platforms/windows/` (manifest/paths.json `mounts`). Edit the files here,
never the mount; `npm run gen` and the pre-commit hook rewrite it.

## Public API

The public entry is `common/actions.toml`. Every other file is addressed by its
path below this folder.

## Data

In `common/`:

| File                          | Description                                                                      |
| ----------------------------- | -------------------------------------------------------------------------------- |
| `actions.toml`                | Every action with its platform, keystrokes, parameter kind and requirements      |
| `modifier_chords.json`        | The modifier + key matrix each driver registers as chord actions                 |
| `send_keys.json`              | Named keys, modifiers and text limit of the send_key/shortcut/text actions       |
| `script_chords.json`          | The four script chords' slots, their key on each driver, the paused actions      |
| `slot_roles.json`             | The neutral slot grammar: modifier roles and the modifier each driver calls them |
| `tap_keys.json`               | The keys a tap alone may bind an action to                                       |
| `terminal_chords.toml`        | The keys an editing action sends inside each terminal                            |
| `brightness.json`             | The bounds and steps of the screen brightness actions                            |
| `program_providers.json`      | The programs that can run a script of « run a program »                          |
| `program_provider_rules.json` | What the texts of that list may hold, and how much one discovery reads and shows |

`platforms/windows/` holds the AutoHotkey twins of two shared Lua rules
(`shortcuts/engine/brightness_actions.lua` and the program providers), read
beside their data.

## Tests

```sh
npm run test:action-catalogue-codegen
```

The codegen gate checks the registry, the availability table and each
generated catalogue; both Lua suites and the Windows suite check that a driver
runs every action it offers.

## How to add…

- An action: `npm run new:action`, then its handler in each driver that has it
  and, for a system that cannot, its reason in the 21 locales and in
  `common/settings/data/features/platform_parity.toml`.
- A key an editing action sends in a terminal: a row of
  `common/terminal_chords.toml`.
- A named key of « send a key »: an entry of `common/send_keys.json`.

## Generated outputs

| Driver          | File                                                                                        |
| --------------- | ------------------------------------------------------------------------------------------- |
| macOS and Linux | `packages/features/actions/_generated/common/catalogue_data.lua` (every entry names its OS) |
| macOS           | `macos/_generated/action_catalogue.lua` (filters it, adds aliases)                          |
| Linux           | `linux/_generated/action_catalogue.lua` (filters it, adds slots)                            |
| Windows         | `windows/_generated/action_catalogue.ahk`                                                   |

The two Lua drivers share one catalogue: `packages/features/actions/src/common/engine/actions/catalogue.lua`
keeps the entries that name the driver when its `_generated` file loads, and
`tools/test/test-action-catalogue-shared-projection.cjs` checks that each
driver loads exactly the catalogue the generator's model of it holds.

## Usage

To add an action: declare it in `actions.toml`, order it in `[sg_order]`,
add its `sg_actions.<id>` label to all 21 locales, implement it in every
driver its `platform` claims, then run `npm run codegen:action-catalogue`
(or `npm run gen`). Each driver's suite compares its generated catalogue with
the set of actions it can actually run, in both directions (tests tagged
`(action-catalogue-parity)`), so a declaration without a handler, or a
handler hidden by its declaration, fails the build.

An action that does not claim an OS says why there: `reason_<os>` (`ahk`,
`hs`, `linux`) names a `platform_reason.*` locale key, present in all 21
locales, and `equivalent_<os>` may list the actions that do the same on that
OS. The generator refuses a missing reason, a reason on an OS the row claims
and an equivalent that OS does not offer, then writes the table below.

A parameter kind (`url`, `search_url`, `wrap_pair`, `text`, `key`,
`shortcut`, `app`, `command`, `path`, `apple_shortcut`, `menu_item`) is validated, prompted
for and explained by each driver's gesture module: macOS
`gestures/engine/actions.lua` (`validate_action_parameter`,
`parameter_prompt`, `parameter_error`), Linux `gestures/engine/manager.lua`
(`validate_action_parameter`, `get_action_parameter_prompt`,
`get_action_parameter_error`) and Windows `gestures/engine/config.ahk`
(`GestureValidateActionParameter`, `GestureActionParameterPrompt`). A new kind
is added to all three and to `PARAMETER_KINDS` in the generator in one change;
the `wrap_pair` rule is pinned by
`packages/features/actions/tests/common/unit/parameters/wrap_pair_vectors.json`, and the
`text`, `key` and `shortcut` rules (over `send_keys.json`, parsed by
`common/platform/input` and `windows/settings/engine/send_input_parameter.ahk`) by
`packages/features/actions/tests/common/unit/parameters/send_input_vectors.json`.

The shared action picker (`common/ui/action_picker/`) edits the `text`, `key`
and `shortcut` kinds itself: a text field, a key capture and a shortcut
capture that validate with the same corpus rules, then post the value with the
pick, which the driver still validates before it stores it. Each host sends
the page `send_keys.json` and the prompts and refusals above; the other kinds
keep the driver's own prompt. `tools/test/test-action-picker-parameter-editor.cjs`
replays the corpus against the page.

## Menu commands

`menu_command` runs one row of the tray menu, named by its `menu_item`
reference in `common/menu/_generated/menu_manifest.json`, the single source of the
rows: `<menu_key>/<row>` (the row id, or the config path of a feature row),
plus `:on`, `:off` or `:toggle` for a check, toggle or feature row and
`=<value>` for a choice. A submenu, a list or a picker row is refused; one
entry of a list is not (below).
`common/menu/engine/item_ref.lua` owns the grammar and its checks
against the manifest, pinned by
`common/tests/corpus/menu/menu_item_ref_vectors.json` (both Lua suites and
`windows/menu/engine/item_ref.ahk` replay it).

- The reference is checked against the shipped manifest where the binding is
  loaded: a row the manifest no longer holds, a switch without its mode or a
  choice without one of its values is refused with a `menu_command.error.*`
  text.
- It runs through the row the tray built, never a copy of its logic: the
  shared renderer tags each row it builds with its reference; macOS
  (`menu/ui/init.lua` `published_tree`) and Linux (`menu/ui/command.lua`)
  call the published row's own action behind the click gate, and Windows
  finds the row by its reload-replay identity and runs it through
  `MenuCommandRun`. `:on` and `:off` read the row's tick and run nothing when
  it already shows that state.
- A row drawn once per entry takes `@<entry>` after the row, then its mode:
  `hotstring_category_menu/hotstring_category_sections@rolls/hc:off`. The entry
  is the stable key the row's provider marked it with, the keys of the rows
  above it first (`common/menu/engine/rows/row_entries.lua` and `row_entries.ahk`);
  a list names its own entries, which have no row in the manifest. Marked
  today: hotstring languages, categories, sections and files, word delimiters,
  wrap symbols and their groups, and prompt profiles. Mark another list where
  its rows have an id that survives a restart and a translation.
- A grayed row refuses with the reason its tray shows; a row this platform
  hides, a row not drawn now (a state-gated row), an entry that is gone and a
  repeated row named without its entry refuse with a `menu_command.refused.*`
  reason.
- Never bindable: a letter picker (it only opens a list that writes the letter
  of one accent key, a setting made once), native content (a picture or a
  progress bar, with nothing to run) and the two hundred pairs of key
  combinations, whose one command clears a pair the user has just set.
- The binding editors list the rows of the published tray by their menu path,
  in tray order, then ask a switch's mode.

## Picker sections

After the catalogue, the shared action picker lists two sections of presets
(`packages/features/actions/src/common/engine/actions/picker_sections.lua`, and its AutoHotkey
twin in `packages/features/shortcuts/src/windows/ui/action_picker_webview.ahk`). A preset confirms
its action with its value through the ordinary confirm, so each host validates
and stores it like a value the page's own editor collected.

- « Workflows »: every workflow of `workflows.json` by name, binding
  `run_workflow` with its id, then « New workflow… », which opens the workflow
  editor; the first workflow a save there adds is bound to the target the
  picker was opened for (the editor host's `watch_creation`).
- « Tray menu »: the published tray as a tree, its submenus as headings, each
  row binding `menu_command` with its reference; a switch row lists its three
  modes, a choice its values, and a grayed row stays listed, grayed, with its
  reason. A repeated row whose entry has no stable key is left out.

A section is listed only when the picker offers its action enabled.

## User commands, paths and Apple shortcuts

`run_command`, `open_path` and `run_apple_shortcut` carry the `command`,
`path` and `apple_shortcut` kinds, decoded by
`packages/features/actions/src/common/engine/actions/user_action_parameter.lua` and pinned by
`packages/features/actions/tests/common/unit/parameters/user_action_vectors.json`. They run in
`gestures/engine/user_actions.lua` on macOS and Linux and in
`gestures/engine/apple_shortcut_action.lua` on macOS. On Windows the first two
run in `packages/features/actions/src/windows/engine/user_actions.ahk`, which owns the Windows path spelling
(`windows_path_vectors` of the same corpus); `run_apple_shortcut` declares `hs`.

- `run_command` runs `/bin/sh -c <command>`, never a login or interactive
  shell: no profile (`/etc/profile`, `~/.profile`, `~/.zprofile`, `~/.zshrc`,
  `~/.bashrc`) is read, so the driver's own environment applies and a
  user's aliases cannot change what runs. Name each program by its absolute
  path (maintainer decision of 2026-12-20).
  Hidden, it is stopped after `[gestures] run_command_timeout_ms` or once
  its output passes `[limits] user_action_output_bytes`; a non-zero exit is
  logged with its code and notified with the first stderr line; its stdout
  (without the trailing line break) can be typed, up to the `send_text`
  limit of `send_keys.json`, or copied. In a terminal window (macOS
  Terminal, Linux `$TERMINAL` when it names a known terminal, else
  `x-terminal-emulator` and the other terminals of `TERMINALS`) it is the
  user's own window and is not bounded. Windows runs `cmd.exe /d /s /c` with
  the same bounds, or `/k` in a new console; the lines of a script run in turn,
  joined by `&`, so a block spread over several lines is written on one.
- `open_path` opens with `open` (macOS), `xdg-open`, else `gio open`
  (Linux), or `ShellExecute` (Windows), and refuses a path that no longer exists with a notice naming it.
- `run_apple_shortcut` stores a shortcut's identifier and name. Each run
  lists the library (`shortcuts list --show-identifiers`) and refuses a
  shortcut that was deleted or renamed by name, then
  `shortcuts/adapters/apple_shortcuts.lua` revalidates the identifier once more and
  invokes `shortcuts run <identifier>`, bounded by
  `[gestures] apple_shortcut_run_timeout_ms`. The selection reaches it as a
  plain-text file (`--input-path`), its text output is read back from
  `--output-path`.

### Security notes

- A `run_command` binding runs anything its text says, with the user's
  rights, as soon as its gesture, key or menu fires: it is exactly as
  trusted as `config.toml`. Ergoptia never writes one on its own; a config
  file from someone else must be read before it is used.
- The command text is user configuration and may hold secrets: it never
  reaches the log, the native task log (macOS `run_private`, payload-free) or
  an AppleScript source (Terminal receives it as an `osascript` argument of a
  fixed run handler). Log lines name the action and its exit code only; the
  first stderr line is shown in the user's own notification, never logged.
  The diagnostics redaction (`common/diagnostics/data/redaction.json`)
  therefore never needs to see it. Like any process argument, the command is
  visible to the user's other processes (`ps`) while it runs.
- Paths and shortcut names are not logged either: the notices that name
  them are the user's own.
- The selection a shortcut receives and the text it returns cross the disk
  only as `os.tmpname` files (mode 0600) that are removed after the run.
- Canceling a shortcut (its deadline, or pausing the action parent) stops
  the `shortcuts` tool. Shortcuts runs a shortcut in its own service, which
  may still finish the actions already handed to it: the tool's exit is the
  only receipt the command line gives.

## Availability on each OS

The generated table [\_generated/availability.md](_generated/availability.md) lists every action on
each system, the requirements its picker checks, and the reason and the equivalent actions where a
system has none.

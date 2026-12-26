<!-- apps/ergoptia/docs/design/game-chat-mode.md -->

# Game mode and chat mode

Status: chosen by the maintainer on 2026-12-07 (per-game chat key), built on the
three drivers; field checks open in the TODO-tests files. Answers the tester
request of 2026-11-26 « Games with an in-game chat »: switching Ergopti off and
on (AltGr+Enter) to chat was not fluid.

## Behavior

An application listed in `layout.game_keys_apps` (the « Touches de jeu »
per-application row, which already made it a game) runs in two modes:

- **Game mode** (on focus): the keyboard is plain QWERTY at its physical places.
  Ergopti's remapping, emulation, hotstrings, magic and repeat keys, dictionary
  and AI capture are off for that window; tap-holds are skipped in games in both
  modes. Where the system layout is not QWERTY, the game window is switched to a
  QWERTY layout of the user's own list (restored afterwards); without one the
  keys keep their physical scan codes and the menu grays
  `platform_reason.game_chat_no_qwerty_layout`.
- **Chat mode**: pressing one of the game's chat keys (passed through, so the
  game opens its chat) hands the keyboard to Ergopti: its layout or emulation
  and its hotstrings type the message. Enter (sent) or Escape (canceled),
  both passed through, give game mode back; Shift+Enter stays in the chat (a new
  line). A focus change always returns to game mode.

A small indicator (`menu.layout.game_chat_indicator`) shows while chat mode is
on, on a surface of its own that never takes the focus: the driver's banner on
macOS (centered on the screen), a notice banner centered at the top of the game's
monitor on Windows, in the shared tooltip look and beside the hotstring preview
and the AI tooltip, and a transient desktop notification on Linux, where the
daemon owns no other surface it could hold for a whole chat. A pause takes the
Windows banner down until the resume. Shift+Enter reads the modifiers from the
key events themselves: macOS from each event's flags, Linux from the evdev
stream, Windows from the down and up events its key observer saw, forgotten on
a focus change, a session lock (Win+L) and a pause or resume, whose releases
the observer never sees. AltGr (the right Option key on macOS) + `layout.game_chat_resync_key`
(default the key left of 1, `Backquote`) forces game mode back when Ergopti
lost the chat state (the game closed its chat by itself, a click).

## Settings

One source, the features manifest:

| Key                             | Type                       | Default       |
| ------------------------------- | -------------------------- | ------------- |
| `layout.game_chat_default_keys` | array of codes             | `["Enter"]`   |
| `layout.game_chat_keys`         | map game identity -> codes | `{}`          |
| `layout.game_chat_resync_key`   | code                       | `"Backquote"` |
| `hotstrings.disabled_apps`      | array of identities        | `[]`          |

A code is a W3C `KeyboardEvent.code` of
`packages/layout/layouts/src/common/data/keycodes/physical_keys.json`, named after its QWERTY
place (`KeyT`, `Slash`), from the vocabulary of the `chat` section of
`packages/layout/layouts/src/common/data/game_keys.json` (letters, digits, QWERTY signs, Enter,
NumpadEnter, Tab, Space, F1 to F12; never Escape, which always cancels). The
prompt accepts the labels a person reads (`Enter, T, /`). The game list stays
`layout.game_keys_apps`: its chat keys are a sibling map, so the released
`physical`/`letters` values keep their meaning and no migration exists.

`hotstrings.disabled_apps` is the per-application hotstring switch of
TODO.md; game mode uses the same gate without listing the game. Its sibling
`hotstrings.personal_only_apps` keeps the user's own hotstrings and silences the
packs (`_shared/hotstrings/engine/catalogue/app_scope.lua`).

Game mode also answers the open « letters over the installed Ergopti layout »
item for games: a listed game gets QWERTY in game mode whatever the system
layout, so no per-game « letters » switch is built; the row stays grayed with
`platform_reason.game_keys_letters_needs_base_layout` for other applications.

## Shared logic

`packages/layout/layouts/src/common/engine/emulation/game_chat.lua` (macOS, Linux) and its twin
`packages/layout/layouts/src/windows/engine/keylayout/game_chat.ahk` replay
`_shared/tests/corpus/layouts/game_chat_vectors.json`: prompt parsing and
formatting, settings resolution, a game's keys, the state machine and the gates.

The machine takes `focus(app, game, keys)`, `key(code, down, mods)` and
`resync()`. Each key event returns the mode that governs it: the key that
changes the mode belongs to the mode it was pressed in (the chat key reaches the
game as QWERTY, the Enter that sends is typed by Ergopti so a hotstring ending
on Enter still expands), and its release and auto-repeats follow its press. A
chat key with Ctrl, Alt or the Windows/Command key changes nothing. The gates
are `ergopti_on(state)`, `hotstrings_on(state, disabled_apps, platform, app)`
and `wants_qwerty(state)`.

The codegen `tools/codegen/actions/codegen-game-keys.cjs` projects the vocabulary, the
send and cancel keys and the states to `game_keys_data.lua` and
`windows/_generated/game_keys_names.ahk` (with the AutoHotkey scan codes),
refusing a code absent from the physical-key registry.

## Per OS

The drivers observe keys without consuming them, keep tap-holds skipped in
games, and own the window layout switch in one place each (the switch to the
installed Ergopti layout of `game_keys.lua`'s `switch_to_installed` route only
applies in chat mode). Details live in each driver's module header; the
platform-specific limits are grayed rows with their `platform_reason.*` text.

- Windows: a non-consuming observer of the physical keys, the emulation and
  hotstring gates, the per-window QWERTY KLID switch.
- Linux: the evdev hook feeds the machine, game mode forwards the keys raw,
  the session XKB layout switches to a QWERTY one of the user's list.
- macOS: the event tap feeds the machine, the Hammerspoon emulation stands
  aside, a QWERTY input source is selected, and the Karabiner tap-hold
  manipulators carry `frontmost_application_unless` with the listed games,
  regenerated when the list changes.

## Phase 2: chat detection on screen

The chat key stays the instant trigger (a look comes too late for the first
keystrokes); seeing the game's open chat box only corrects a state the keys
lost: the chat opened with the mouse, or closed by the game itself.

- **Reference** (`layout.game_chat_vision`, game identity to
  `{ image, x, y, width, height, threshold?, detector? }`): the user opens the
  game's chat and draws a rectangle around its input box from the game's menu
  row; the PNG goes to the configuration folder's `game_chat/`, the region is
  stored as fractions of the game window so a moved or resized window keeps it.
  A region drawn past the window is refused.
- **Looks**: while that game is in front and in game or chat mode, every
  `layout.game_chat_vision_interval_ms` (default 200 ms) the driver captures
  only the reference's region of the game window, enlarged by a quarter of its
  size and clamped to the window, through the screen vision service of
  [screen-vision.md](screen-vision.md), and runs its deterministic template
  match. No AI by default: `detector` names the method, an unknown one is
  refused with `detector_unavailable`, which leaves the extension point.
- **No flicker**: `game_chat_vision_confirmations` looks in a row must agree,
  and for `game_chat_vision_grace_ms` after the keys changed the mode the
  screen is not trusted (the game draws or erases its chat box late).
- **Bounded cost**: a look slower than `game_chat_vision_budget_ms` doubles
  the wait up to `game_chat_vision_max_interval_ms`, cheap looks halve it back
  to the chosen interval, and a region above `game_chat_vision_max_region_px`
  is refused. All five live in `[screen_vision]` of the timings registry.
- **Refusals stop the looks for that game** and show in its menu with the
  service's reason: an exclusive-fullscreen game on Windows
  (`platform_reason.game_chat_vision_fullscreen`), the macOS Screen Recording
  permission, a native Wayland window. The chat key keeps working alone.

Policy: `packages/layout/layouts/src/common/engine/emulation/game_chat_vision.lua` and its twin
`packages/layout/layouts/src/windows/engine/keylayout/game_chat_vision.ahk`, pinned by
`_shared/tests/corpus/layouts/game_chat_vision_vectors.json`; the screen's
verdict enters the state machine as `GameChat.vision(visible)`.

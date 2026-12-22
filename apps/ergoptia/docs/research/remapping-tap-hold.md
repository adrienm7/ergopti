<!-- apps/ergoptia/docs/research/remapping-tap-hold.md -->

# Remapping, tap-hold and layers: competitor research

## 1. Scope and method

This note compares the tap-hold, layer and related "smart key" features of
keyboard firmware and OS-level remappers that Ergoptia competes with or learns
from. The firmware covered is QMK (with Achordion) and ZMK (with Urob's
"timeless" home-row-mod settings). The OS remappers covered are Kanata,
KMonad, keyd, xremap, Karabiner-Elements, PowerToys Keyboard Manager,
Hammerspoon recipes and AutoHotkey tap-hold scripts (TapHoldManager).
Ergoptia's own engines are AutoHotkey v2 on Windows, Hammerspoon on macOS and
evdev/LuaJIT on Linux. The questions are how each tool decides between tap and
hold, what defaults it ships with, and which edge cases users report. Sources
are official documentation, documentation source files in each project's
repository, source code where documentation was silent (Karabiner parameter
defaults, xremap timeouts), changelogs, issue trackers and well-known
community write-ups.

Conventions:

- Every factual statement carries a reference key such as `[R1]`. Each key
  resolves to a URL in section 6, and all sources were accessed on 2026-12-21.
- "Unknown" means the claim was not verified in a primary source during this
  pass.
- "Inferred" marks a result derived from documented semantics rather than
  stated outright. Those cells should be confirmed against the tool before
  they become test oracles.
- All summaries are paraphrased. Short identifiers such as option names are
  quoted verbatim.

## 2. Feature matrices

Legend: Yes = built in and documented; Partial = possible with limits,
user code or a third-party add-on; No = not available; Unknown = not verified.

### 2.1 Tap-hold core

| Feature                                              | QMK                                                         | ZMK                                      | Kanata                                                        | KMonad                            | keyd                                                  | xremap                                                     | Karabiner-Elements                                | PowerToys KM                          | Hammerspoon                                    | AHK (TapHoldManager)            |
| ---------------------------------------------------- | ----------------------------------------------------------- | ---------------------------------------- | ------------------------------------------------------------- | --------------------------------- | ----------------------------------------------------- | ---------------------------------------------------------- | ------------------------------------------------- | ------------------------------------- | ---------------------------------------------- | ------------------------------- |
| Tap-hold (dual-role) key                             | Yes `MT`/`LT` [R1]                                          | Yes `&mt`/`&lt`/custom hold-tap [R9]     | Yes `tap-hold` family [R19]                                   | Yes `tap-hold`, `tap-next*` [R26] | Yes `overload*`, `timeout` [R28]                      | Yes multi-purpose key [R32]                                | Yes `to_if_alone` + `to_if_held_down` [R34][R35]  | Partial: tap-alone only (0.102) [R42] | Partial: user code on `hs.eventtap` [R51][R59] | Partial: library [R43]          |
| Several decision flavours                            | Yes: default, permissive hold, hold on other key press [R1] | Yes: 4 flavours [R9]                     | Yes: >10 variants [R19]                                       | Yes: 7 variants [R26]             | Yes: overload, overloadt, overloadt2, overloadi [R28] | Partial: tap-preferred/hold-preferred via thresholds [R32] | Partial: assembled from primitives [R40]          | No [R41][R42]                         | Partial (user code)                            | Partial: timing only [R43]      |
| Per-key timing                                       | Yes `get_tapping_term()` [R1]                               | Yes per behavior instance [R9]           | Yes per action [R19]                                          | Yes per button [R26]              | Yes per binding (timeouts are arguments) [R28]        | Yes per key [R32]                                          | Yes per manipulator parameters [R35]              | Unknown                               | Partial (user code)                            | Yes per key in `Add()` [R43]    |
| Quick-tap (tap, then re-press held = repeat tap)     | Yes `QUICK_TAP_TERM`, default = `TAPPING_TERM` [R1]         | Yes `quick-tap-ms`, off by default [R10] | Yes `$tap-repress-timeout` (1st param) [R19]                  | Partial `:timeout-button` [R26]   | Unknown                                               | Unknown                                                    | Unknown                                           | No                                    | Partial                                        | Partial (multi-tap count) [R43] |
| Require-prior-idle / typing-streak tap               | Yes Flow Tap (`FLOW_TAP_TERM`) [R1]                         | Yes `require-prior-idle-ms` [R9]         | Yes `tap-hold-require-prior-idle` + per action [R19]          | Unknown                           | Yes `overloadi`, `lettermod` [R28]                    | Unknown                                                    | No (needs variables) [R40]                        | No                                    | Partial                                        | No                              |
| Positional / opposite-hand hold                      | Yes Chordal Hold [R1]                                       | Yes `hold-trigger-key-positions` [R9]    | Yes `tap-hold-opposite-hand` + `defhands`, key lists [R19]    | No                                | No                                                    | No                                                         | No                                                | No                                    | Partial                                        | No                              |
| Retro-tap (long lone hold still taps)                | Yes `RETRO_TAPPING` [R1]                                    | Yes `retro-tap` [R9]                     | Partial: `tap-hold-opposite-hand (timeout tap)` default [R19] | Unknown                           | Yes by default (`overload_tap_timeout` 0) [R28]       | Yes until `tap_timeout_millis` (1000) [R32][R33]           | Yes until `to_if_alone_timeout` (1000) [R34][R36] | n/a                                   | Partial                                        | Unknown                         |
| Hold-while-undecided (speculative mod for mod-click) | Yes Speculative Hold [R1]                                   | Yes `hold-while-undecided` [R9]          | Unknown                                                       | No                                | Inferred yes: layer active on press [R28]             | No [R32]                                                   | Yes: `to` fires on key down unless `lazy` [R34]   | Yes: key keeps normal function [R42]  | Partial                                        | Unknown                         |

### 2.2 Other smart-key features

| Feature                | QMK                                   | ZMK                                      | Kanata                                                          | KMonad                                      | keyd                                                      | xremap                                         | Karabiner                                | PowerToys KM                          | Hammerspoon     | AHK                                 |
| ---------------------- | ------------------------------------- | ---------------------------------------- | --------------------------------------------------------------- | ------------------------------------------- | --------------------------------------------------------- | ---------------------------------------------- | ---------------------------------------- | ------------------------------------- | --------------- | ----------------------------------- |
| Combos / chords        | Yes, `COMBO_TERM` 50 ms [R3]          | Yes, `timeout-ms` 50 [R11]               | Yes `defchordsv2` (+ v1) [R19]                                  | Unknown                                     | Yes, `chord_timeout` 50 [R28]                             | Partial: key sequences [R31]                   | Yes `simultaneous`, 50 ms [R36]          | Partial: "chord" = mod + 2 keys [R41] | Partial         | Partial                             |
| Momentary layer        | Yes `MO`/`LT` [R1]                    | Yes `&mo`/`&lt` [R9]                     | Yes `layer-while-held` [R19]                                    | Yes `layer-toggle` (momentary) [R26]        | Yes `layer()` [R28]                                       | Partial: modes / virtual modifiers [R31]       | Partial: variables [R40]                 | No                                    | Partial         | Partial                             |
| Toggle layer           | Yes                                   | Yes                                      | Yes `layer-switch` [R19]                                        | Yes `layer-switch` [R26]                    | Yes `toggle()`, `swap()` [R28]                            | Partial `set_mode` [R31]                       | Partial                                  | No                                    | Partial         | Partial                             |
| One-shot layer         | Yes [R7]                              | Yes sticky layer [R12]                   | Yes `one-shot` [R19]                                            | Partial (`around-next`) [R26]               | Yes `oneshot()` [R28]                                     | Unknown                                        | Partial                                  | No                                    | Partial         | Partial                             |
| One-shot / sticky mods | Yes, `ONESHOT_TIMEOUT` e.g. 5000 [R7] | Yes `&sk`, `release-after-ms` 1000 [R12] | Yes, 4 variants [R19]                                           | Yes `sticky-key` [R26]                      | Yes `oneshot(mod)` [R28]                                  | Unknown                                        | Partial (macOS Sticky Keys how-to) [R60] | No                                    | Partial         | Partial                             |
| Caps word              | Yes, idle timeout 5000 ms [R4]        | Yes `&caps_word` [R13]                   | Yes `caps-word` (+custom, toggle) [R19]                         | No                                          | No                                                        | No                                             | No                                       | No                                    | Partial         | Partial                             |
| Repeat key             | Yes `QK_REP` + Alt Repeat [R5]        | Yes `&key_repeat` [R14]                  | Yes `rpt`, `rpt-any` [R19]                                      | Unknown                                     | Yes `repeat()` [R28]                                      | No                                             | No                                       | No                                    | Partial         | Partial                             |
| Leader / sequences     | Yes, `LEADER_TIMEOUT` 300 ms [R6]     | Partial: community module [R17]          | Yes sequences, timeout 1000 ms [R19]                            | Partial: multi-tap, compose sequences [R26] | Partial: macros [R28]                                     | Yes key sequences with timeout [R31]           | Partial                                  | Partial: chord shortcut [R41]         | Partial         | Yes (hotstrings)                    |
| Macros                 | Yes                                   | Yes                                      | Yes `macro`, dynamic macros [R19]                               | Yes `tap-macro` [R26]                       | Yes `macro()`, `macro2()` [R28]                           | Yes [R31]                                      | Yes                                      | Yes text output [R41]                 | Yes             | Yes                                 |
| App-specific rules     | No (firmware)                         | No (firmware)                            | Partial: external via TCP server [R20]                          | No                                          | Partial: `keyd-application-mapper` (X, sway, GNOME) [R29] | Yes; GNOME/KDE Wayland need integrations [R31] | Yes (conditions)                         | Yes, process name [R41]               | Yes (user code) | Yes (`#HotIf`, window filter) [R43] |
| Per-device rules       | n/a                                   | n/a                                      | Yes `linux-dev*`, `macos-dev-names-*`, Interception HWIDs [R19] | Unknown                                     | Yes `[ids]` [R29]                                         | Yes [R31]                                      | Yes                                      | No (no device API) [R41]              | Partial         | Partial: via Interception [R43]     |

### 2.3 Platform, packaging, licence

| Item                 | QMK                                                 | ZMK                                    | Kanata                                                | KMonad                 | keyd                                | xremap                   | Karabiner                            | PowerToys KM       | Hammerspoon          | AHK                                     |
| -------------------- | --------------------------------------------------- | -------------------------------------- | ----------------------------------------------------- | ---------------------- | ----------------------------------- | ------------------------ | ------------------------------------ | ------------------ | -------------------- | --------------------------------------- |
| Windows              | Firmware (OS-agnostic)                              | Firmware                               | Yes: LLHOOK/SendInput (winIOv2) or Interception [R22] | Yes [R27]              | No                                  | No                       | No                                   | Yes                | No                   | Yes                                     |
| macOS                | Firmware                                            | Firmware                               | Yes: Karabiner DriverKit driver [R22]                 | Yes [R27]              | No                                  | No                       | Yes                                  | No [R41]           | Yes                  | No                                      |
| Linux X11            | Firmware                                            | Firmware                               | Yes (evdev/uinput) [R20]                              | Yes [R27]              | Yes [R29]                           | Yes [R31]                | No                                   | No                 | No                   | No                                      |
| Linux Wayland        | Firmware                                            | Firmware                               | Yes; Unicode may break, `wtype` suggested [R19]       | Unknown                | Yes, below the display server [R28] | Yes (evdev/uinput) [R31] | n/a                                  | n/a                | n/a                  | n/a                                     |
| Firmware vs software | Firmware                                            | Firmware                               | Software                                              | Software               | Software (daemon)                   | Software                 | Software (HID driver + app)          | Software (hook)    | Software (event tap) | Software (hook)                         |
| Config format        | C + `keyboard.json` [R1]                            | Devicetree `.keymap` [R9]              | Lisp-like `.kbd` [R19]                                | Lisp-like `.kbd` [R26] | INI-like [R28]                      | YAML/JSON [R31]          | JSON (+ generators) [R38]            | GUI / JSON         | Lua                  | AHK script                              |
| GUI                  | Partial: third-party configurators (Unknown detail) | Partial: ZMK Studio, alpha [R16]       | Partial: tray and third-party tools [R20]             | No                     | No                                  | No                       | Yes                                  | Yes [R41]          | No (console)         | No                                      |
| Live reload          | No (reflash)                                        | Partial: Studio edits at runtime [R16] | Yes `lrld`; device settings excluded [R19]            | Unknown                | Yes `keyd reload`, `bind` [R28]     | Unknown                  | Yes, watches `karabiner.json` [R38]  | Yes, on Save [R41] | Yes (`hs.reload`)    | Yes (`Reload`)                          |
| Licence              | GPL-2.0 [R61]                                       | MIT [R62]                              | LGPL-3.0 [R20]                                        | MIT [R63]              | MIT [R64]                           | MIT [R65]                | Public domain (Unlicense text) [R66] | MIT [R67]          | MIT [R68]            | GPL-2.0 [R69]; TapHoldManager MIT [R43] |

## 3. Decision algorithms and timing defaults

### 3.1 Shared vocabulary

- **Tap-hold key (TH)**: the dual-role key. **B**: an ordinary key.
- **Term**: the tool's tapping term or hold timeout.
- **Nested (ABBA)**: TH down, B down, B up, TH up.
- **Roll (ABAB)**: TH down, B down, TH up, B up.
- **Distinct (AABB)**: TH tapped and released before B is pressed.
- QMK documents these three shapes with millisecond timelines using
  `LSFT_T(KC_A)`, `KC_B` and a 200 ms term [R1][R2]. The canonical table in
  §3.4 reuses the same timestamps so results line up with that reference.

### 3.2 Per-tool algorithms

#### QMK

- `TAPPING_TERM` defaults to 200 ms and can be set per key with
  `TAPPING_TERM_PER_KEY` and `get_tapping_term()` [R1].
- **Default mode** decides hold only once the term elapses while TH is still
  down. Other key presses do not influence the decision. Events are buffered
  until the decision, so this mode gives the most latency [R2].
- **`PERMISSIVE_HOLD`** additionally resolves hold as soon as another key is
  pressed _and released_ inside TH. A roll, where TH is released before B,
  still resolves tap [R2].
- **`HOLD_ON_OTHER_KEY_PRESS`** resolves hold on any other key press while TH
  is down. When both options are set, it wins because it decides earlier [R1].
- **`QUICK_TAP_TERM`** defaults to `TAPPING_TERM`, which is also its maximum.
  It is measured from TH _release_ to the next TH _press_. Inside it, a
  re-press holds the _tap_ keycode so OS auto-repeat works. A value of 0
  disables that, so the re-press can become a hold. It also affects `TT`
  layers and One Shot Tap Toggle [R2].
- **`RETRO_TAPPING`**: holding TH past the term and releasing it with no
  other key sends the tap keycode. `DUMMY_MOD_NEUTRALIZER_KEYCODE` and
  `MODS_TO_NEUTRALIZE` (default left Alt and left GUI) suppress "flashing
  mods", where a lone mod tap opens a menu [R2].
- **Chordal Hold** is meant to be combined with permissive hold or
  hold-on-other-key-press.
  - If the next key is on the _same hand_ and is pressed before the term, TH
    settles as tap. Opposite-hand chords fall through to the configured mode.
  - It has no effect after the term.
  - Combos are exempt, and several same-hand mod-taps can still chord (for
    example Ctrl+Shift+V).
  - Handedness comes from `chordal_hold_layout`, the `"hand"` field in
    `keyboard.json`, or a callback. Keys marked `'*'` are exempt [R1].
- **Flow Tap** (`FLOW_TAP_TERM`, 150 ms suggested, no default) resolves TH
  as tap when it is pressed within the term of the previous key. By default
  both keys must be alphas, `,` `.` `;` `/` or space. It is suspended while
  another TH is undecided, so chording still works [R1].
- **Speculative Hold** (`SPECULATIVE_HOLD`) sends the modifier on key-down
  before the decision and cancels it just before the tap keycode if TH
  settles as tap. It defaults to Shift, Ctrl and Shift+Ctrl mod-taps.
  - Its stated purpose is Shift+Click lag.
  - It warns about flashing mods.
  - Mitigations: `SPECULATIVE_HOLD_ONE_KEY`, `SPECULATIVE_HOLD_FLOW_TERM`
    and Flow Tap [R2].
- **Recommended home-row-mod start**: `TAPPING_TERM 250`, `PERMISSIVE_HOLD`,
  `CHORDAL_HOLD`, and optionally `FLOW_TAP_TERM 150` [R2].
- **Achordion** (the userspace predecessor) settles TH as hold only for an
  opposite-hand chord. It had a 1000 ms per-key timeout, eager Shift/Ctrl
  mods and optional streak detection. Its author says it has been superseded
  by Chordal Hold, merged into QMK on 2025-02-27 [R8].

#### ZMK

- Hold-tap properties and defaults [R10]:
  - `flavor` defaults to `"hold-preferred"`.
  - `quick-tap-ms` is -1 (disabled).
  - `require-prior-idle-ms` is -1 (disabled).
  - `retro-tap`, `hold-while-undecided`, `hold-while-undecided-linger` and
    `hold-trigger-on-release` are false.
- `&mt` uses hold-preferred with a 200 ms `tapping-term-ms`. `&lt` uses
  tap-preferred with 200 ms [R9].
- Flavours [R9]:
  - `hold-preferred`: hold when the term expires _or_ another key is pressed
    (QMK `HOLD_ON_OTHER_KEY_PRESS`).
  - `balanced`: hold when the term expires or another key is pressed _and
    released_ during TH (QMK `PERMISSIVE_HOLD`).
  - `tap-preferred`: hold only when the term expires (QMK default).
  - `tap-unless-interrupted`: hold _only_ if another key is pressed before
    the term. Otherwise it taps, even when held long. ZMK notes that this
    inverts the term logic.
  - In every flavour, releasing TH before a hold decision produces the tap.
- `quick-tap-ms` is measured press-to-press, unlike QMK's release-to-press.
  ZMK suggests a larger value than you would use in QMK for that reason [R9].
- `require-prior-idle-ms` forces a tap when TH is pressed within that window
  of a prior non-modifier key press [R9].
- `hold-trigger-key-positions`:
  - When the first key pressed before the term is _not_ listed, TH taps.
  - It changes nothing once the term has expired.
  - With `hold-trigger-on-release`, the check runs on that key's release, so
    same-hand mods can be combined [R9].
- `hold-while-undecided` presses the hold behaviour immediately and releases
  it before a tap. Combos on the same position delay it until their timeouts
  expire [R9].
- **Urob's "timeless" home-row mods** [R18]:
  - Settings: `balanced`, 280 ms term, `quick-tap-ms` 175,
    `require-prior-idle-ms` 150, opposite-hand `hold-trigger-key-positions`
    (plus thumbs), `hold-trigger-on-release`.
  - Rationale: a long term removes the need for timing precision, while
    prior-idle removes typing delay.
  - The ZMK hold-tap page lists the same recipe, but its prose says 125 ms
    where the example code says 150 ms [R9].

#### Kanata

- Syntax: `(tap-hold $tap-repress-timeout $hold-timeout $tap $hold)`.
  Releasing before `$hold-timeout` taps. Holding past it activates hold.
  The basic variant ignores other keys [R19].
- **Tap repress timeout.** For press, 50 ms, release, 50 ms, press, held
  300 ms with `$hold-timeout` 200 [R19]:
  - Values 0–99 output `a`, then `lctl` (hold).
  - Values ≥100 output `a`, then `a` held.
  - The window therefore appears to be measured from the first press, like
    ZMK. This is inferred from the example.
- Variants [R19]:
  - `tap-hold-press`: early hold on another key press.
  - `tap-hold-release`: early hold on another key press and release.
  - `-press-timeout` / `-release-timeout`: a separate `$timeout-action` when
    the timeout fires. `release-timeout` also takes optional
    `reset-timeout-on-press`.
  - `tap-hold-release-keys`: release behaviour plus an early tap when a
    listed key is pressed.
  - `tap-hold-release-tap-keys-release`: adds a second list that taps on
    press then release.
  - `tap-hold-except-keys`: always taps if a listed key is pressed. Nothing
    is output until TH is released or another key is pressed.
  - `tap-hold-tap-keys`: early tap on listed keys, never an early hold. Full
    timeout, aimed at home-row mods.
  - `tap-hold-keys`: named lists `tap-on-press`, `tap-on-press-release`,
    `hold-on-press`. Any other key gives permissive-hold behaviour.
  - `tap-hold-order`: no timeout. Release order decides, after a
    `$buffer-ms` tap-only grace window.
- **`tap-hold-opposite-hand`** (needs `defhands`) [R19]:
  - Options and defaults: `(timeout tap)`, `(same-hand tap)`,
    `(neutral ignore)`, `(unknown-hand ignore)`, `(tap-repress-timeout 0)`.
  - Holding it alone past the timeout therefore _taps_ by default.
  - `tap-hold-opposite-hand-release` waits for the opposite-hand key's
    release.
- **Prior idle**: `tap-hold-require-prior-idle` in `defcfg` defaults to 0
  (off). It has a per-action override `(require-prior-idle ms)`, is checked
  before any other tap-hold logic, and is described as equivalent to ZMK's
  option [R19].
- **Concurrency**: with `concurrent-tap-hold` off (default), a following
  tap-hold's timeout starts only after the previous one expires. Chords v2
  require it on [R19].
- **Other timing**:
  - `rapid-event-delay` (default 5 ms) pauses processing after tap releases,
    one-shot releases and chord activations, for environments that mishandle
    rapid events.
  - `chords-v2-min-idle` defaults to 5 ms.
  - `sequence-timeout` defaults to 1000 ms [R19].
- **Linux caveat**: tap-hold can make an earlier, still-held key auto-repeat.
  The documented workaround is wrapping it in `(multi f24 (tap-hold ...))`
  [R19][R23].

#### KMonad

Semantics from the official tutorial's examples (P = press, R = release,
T = tap, numbers are ms) [R26]:

- `tap-next`: no timeout. The next press decides hold. If TH is released
  first, it taps.
- `tap-hold 200`: pauses processing. Releasing within the timeout taps,
  holding past it holds. `Pesc Ta 100 Resc` gives `xa`, and `Pesc Ta 300`
  gives `A`.
- `tap-hold-next`: tap-next plus a timeout to hold. `:timeout-button` can
  select a different action on timeout.
- `tap-next-release`: hold only if a key pressed _after_ TH is also released
  while TH is down. `Pesc Pa Resc Ra` gives `xa`, and `Pesc Ta Resc` gives
  `A`.
- `tap-next-press`: hold if any key is pressed before TH is released.
- `tap-hold-next-release` and `tap-hold-next-press` add a timeout. The author
  considers `tap-hold-next-release` the most comfortable.
- KMonad emits taps with zero duration. It suggests `around` and `pause`
  when an application drops them [R26].

#### keyd

- `overload(layer, action)`: the layer is active while held, and the action
  fires on tap [R28].
  - Global `overload_tap_timeout` defaults to 0. Only a non-zero value
    disables the tap after a long hold, so a lone long hold still taps by
    default [R28].
  - Inferred from the description: the layer applies to any key pressed
    while held, so rolls and nested presses both resolve hold.
- `overloadt(layer, action, timeout)`: the layer activates only after the
  timeout. Overlapping keys are queued, which adds visible delay [R28].
- `overloadt2` is like `overloadt` but also resolves hold on an intervening
  key _tap_ (permissive) [R28].
- `overloadi(a1, a2, idle)` selects `a1` if the last non-action key was
  struck less than `idle` ms ago [R28].
  - `lettermod(layer, key, idle, hold)` expands to
    `overloadi(key, overloadt2(layer, key, hold), idle)`.
  - Example: `a = overloadi(a, overloadt2(control, a, 200), 150)` [R28].
- `timeout(a1, t, a2)` is an older primitive, and the man page recommends
  the overload family instead [R28].
- Defaults [R28]:
  - `chord_timeout` 50 ms and `chord_hold_timeout` 0.
  - `oneshot_timeout` 0 (none).
  - `macro_timeout` 600 ms and `macro_repeat_timeout` 50 ms.
  - `disable_modifier_guard` 0: keyd injects extra Ctrl presses so that a
    lone modifier tap is not seen, for example Alt opening the Firefox menu.

#### xremap

- Multi-purpose keys start in a tap-preferred phase [R32]:
  - An interrupting press before `held_threshold_millis` emits the tap
    _immediately_, before the interrupting key, with no buffering.
  - Between that threshold and `tap_timeout_millis`, an interrupt emits the
    hold. A lone release still taps.
  - At `tap_timeout_millis`, hold is pressed unconditionally.
- `held_threshold_millis` defaults to 0, so keys are hold-preferred by
  default [R32].
- `tap_timeout_millis` (alias `alone_timeout_millis`) defaults to 1000 ms in
  source [R33]. `free_hold: true` removes the timeout [R33].
- Only presses emitted from `modmap` count as interrupts. Repeats and
  releases do not [R32].

#### Karabiner-Elements

- Parameter defaults from source [R36]:
  - `basic.simultaneous_threshold_milliseconds` 50 (clamped 0–1000).
  - `basic.to_if_alone_timeout_milliseconds` 1000.
  - `basic.to_if_held_down_threshold_milliseconds` 500.
  - `basic.to_delayed_action_delay_milliseconds` 500.
- `to_if_alone` posts its events (down and up together, so no auto-repeat)
  on release, if the key was pressed alone. The timeout, another key, a
  mouse button or the scroll wheel cancels it [R34].
- `to` events fire on key-down, so the "hold" is speculative by design.
  `lazy` delays a modifier until another key uses it [R34].
- `to_if_held_down` fires after its threshold. Events can fire out of
  physical order [R35].
- `to_delayed_action` fires after its delay, with a `to_if_canceled` branch
  when another key comes first [R35][R37].
- Home-row mods need hand-built pairwise `simultaneous` manipulators.
  - One published recipe uses a 400 ms alone timeout, a 110 ms held-down
    threshold, a 90 ms simultaneous threshold and `key_down_order: strict`.
  - Its limitation: two chorded mods cannot be released individually [R40].

#### PowerToys Keyboard Manager, Hammerspoon, AutoHotkey

- **PowerToys** [R41][R42]:
  - Remaps keys, shortcuts and text. Remaps fire on key-down.
  - Has no hold or layer behaviour.
  - PowerToys 0.102 (2026-10-21) added "tap-alone" remaps: a lone tap
    triggers another action, while the key keeps its normal role in
    shortcuts and mouse combinations. No timeout is documented.
- **Hammerspoon** [R59][R51]:
  - `hs.eventtap.new` callbacks can delete an event and post replacements.
    Tap-hold is user code (for example `controlescape.spoon`).
  - No decision algorithm ships.
- **TapHoldManager (AHK)** [R43]:
  - Classifies purely by time: `tapTime` 150 ms, `holdTime` defaults to
    `tapTime`, and `maxTaps` is unlimited.
  - It reports `isHold`, a tap count and press/release state, so
    double-tap-then-hold reports `taps = 2`.
  - Interrupt handling by other keys is not documented (Unknown).

### 3.3 Timing defaults at a glance

| Tool           | Hold term                                | Quick-tap / repress                    | Prior-idle                               | Combo window                   | One-shot timeout                   | Other                                           |
| -------------- | ---------------------------------------- | -------------------------------------- | ---------------------------------------- | ------------------------------ | ---------------------------------- | ----------------------------------------------- |
| QMK            | 200 ms [R1]                              | = term; release→press [R2]             | Flow Tap: no default; 150 suggested [R1] | 50 ms [R3]                     | 5000 ms in doc example [R7]        | Caps Word idle 5000 ms [R4]; Leader 300 ms [R6] |
| ZMK            | 200 ms (`&mt`, `&lt`) [R9]               | disabled; press→press [R9][R10]        | disabled [R10]                           | 50 ms [R11]                    | 1000 ms (`release-after-ms`) [R12] | tap-dance 200 ms [R15]                          |
| Kanata         | none; set per action [R19]               | per action, inferred press→press [R19] | 0 (off) [R19]                            | per chord; min-idle 5 ms [R19] | per action [R19]                   | sequence 1000 ms; rapid-event-delay 5 ms [R19]  |
| KMonad         | per button [R26]                         | n/a                                    | n/a                                      | Unknown                        | per `sticky-key` [R26]             | n/a                                             |
| keyd           | `overload`: none (immediate layer) [R28] | Unknown                                | `overloadi` per binding [R28]            | 50 ms [R28]                    | 0 (none) [R28]                     | macro 600/50 ms [R28]                           |
| xremap         | 1000 ms `tap_timeout` [R33]              | Unknown                                | Unknown                                  | n/a                            | Unknown                            | `held_threshold` 0 [R32]                        |
| Karabiner      | alone 1000 ms; held_down 500 ms [R36]    | n/a                                    | n/a                                      | 50 ms [R36]                    | n/a                                | delayed action 500 ms [R36]                     |
| TapHoldManager | 150 ms [R43]                             | multi-tap 150 ms [R43]                 | n/a                                      | n/a                            | n/a                                | n/a                                             |

### 3.4 Canonical timelines × flavours (regression-test oracle)

**Setup.** TH = `A` with tap `a` and hold Shift. B = plain `b`. Term = 200 ms
unless stated. Output uses `B` for Shift+b and `⇧` for a lone Shift
press/release. "Source" gives the citation, or marks the cell Inferred.

**Timelines.**

| ID  | Name                      | Input events (ms)                      |
| --- | ------------------------- | -------------------------------------- |
| T1  | Lone tap                  | A↓0 A↑100                              |
| T2  | Lone hold past term       | A↓0 A↑300 (no other key)               |
| T3  | Nested within term (ABBA) | A↓0 B↓110 B↑120 A↑199                  |
| T4  | Roll within term (ABAB)   | A↓0 B↓110 A↑130 B↑140                  |
| T5  | Roll crossing term        | A↓0 B↓110 A↑205 B↑210                  |
| T6  | Distinct after term       | A↓0 (held) B↓205 B↑210 A↑220           |
| T7  | Double tap then hold      | A↓0 A↑50 A↓100 A↑400                   |
| T8  | Fast typing into TH       | B↓0 B↑30 A↓80 A↑130 (prior-idle 150)   |
| T9  | Same-hand chord           | A↓0 S↓50 S↑80 A↑150 (S same hand as A) |
| T10 | Opposite-hand chord       | A↓0 J↓50 J↑80 A↑150 (J other hand)     |

**QMK and ZMK.**

| ID  | QMK default / ZMK tap-preferred                                                                             | QMK `PERMISSIVE_HOLD` / ZMK balanced                                                                       | QMK `HOLD_ON_OTHER_KEY_PRESS` / ZMK hold-preferred        | ZMK tap-unless-interrupted                                                                    |
| --- | ----------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------- | --------------------------------------------------------- | --------------------------------------------------------------------------------------------- |
| T1  | `a` [R2]                                                                                                    | `a` [R2]                                                                                                   | `a` [R2]                                                  | `a` [R9]                                                                                      |
| T2  | `⇧` (`a` with `RETRO_TAPPING` / `retro-tap`) [R2][R9]                                                       | `⇧` [R2]                                                                                                   | `⇧` [R2]                                                  | `a` [R9]                                                                                      |
| T3  | `ab` [R2]                                                                                                   | `B` [R2]                                                                                                   | `B` [R2]                                                  | `B` [R9]                                                                                      |
| T4  | `ab` [R2]                                                                                                   | `ab` [R2]                                                                                                  | `B` [R2]                                                  | `B` [R9]                                                                                      |
| T5  | `B` [R2]                                                                                                    | `B` [R2]                                                                                                   | `B` [R2]                                                  | `B` [R9]                                                                                      |
| T6  | `B` [R2]                                                                                                    | `B` [R2]                                                                                                   | `B` [R2]                                                  | `ab`: no interrupt before term, so tap (Inferred) [R9]                                        |
| T7  | `a` then `a` held, auto-repeat (QMK: 50 ms release→press < 200); `QUICK_TAP_TERM 0` gives `a` then `⇧` [R2] | same as left [R2]                                                                                          | same as left [R2]                                         | ZMK default (quick-tap off): `a` then hold. With `quick-tap-ms` ≥100: `a`, `a` held [R9][R10] |
| T8  | QMK `FLOW_TAP_TERM 150`, ZMK `require-prior-idle-ms 150`: `ba`, decided on A↓ [R1][R9]                      | same [R1][R9]                                                                                              | same [R1][R9]                                             | same [R9]                                                                                     |
| T9  | `as` [R2]                                                                                                   | QMK + `CHORDAL_HOLD`: `as` (settles tap on S↓); ZMK + `hold-trigger-key-positions` (J side): `as` [R1][R9] | QMK + `CHORDAL_HOLD`: `as`; ZMK positional: `as` [R1][R9] | positional: `as` (Inferred)                                                                   |
| T10 | `aj` [R2]                                                                                                   | `J` (settles on J↑) [R1]                                                                                   | `J` (settles on J↓) [R1]                                  | `J` [R9]                                                                                      |

**Kanata, KMonad and keyd.**

| ID  | Kanata `tap-hold`                                       | Kanata `tap-hold-press` | Kanata `tap-hold-release` | Kanata `tap-hold-opposite-hand` (defaults)         | KMonad `tap-hold` | KMonad `tap-next-release`        | KMonad `tap-next-press` | keyd `overload`                         | keyd `overloadt` | keyd `overloadt2`     |
| --- | ------------------------------------------------------- | ----------------------- | ------------------------- | -------------------------------------------------- | ----------------- | -------------------------------- | ----------------------- | --------------------------------------- | ---------------- | --------------------- |
| T1  | `a` [R19]                                               | `a` [R19]               | `a` [R19]                 | `a` [R19]                                          | `a` [R26]         | `a` [R26]                        | `a` [R26]               | `a` [R28]                               | `a` [R28]        | `a` [R28]             |
| T2  | `⇧` [R19]                                               | `⇧` [R19]               | `⇧` [R19]                 | `a` (`timeout tap`) [R19]                          | `⇧` [R26]         | `a`: no timeout (Inferred) [R26] | `a` (Inferred) [R26]    | `a` (`overload_tap_timeout` 0) [R28]    | `⇧` [R28]        | `⇧` [R28]             |
| T3  | `ab` (Inferred) [R19]                                   | `B` [R19]               | `B` [R19]                 | `B` if A,B on opposite hands; `ab` same hand [R19] | `ab` [R26]        | `B` [R26]                        | `B` [R26]               | `B` (Inferred) [R28]                    | `ab` [R28]       | `B` [R28]             |
| T4  | `ab` (Inferred) [R19]                                   | `B` [R19]               | `ab` [R19]                | `B` opposite / `ab` same (Inferred) [R19]          | `ab` [R26]        | `ab` [R26]                       | `B` [R26]               | `B` (Inferred) [R28]                    | `ab` [R28]       | `ab` (Inferred) [R28] |
| T7  | `a` then `⇧` (repress 0–99); `a`, `a` held (≥100) [R19] | same [R19]              | same [R19]                | `a` then decision (repress 0) [R19]                | Unknown           | Unknown                          | Unknown                 | Unknown                                 | Unknown          | Unknown               |
| T8  | `ba` with `tap-hold-require-prior-idle 150` [R19]       | same [R19]              | same [R19]                | same, checked first [R19]                          | n/a               | n/a                              | n/a                     | `lettermod`/`overloadi` 150: `ba` [R28] | n/a              | n/a                   |
| T9  | n/a                                                     | n/a                     | n/a                       | `as` (`same-hand tap`) [R19]                       | n/a               | n/a                              | n/a                     | n/a                                     | n/a              | n/a                   |
| T10 | n/a                                                     | n/a                     | n/a                       | `J` [R19]                                          | n/a               | n/a                              | n/a                     | n/a                                     | n/a              | n/a                   |

**xremap and Karabiner.**

| ID  | xremap default (`held_threshold` 0, `tap_timeout` 1000) | xremap tap-preferred (threshold 200, timeout 200) | Karabiner `to: shift` + `to_if_alone: a` (defaults)       |
| --- | ------------------------------------------------------- | ------------------------------------------------- | --------------------------------------------------------- |
| T1  | `a` [R32]                                               | `a` [R32]                                         | `a` on release [R34]                                      |
| T2  | `a`: 300 < 1000, released alone [R32][R33]              | `⇧`: hold at 200 [R32]                            | `a` on release, after ⇧ down/up: 300 < 1000 [R34][R36]    |
| T3  | `B`: interrupt → hold [R32]                             | `ab`, tap emitted immediately at B↓ [R32]         | `B`: Shift already down, alone cancelled (Inferred) [R34] |
| T4  | `B` [R32]                                               | `ab` [R32]                                        | `B` (Inferred) [R34]                                      |
| T7  | Unknown                                                 | Unknown                                           | Unknown                                                   |

**Notes for test authors.**

1. The QMK rows T1–T6 copy the published comparison tables exactly [R2].
   They are the most reliable oracle.
2. QMK and ZMK equate default/tap-preferred, permissive/balanced and
   hold-on-other-key-press/hold-preferred themselves [R9]. Exact
   millisecond boundaries (for example release at exactly 200 ms) are not
   documented. Test at 199 and 201, not 200.
3. Quick-tap windows differ in reference point. QMK measures release→press
   [R2]. ZMK measures press→press [R9]. Kanata's example implies
   press→press (Inferred) [R19]. T7 must state which one is under test.
4. Engines that buffer (QMK, ZMK, KMonad `tap-hold`, keyd `overloadt`) emit
   `ab` only at A↑. xremap's tap-preferred phase emits `a` at B↓ [R32]. Tests
   should check event _order and timestamps_, not only final text.
5. Kanata's opposite-hand variant taps on timeout by default [R19], unlike
   every other tool's hold-on-timeout. This is a deliberate home-row-mod
   choice.

## 4. User-reported edge cases

### 4.1 Home-row mod misfires on fast rolls

- QMK's own documentation says no single home-row-mod configuration is
  perfect. It recommends permissive hold, chordal hold and optionally flow
  tap to counter rolls read as holds [R2].
- Precondition's guide [R52]:
  - Strongly discourages hold-on-other-key-press for home-row mods, because
    overlapping letters such as "no" trigger mods.
  - Warns that a low term with permissive hold also misfires for
    inconsistent typists.
  - Suggests `QUICK_TAP_TERM` 0 or a low value, to avoid "camelCase"
    becoming repeated letters.
- Miryoku's "bilateral combinations" suppress mods for chords that begin and
  end on the same hand. A typing-streak timeout suppresses mods mid-word
  [R53].
- Urob reports that `require-prior-idle-ms` almost eliminates combo and
  home-row-mod misfires on rolls [R18].
- Kanata added `tap-hold-opposite-hand(-release)`,
  `tap-hold-require-prior-idle` and `tap-hold-order` in v1.12.0 for the same
  problem [R25].
- KeyPath, a macOS GUI over Kanata, exposes these as a "Typing Feel" slider.
  It adds per-finger extra time (pinky +40 ms in its example) and "fast
  typing protection" at 150 ms by default [R54].
- Karabiner [R40][R39]:
  - Naive home-row-mod rules drop characters and cannot combine mods.
  - One recipe needs pairwise `simultaneous` rules.
  - A report of `to_if_held_down` firing too early at ≤110 ms was closed. The
    maintainer said the EventViewer only polls every 500 ms.

### 4.2 Same hand vs opposite hand

- QMK Chordal Hold exempts combos and allows several same-hand mod-taps
  [R1]. ZMK recommends `hold-trigger-on-release` so same-hand mods can
  combine [R9].
- Kanata's `tap-hold-opposite-hand-release` exists because fast same-hand
  rolls overlap briefly [R19].
- Precondition notes problems when hopping between same-modifier keys on
  both hands [R52].

### 4.3 Key repeat on a held tap-hold key

- QMK's quick-tap re-press holds the tap code so OS auto-repeat works [R2].
  ZMK's `quick-tap-ms` serves the same purpose [R9].
- KMonad's `:timeout-button x` gives repeated `x` on a long hold, and the
  repeat comes from the OS seeing x held [R26].
- Kanata on Linux: holding a layer tap-hold while a letter is still down can
  auto-repeat that letter ("typee"). The cause is the desktop environment
  never seeing the TH key. Workarounds are `(multi f24 ...)` or a longer DE
  repeat delay [R23][R21].
- xremap suppresses the trigger key's repeat events before a decision and
  after a tap [R32].
- Karabiner's `to_if_alone` sends down and up together, so it cannot
  auto-repeat [R34].
- Kanata's `allow-hardware-repeat false` drops device repeats. It is not
  implemented on Windows [R19].

### 4.4 Stuck modifiers: sleep, lock screen, UAC, secure desktop

- **Windows lock screen.** Win+L always locks before Kanata's LLHOOK can act,
  and the remapped action runs after unlock. The issue was closed "not
  planned". Workarounds are a registry change or Interception [R24][R21].
- **Kanata startup and lock.** Kanata v1.12.0 improved stuck keys at Windows
  startup. On macOS it now releases the keyboard grab on lock screen and user
  switch [R25].
- **Interception driver.** Sleeping or replugging enough times can stop all
  input until reboot [R21][R57].
- **keyd suspend.** keyd broke after S3 suspend/resume on FreeBSD because
  devices were not ready. The workaround is a delayed restart on resume
  [R30].
- **Elevated windows (Windows).** Non-elevated hooks do not see input to
  elevated windows [R41][R47].
  - PowerToys documents that remaps fail in elevated windows unless
    PowerToys runs as admin, and never work on password screens [R41].
  - AHK users work around this with UI Access [R47].
  - A key released while an elevated window or the secure desktop has focus
    is invisible to the hook. That is a plausible stuck-mod source, but it is
    Inferred, not documented.
- **Hook timeout (Windows).** A low-level hook that exceeds
  `LowLevelHooksTimeout` is removed silently on Windows 7+, and the app
  cannot detect it [R45].
  - A Microsoft blog cites a 300 ms default, with unhooking after the 11th
    timeout [R46].
  - Tap-hold timers must never block the hook callback.
- **Remote desktop.** Microsoft documents the local machine behaving as if
  Win is held after leaving an RDP session [R56].

### 4.5 Games and anti-cheat

- PowerToys says Keyboard Manager should not be used in games: it affects
  FPS, and some keyboard APIs bypass it [R41].
- FACEIT anti-cheat lists the Interception driver as forbidden, which
  affects `kanata_wintercept` and AutoHotInterception users [R55].
- Precondition recommends a separate gaming layer without home-row mods
  [R52].

### 4.6 Remote desktop, VMs, other hook owners

- Kanata lists conflicts with other LLHOOK applications (including Espanso)
  [R21]. It ships `kanata_passthru_x64.dll` so AutoHotkey can feed events
  into Kanata instead of running two hooks [R22].
- PowerToys notes that other hooking applications can break it until it is
  disabled and re-enabled [R41].
- Remote desktop specifics for Kanata were not found (Unknown).

### 4.7 IME interaction

- No primary report was found for Kanata, keyd or Karabiner (Unknown).
- PowerToys states that remaps follow the active input language: an A→B
  remap still applies to the physical key after a layout change [R41].

### 4.8 Unicode output (terminals, Wayland)

- Kanata `unicode` may not be accepted by every application [R19].
  - On Linux it depends on ibus, and Wayland may break it entirely; `wtype`
    is suggested.
  - The known-issues page recommends xkb or clipboard actions instead [R21].
- keyd Unicode relies on its own XCompose file and the US layout on the
  display server. Applications may need a restart [R28].
- KMonad uses a compose key with a configurable inter-key delay [R26].

### 4.9 Mouse click while holding a mod (mod-click)

- QMK Speculative Hold exists for Shift+Click lag [R2]. ZMK offers
  `hold-while-undecided` [R9].
- ZMK warns that `retro-tap` cannot be used for Shift+Click, because the
  hold never activates without a key [R9].
- Karabiner cancels `to_if_alone` on mouse buttons and scroll [R34].
- PowerToys tap-alone explicitly keeps mouse combinations working [R42].
- Precondition notes Ctrl+Click sending stray letters with retro tapping
  [R52].

### 4.10 Flashing mods (a lone mod tap opens a menu)

- QMK's `DUMMY_MOD_NEUTRALIZER_KEYCODE` is the main mitigation [R2]. keyd's
  modifier guard does the same job [R28].
- ZMK warns about Alt and GUI alone in `hold-while-undecided-linger` [R9].

### 4.11 Injection loops and synthetic-event recursion

- AHK's `#InputLevel` and `SendLevel` decide whether script-generated input
  can trigger hotkeys. The default level 0 ignores the script's own sends
  [R44].
- Hammerspoon callbacks can post events that the same tap may observe
  (Inferred from [R59]). Hammerspoon issue #1103 shows taps silently
  stopping when the Lua object is garbage-collected [R50].
- Kanata's `rapid-event-delay` exists because some environments mishandle
  rapid synthetic sequences, even though Kanata sends them in the correct
  order [R19].

### 4.12 Key event ordering

- Karabiner warns that `to_if_held_down` events can fire after later keys
  [R35]. HRM recipes set `key_down_order: strict` [R40].
- QMK buffers all events until the decision [R2]. xremap emits the tap
  before the interrupting key [R32].
- Kanata documents that the default `tap-hold` waits, while
  `tap-hold-except-keys` outputs nothing until release or another press
  [R19].

### 4.13 macOS Secure Input

- Hammerspoon cannot intercept keys while Secure Input is on (password
  fields, some terminals) [R59].
- Apple DTS says the `ioreg` holder PID is best-effort and can wrongly show
  `loginwindow` [R48].
- 1Password users reported Karabiner combos locked out by a stuck Secure
  Input [R49].

### 4.14 Wayland limitations (Linux)

- xremap's per-application rules need compositor-specific integration on
  GNOME and KDE Wayland [R31]. keyd's application mapper supports X, sway
  and GNOME [R29].
- Kanata notes that Wayland handles key repeat itself, so passing hardware
  repeats through is wasted effort [R19].

### 4.15 Laptop vs external keyboard, multiple keyboards

- keyd's virtual device merges internal and external keyboards. That breaks
  libinput's disable-touchpad-while-typing unless a quirk marks the keyd
  device as internal [R29].
- Kanata notes that a USB bus type for its output device can break the same
  Wayland feature [R19].
- PowerToys cannot apply per-device mappings, for lack of an API [R41].
- Kanata, keyd, xremap and Karabiner all support device filters
  [R19][R29][R31].

### 4.16 Hardware ghosting

- Kanata documents that cheap keyboard matrices drop the third simultaneous
  key. Software cannot fix this, and it affects chord and home-row-mod tests
  on laptops [R21].

## 5. How the best docs explain tap-hold

- **QMK** [R2]:
  - Defines three decision modes "in increasing order of preference for the
    hold action".
  - Shows per-millisecond tables for distinct, nested and rolling sequences
    side by side.
  - Has ASCII timeline boxes for the default mode.
  - The tables are clear, reproducible and directly testable. They are the
    best model for Ergoptia's own documentation and tests.
- **ZMK** [R9]:
  - One sentence per flavour, plus a comparison diagram (SVG) of the four
    flavours against the term.
  - An explicit "Comparison to QMK" box, including the quick-tap reference
    point difference.
  - Worked press/release sequences for positional hold-tap.
  - A ready "home-row mods" example with rationale bullets.
- **Kanata** [R19]:
  - A long reference with one table per action. It lists the many variants
    compactly, and their names encode the rule (press, release, keys,
    opposite-hand).
  - A collapsible worked example shows exact output sequences as the
    repress timeout changes.
  - An options table for `tap-hold-opposite-hand` lists defaults.
  - Downsides: the variant set is large, and readers must combine
    `defcfg`-level options (prior idle, concurrency) with per-action ones.
- **KMonad** [R26]:
  - Teaches through an executable tutorial config with a small notation
    (`Pesc Ta 100 Resc -> xa`). The notation is compact and maps one-to-one
    to tests.
- **Karabiner-Elements** [R34][R35][R37]:
  - Explains primitives (`to_if_alone`, `to_if_held_down`,
    `to_delayed_action`) one page each, with JSON snippets and notes on
    event order.
  - It offers no tap-hold decision model, so home-row mods are left to
    community write-ups [R40].
- **KeyPath** [R54]:
  - Explains home-row mods to non-experts with a hand grid (same hand gives
    letters, opposite hand gives the mod), sliders labelled by feel, and
    per-finger bars.
  - It shows how to present the same algorithms in a GUI for Ergoptia's
    menus.

## 6. References

All URLs accessed 2026-12-21.

| Key | Source                                                                                                                                                           |
| --- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| R1  | https://docs.qmk.fm/tap_hold (accessed 2026-12-21)                                                                                                               |
| R2  | https://github.com/qmk/qmk_firmware/blob/master/docs/tap_hold.md (accessed 2026-12-21)                                                                           |
| R3  | https://docs.qmk.fm/features/combo (accessed 2026-12-21)                                                                                                         |
| R4  | https://docs.qmk.fm/features/caps_word (accessed 2026-12-21)                                                                                                     |
| R5  | https://docs.qmk.fm/features/repeat_key (accessed 2026-12-21)                                                                                                    |
| R6  | https://docs.qmk.fm/features/leader_key (accessed 2026-12-21)                                                                                                    |
| R7  | https://docs.qmk.fm/one_shot_keys (accessed 2026-12-21)                                                                                                          |
| R8  | https://getreuer.info/posts/keyboards/achordion/index.html (accessed 2026-12-21)                                                                                 |
| R9  | https://zmk.dev/docs/keymaps/behaviors/hold-tap (accessed 2026-12-21)                                                                                            |
| R10 | https://zmk.dev/docs/config/behaviors (accessed 2026-12-21)                                                                                                      |
| R11 | https://zmk.dev/docs/keymaps/combos and https://zmk.dev/docs/config/combos (accessed 2026-12-21)                                                                 |
| R12 | https://zmk.dev/docs/keymaps/behaviors/sticky-key (accessed 2026-12-21)                                                                                          |
| R13 | https://zmk.dev/docs/keymaps/behaviors/caps-word (accessed 2026-12-21)                                                                                           |
| R14 | https://zmk.dev/docs/keymaps/behaviors/key-repeat (accessed 2026-12-21)                                                                                          |
| R15 | https://zmk.dev/docs/keymaps/behaviors/tap-dance (accessed 2026-12-21)                                                                                           |
| R16 | https://zmk.dev/docs/features/studio and https://zmk.dev/blog/2024/11/11/zmk-studio-mvp-ga (accessed 2026-12-21)                                                 |
| R17 | https://github.com/urob/zmk-leader-key (accessed 2026-12-21)                                                                                                     |
| R18 | https://github.com/urob/zmk-config (accessed 2026-12-21)                                                                                                         |
| R19 | https://github.com/jtroo/kanata/blob/main/docs/config.adoc (accessed 2026-12-21)                                                                                 |
| R20 | https://github.com/jtroo/kanata (accessed 2026-12-21)                                                                                                            |
| R21 | https://github.com/jtroo/kanata/blob/main/docs/platform-known-issues.adoc (accessed 2026-12-21)                                                                  |
| R22 | https://github.com/jtroo/kanata/blob/main/docs/release-template.md (accessed 2026-12-21)                                                                         |
| R23 | https://github.com/jtroo/kanata/discussions/422 (accessed 2026-12-21)                                                                                            |
| R24 | https://github.com/jtroo/kanata/issues/192 (accessed 2026-12-21)                                                                                                 |
| R25 | https://newreleases.io/project/github/jtroo/kanata/release/v1.12.0 (accessed 2026-12-21)                                                                         |
| R26 | https://github.com/kmonad/kmonad/blob/master/keymap/tutorial.kbd (accessed 2026-12-21)                                                                           |
| R27 | https://github.com/kmonad/kmonad (accessed 2026-12-21)                                                                                                           |
| R28 | https://github.com/rvaiya/keyd/blob/master/docs/keyd.scdoc (accessed 2026-12-21)                                                                                 |
| R29 | https://github.com/rvaiya/keyd (accessed 2026-12-21)                                                                                                             |
| R30 | https://github.com/rvaiya/keyd/issues/497 (accessed 2026-12-21)                                                                                                  |
| R31 | https://github.com/xremap/xremap (accessed 2026-12-21)                                                                                                           |
| R32 | https://github.com/xremap/xremap/blob/master/doc/reference_multipurpose_key.md (accessed 2026-12-21)                                                             |
| R33 | https://docs.rs/crate/xremap/0.15.7/source/src/config/modmap_operator.rs (accessed 2026-12-21)                                                                   |
| R34 | https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-definition/to-if-alone/ (accessed 2026-12-21)                                    |
| R35 | https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-definition/to-if-held-down/ (accessed 2026-12-21)                                |
| R36 | https://github.com/pqrs-org/Karabiner-Elements/blob/main/src/share/core_configuration/details/profile/complex_modifications_parameters.hpp (accessed 2026-12-21) |
| R37 | https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-definition/to-delayed-action/ (accessed 2026-12-21)                              |
| R38 | https://karabiner-elements.pqrs.org/docs/json/location/ (accessed 2026-12-21)                                                                                    |
| R39 | https://github.com/pqrs-org/Karabiner-Elements/issues/4407 (accessed 2026-12-21)                                                                                 |
| R40 | https://gregorias.github.io/posts/home-row-mods-karabiner-elements (accessed 2026-12-21)                                                                         |
| R41 | https://learn.microsoft.com/en-us/windows/powertoys/keyboard-manager (accessed 2026-12-21)                                                                       |
| R42 | https://devblogs.microsoft.com/commandline/?p=11854 (PowerToys 0.102 announcement, 2026-10-21) (accessed 2026-12-21)                                             |
| R43 | https://github.com/evilC/TapHoldManager (accessed 2026-12-21)                                                                                                    |
| R44 | https://www.autohotkey.com/docs/v2/lib/_InputLevel.htm (accessed 2026-12-21)                                                                                     |
| R45 | https://learn.microsoft.com/en-us/windows/win32/winmsg/lowlevelkeyboardproc (accessed 2026-12-21)                                                                |
| R46 | https://learn.microsoft.com/en-nz/archive/blogs/alejacma/global-hooks-getting-lost-on-windows-7 (accessed 2026-12-21)                                            |
| R47 | https://deadlydog.github.io/Prevent-Admin-apps-from-blocking-AutoHotkey-by-using-UI-Access/ (accessed 2026-12-21)                                                |
| R48 | https://developer.apple.com/forums/thread/726353 (accessed 2026-12-21)                                                                                           |
| R49 | https://1password.community/discussion/comment/663503 (accessed 2026-12-21)                                                                                      |
| R50 | https://github.com/Hammerspoon/hammerspoon/issues/1103 (accessed 2026-12-21)                                                                                     |
| R51 | https://github.com/xtian/controlescape.spoon (accessed 2026-12-21)                                                                                               |
| R52 | https://precondition.github.io/home-row-mods (accessed 2026-12-21)                                                                                               |
| R53 | https://sunaku.github.io/home-row-mods.html (accessed 2026-12-21)                                                                                                |
| R54 | https://malpern.github.io/KeyPath/guides/home-row-mods/ (accessed 2026-12-21)                                                                                    |
| R55 | https://support.faceit.com/hc/en-us/articles/360014237259--Forbidden-driver-error-message-and-blocked-drivers (accessed 2026-12-21)                              |
| R56 | https://support.microsoft.com/help/4467266 (accessed 2026-12-21)                                                                                                 |
| R57 | https://github.com/oblitum/Interception/issues/25 (accessed 2026-12-21)                                                                                          |
| R59 | https://www.hammerspoon.org/docs/hs.eventtap.html (accessed 2026-12-21)                                                                                          |
| R60 | https://karabiner-elements.pqrs.org/docs/help/how-to/sticky-modifier-key/ (accessed 2026-12-21)                                                                  |
| R61 | https://github.com/qmk/qmk_firmware/blob/master/license_GPLv2.md (accessed 2026-12-21)                                                                           |
| R62 | https://github.com/zmkfirmware/zmk/blob/main/LICENSE (accessed 2026-12-21)                                                                                       |
| R63 | https://github.com/kmonad/kmonad/blob/master/LICENSE (accessed 2026-12-21)                                                                                       |
| R64 | https://github.com/rvaiya/keyd/blob/master/LICENSE (accessed 2026-12-21)                                                                                         |
| R65 | https://github.com/xremap/xremap/blob/master/LICENSE (accessed 2026-12-21)                                                                                       |
| R66 | https://github.com/pqrs-org/Karabiner-Elements/blob/main/LICENSE.md (accessed 2026-12-21)                                                                        |
| R67 | https://github.com/microsoft/PowerToys/blob/main/LICENSE (accessed 2026-12-21)                                                                                   |
| R68 | https://github.com/Hammerspoon/hammerspoon/blob/master/LICENSE (accessed 2026-12-21)                                                                             |
| R69 | https://www.autohotkey.com/docs/v2/license.htm (accessed 2026-12-21)                                                                                             |

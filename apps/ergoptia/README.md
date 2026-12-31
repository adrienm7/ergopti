<!-- apps/ergoptia/README.md -->

# Ergoptia

The Ergoptia app: the keyboard drivers for Windows (AutoHotkey), macOS
(Hammerspoon) and Linux (LuaJIT), and the code, data and WebView windows
they share.

## What it does

<!-- features:begin (npm run codegen:user-features) -->

| Feature                                                                                                                                                                      | Windows         | macOS           | Linux           | Android         | iOS             |
| ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------- | --------------- | --------------- | --------------- | --------------- |
| [**Hundreds of layouts**](docs/_generated/features.md#phone-layouts)<br>The keyboard types with AZERTY, BÉPO, QWERTY, Ergopti or any other layout of the library.            | In another form | In another form | In another form | Yes             | Yes             |
| [**A word drawn with one finger**](docs/_generated/features.md#swipe-typing)<br>One finger slides from letter to letter without lifting, and the word is written.            | No              | No              | No              | Yes             | Yes             |
| [**Text expansion**](docs/_generated/features.md#text-expansion)<br>A few letters and the ★ key write a whole phrase, in any program.                                        | Yes             | Yes             | Yes             | In another form | In another form |
| [**Your own abbreviations**](docs/_generated/features.md#personal-hotstrings)<br>Select a text, add it, and a few letters write it from then on.                             | Yes             | Yes             | Yes             | In another form | In another form |
| [**Abbreviations on the phone**](docs/_generated/features.md#phone-hotstrings)<br>A few letters and the ★ key write the whole word, and the bar shows it first.              | In another form | In another form | In another form | Yes             | Yes             |
| [**Suggested words**](docs/_generated/features.md#word-suggestions)<br>The bar offers the end of the word, then the next one.                                                | In another form | In another form | In another form | Yes             | Yes             |
| [**Emojis with their search**](docs/_generated/features.md#emojis)<br>Every emoji is there, found by a word and ranked by use.                                               | Yes             | Yes             | Yes             | Yes             | Yes             |
| [**What was copied before**](docs/_generated/features.md#clipboard-history)<br>Copied texts and pictures stay at hand, to paste them again.                                  | No              | No              | No              | Yes             | Yes             |
| [**Typos corrected offline**](docs/_generated/features.md#offline-dictionary)<br>A dictionary on the computer fixes typing mistakes and offers the end of a word.            | Yes             | Yes             | Yes             | In another form | In another form |
| [**French accents and hyphens**](docs/_generated/features.md#french-corrections)<br>Missing accents, ligatures, hyphens and apostrophes of French are fixed as you type.     | Yes             | Yes             | Yes             | Yes             | Yes             |
| [**Correction as you type**](docs/_generated/features.md#phone-correction)<br>Space ends the word and corrects it, and the bar shows the correction first.                   | In another form | In another form | In another form | Yes             | Yes             |
| [**Arrows under the fingers**](docs/_generated/features.md#navigation-layer)<br>While one key is held, the letters move the cursor, select text and arrange windows.         | Yes             | Yes             | Yes             | In another form | No              |
| [**One key, two jobs**](docs/_generated/features.md#tap-hold-keys)<br>A key does one thing when tapped, and another when held.                                               | Yes             | Yes             | Yes             | In another form | No              |
| [**Move and arrange windows**](docs/_generated/features.md#window-actions)<br>A key or a gesture puts a window to one side, in a corner or on the other screen.              | Yes             | Yes             | Yes             | Not possible    | Not possible    |
| [**Touchpad gestures**](docs/_generated/features.md#touchpad-gestures)<br>A tap or a swipe with two to five fingers runs the action of your choice.                          | Yes             | Yes             | Yes             | In another form | In another form |
| [**Shortcuts of your own**](docs/_generated/features.md#keyboard-shortcuts)<br>Any action of the app can be given to a shortcut.                                             | Yes             | Yes             | Yes             | In another form | Not possible    |
| [**AI that finishes the sentence**](docs/_generated/features.md#ai-suggestions)<br>After a short pause, a model on the computer suggests the next words.                     | Yes             | Yes             | Yes             | Not yet         | Not yet         |
| [**Typing statistics**](docs/_generated/features.md#typing-statistics)<br>The speed and the mistakes are measured, on the device only.                                       | Yes             | Yes             | Yes             | Yes             | Yes             |
| [**Any layout, without installing it**](docs/_generated/features.md#layout-emulation)<br>Ergopti, BÉPO, Colemak or another layout types at once, over the one of the system. | Yes             | Yes             | Yes             | In another form | In another form |
| [**One half for each hand**](docs/_generated/features.md#split-keyboard)<br>On an unfolded phone or a tablet, the keyboard splits so that the thumbs reach every letter.     | No              | No              | No              | Yes             | Yes             |
| [**A real keyboard too**](docs/_generated/features.md#real-keyboard)<br>A Bluetooth or USB keyboard types with the same layout.                                              | In another form | In another form | In another form | Yes             | Not possible    |
| [**Themes and colors**](docs/_generated/features.md#keyboard-themes)<br>Ready themes, light or dark, change every color at once.                                             | No              | No              | No              | Yes             | Yes             |
| [**The app in 21 languages**](docs/_generated/features.md#interface-languages)<br>Menus, windows and messages speak the language of the system, or another one.              | Yes             | Yes             | Yes             | Not yet         | Not yet         |

[All 134 features](docs/_generated/features.md), system by system.

<!-- features:end -->

## Purpose

Ergoptia turns any keyboard into a faster one, without buying hardware: layouts,
text expansion, keys with two jobs, layers, corrections, local AI and typing
statistics, set from one menu. The three computers offer the same functions, and
the two phones a keyboard of their own over the same data.

This folder holds what makes the features one application: the start of each
system, the menu, the settings, the windows and the code several features share.
A feature itself lives in its package below `packages/`.

## Public API

An application is started, not imported. `module.json` names the file each system
really starts, in `starts`. Its public entry is
`src/common/core/lifecycle/engine/module_roots.lua`, which gives both Lua drivers
the folders where they find the code of each package. Common code asks the system
for files, the clock and processes in `src/common/core/` only.

## Data

- `catalog/common/menu/menu.toml`: the menu, one declaration for the three
  computers.
- `catalog/common/settings/manifest.toml`: every setting, its type and its default.
- `user-features.json`: what each feature gives the user, read by this page and by
  the website.
- `docs/store/`: the texts of the phone stores.

A `_generated/` folder is written by `npm run gen`; never edit it by hand.

## Layout

| Folder         | What it holds                                                                                                      |
| -------------- | ------------------------------------------------------------------------------------------------------------------ |
| `src/common/`  | Code, data, locales and WebView windows every driver reads                                                         |
| `src/windows/` | The Windows driver<!-- stage:windows --><!-- /stage -->; see its [README](src/windows/README.md)                   |
| `src/macos/`   | The macOS driver<!-- stage:macos --><!-- /stage --> and its native launcher; see its [README](src/macos/README.md) |
| `src/linux/`   | The Linux driver<!-- stage:linux --> (beta)<!-- /stage -->; see its [README](src/linux/README.md)                  |
| `docs/`        | Architecture, ADRs, security notes and the test strategy of the app                                                |

Some folders of `common/` are module mounts: generated copies of package
code (manifest/paths.json `mounts`). Edit the package, never the mount.

## Paths

Code never spells this folder: Node tools read the `ergoptia` id of
`manifest/paths.json` through `require('#paths')`, and each driver reads its
generated constants. The compiled Windows bundle and the macOS app bundle
mirror the repository layout below their roots, so a path resolves the same
from a clone and from an installed app. Move the folder with
`tools/maintainer/move-folder.cjs`, never by hand.

## Tests

Each system keeps its suite in its own `tests/` folder. From the repository root:

```sh
npm run test:hs     # macOS
npm run test:linux  # Linux
npm run test:js     # the rules every system obeys
```

The Windows suite starts from `src/windows/tests/run_all.ahk`, and the
[test strategy](../../docs/TESTING.md) says what each suite proves.

## How to add…

- A row of the menu: declare it in `catalog/common/menu/menu.toml`, then run
  `npm run gen`.
- A setting: declare it and its default in `catalog/common/settings/`. The three
  drivers and the menu read it from there.
- A text of a window: add it to `en.json` of the package `i18n` first.
- A feature: give it a package of its own below `packages/features/`, and only
  its start here. The skill `shared-first` says the order of the work.

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/repository/codegen-competitors-readme.cjs`.

- **[QMK Firmware](https://qmk.fm/)**, compared with QMK 0.35.2 (git tag) on 2026-12-21 (keyboard firmware; open-source, free).
  - Keyboard firmware: the logic runs on the keyboard itself.
  - [Tap-hold docs](https://docs.qmk.fm/tap_hold): Decision modes, Chordal Hold, Flow Tap and per-key terms
  - [Tap-hold docs source](https://github.com/qmk/qmk_firmware/blob/master/docs/tap_hold.md): Millisecond comparison tables used as a test oracle
  - [Combos](https://docs.qmk.fm/features/combo): Combo window default
  - [Caps Word](https://docs.qmk.fm/features/caps_word): Idle timeout default
  - [Achordion](https://getreuer.info/posts/keyboards/achordion/index.html): Userspace predecessor of Chordal Hold
  - Does better: Mature tap-hold tuning (Permissive Hold, Chordal Hold) on the keyboard itself.
  - Does better: Lets a tap then a hold repeat the tap key.
  - Does better: Sends the modifier speculatively for mod-click.
  - Does better: Offers a leader key, tap dance and a one-shot tap toggle.
  - Does better: Publishes millisecond timeline tables for each decision mode.
  - Does better: Works identically on any computer with no software installed, including locked-down machines.
  - Does better: The richest feature set for custom keyboards.
  - Taken: Tap-hold decision vectors: threshold plus and minus 1 ms, roll into a thumb key, tap then hold without quick-tap, double tap (branch research-software)
  - Deliberate difference: QMK needs a programmable keyboard and a firmware build; Ergoptia runs on any keyboard.
  - Deliberate difference: Runs in keyboard firmware, so changes need a reflash and there are no per-app rules.
  - Deliberate difference: Buffers every event until the tap-hold decision.
  - Deliberate difference: Exact behavior at exactly the term boundary is not documented.
  - Deliberate difference: Ergoptia needs no programmable keyboard: it brings layers and tap-holds to any built-in or office keyboard, plus text features firmware cannot offer.
- **[ZMK Firmware](https://zmk.dev/)**, compared with ZMK v0.3 on 2026-12-21 (keyboard firmware; open-source, free).
  - Firmware for wireless custom keyboards.
  - [Hold-tap behavior](https://zmk.dev/docs/keymaps/behaviors/hold-tap): Flavors, positional hold-tap, prior idle and comparison with QMK
  - [Behavior configuration](https://zmk.dev/docs/config/behaviors): Hold-tap property defaults
  - [Urob zmk-config](https://github.com/urob/zmk-config): Timeless home-row-mod settings
  - [ZMK Studio](https://zmk.dev/docs/features/studio): Runtime keymap editing
  - Does better: Lets a tap then a hold repeat the tap key.
  - Does better: Offers tap dance.
  - Does better: Shows a diagram comparing its flavors against the term.
  - Does better: Runs on the keyboard, so nothing is installed on the host; runtime keymap editing with ZMK Studio.
  - Taken: Tap-hold decision vectors: threshold plus and minus 1 ms, roll into a thumb key, tap then hold without quick-tap, double tap (branch research-software)
  - Deliberate difference: ZMK needs a programmable, usually wireless, keyboard; Ergoptia runs on any keyboard.
  - Deliberate difference: Runs in keyboard firmware, wireless first, with runtime edits only through the alpha ZMK Studio.
  - Deliberate difference: Ergoptia works on ordinary keyboards and adds hotstrings, predictions and metrics on the computer.
- **[Kanata](https://github.com/jtroo/kanata)**, compared with Kanata v1.13.0 (git tag) on 2026-12-21 (Windows, macOS, Linux; open-source, free).
  - The closest cross-platform alternative for layers and tap-hold.
  - [Configuration guide](https://github.com/jtroo/kanata/blob/main/docs/config.adoc): Tap-hold variants, opposite hand, prior idle and timing defaults
  - [Platform known issues](https://github.com/jtroo/kanata/blob/main/docs/platform-known-issues.adoc): Hook conflicts, Unicode and ghosting
  - [v1.12.0 release](https://newreleases.io/project/github/jtroo/kanata/release/v1.12.0): Home-row-mod variants added
  - [KeyPath guide](https://malpern.github.io/KeyPath/guides/home-row-mods/): GUI over Kanata with typing-feel presets
  - Does better: One cross-platform config format for layers and tap-hold.
  - Does better: Has an online simulator to test a configuration.
  - Does better: Reloads its configuration live.
  - Does better: One plain-text configuration describes firmware-grade behavior (layers, tap-hold, chords, macros, leader keys) on all three systems.
  - Does better: Small, focused and quick to set up for people who like configuration files.
  - Taken: Nested-letter tap-hold vectors (branch research-software)
  - Deliberate difference: Its opposite-hand variant taps on timeout by default, unlike the hold-on-timeout of most tools.
  - Deliberate difference: On Windows, Win+L locks before its hook can act, and the issue was closed as not planned.
  - Deliberate difference: Global options such as prior idle and concurrency combine with per-action ones.
  - Deliberate difference: Ergoptia adds what a remapper does not cover: hotstrings and autocorrection, local AI predictions, typing metrics and trackpad gestures, set from a menu.
  - Deliberate difference: Its behavior is tested per OS in the repository's own suites.
- **[KMonad](https://github.com/kmonad/kmonad)**, compared with KMonad 0.4.5 (git tag) on 2026-12-21 (Linux, Windows, macOS; open-source, free).
  - A mature remapper in the same family as Kanata.
  - [Tutorial config](https://github.com/kmonad/kmonad/blob/master/keymap/tutorial.kbd): Tap-hold variants with press and release notation
  - Does better: QMK-style layers and multi-tap buttons from a single config language on every system.
  - Does better: MIT license and a long track record.
  - Deliberate difference: Its tutorial uses a compact press and release notation that maps directly to tests.
  - Deliberate difference: It has no opposite-hand rule.
  - Deliberate difference: Ergoptia is an end-user application with menus and defaults rather than a configuration language.
  - Deliberate difference: It bundles text features (hotstrings, predictions) that KMonad leaves to other tools.
- **[keyd](https://github.com/rvaiya/keyd)**, compared with keyd v2.6.0 (git tag) on 2026-12-21 (Linux; open-source, free).
  - The lightweight Linux daemon many Linux users already run.
  - [keyd manual](https://github.com/rvaiya/keyd/blob/master/docs/keyd.scdoc): Overload family, idle rule and timing defaults
  - [keyd README](https://github.com/rvaiya/keyd): Device ids and application mapper
  - Does better: Works on X11, Wayland and the console with very little overhead.
  - Does better: A short INI-like file is enough for layers, overloads and chords.
  - Deliberate difference: Runs as a Linux daemon below the display server, so it works under Wayland.
  - Deliberate difference: Its virtual device merges internal and external keyboards, which can break disable-touchpad-while-typing.
  - Deliberate difference: Ergoptia covers Windows and macOS with the same feature set, and adds hotstrings, predictions and metrics.
  - Deliberate difference: keyd is the more proven choice on Linux today.
- **[xremap](https://github.com/xremap/xremap)**, compared with xremap v0.16.6 (git tag) on 2026-12-21 (Linux; open-source, free).
  - An application-aware remapper for Linux.
  - [Multi-purpose key reference](https://github.com/xremap/xremap/blob/master/doc/reference_multipurpose_key.md): Decision phases and interrupts
  - [modmap_operator.rs](https://docs.rs/crate/xremap/0.15.7/source/src/config/modmap_operator.rs): Timeout default from source
  - Does better: Per-application remapping that works on Wayland.
  - Does better: Emacs-style shortcut modes in a compact YAML file.
  - Deliberate difference: Emits the tap before the interrupting key instead of buffering, so event order differs from buffering engines.
  - Deliberate difference: Ergoptia brings the same keyboard and text features to all three systems from one menu.
- **[Karabiner-Elements](https://karabiner-elements.pqrs.org/)**, compared with Karabiner-Elements 17.0.0 on 2026-12-21 (macOS; public-domain, free).
  - The reference remapper on macOS; Ergoptia builds on it there rather than replacing it.
  - [to_if_alone](https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-definition/to-if-alone/): Lone-tap semantics and cancellation
  - [to_if_held_down](https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-definition/to-if-held-down/): Held-down events and ordering
  - [Parameter defaults (source)](https://github.com/pqrs-org/Karabiner-Elements/blob/main/src/share/core_configuration/details/profile/complex_modifications_parameters.hpp): Timeout and threshold defaults
  - [Home-row mods recipe](https://gregorias.github.io/posts/home-row-mods-karabiner-elements): Community approach and its limits
  - Does better: Reloads its configuration live from a watched JSON file.
  - Does better: A general, battle-tested rule system for any remapping on macOS, with a GUI for simple cases and a large set of importable rules.
  - Does better: Public-domain license and a long, stable release history.
  - Deliberate difference: Ergoptia installs a remapping engine only on the user's click (maintainer decision).
  - Deliberate difference: It offers primitives rather than a tap-hold decision model.
  - Deliberate difference: to_if_alone sends down and up together, so a tapped key cannot auto-repeat.
  - Deliberate difference: Ergoptia's macOS driver builds on Karabiner rules plus Hammerspoon.
  - Deliberate difference: Ergoptia ships ready-made features (hotstrings, tap-holds, layers, gestures) configured from one menu instead of hand-written rules.
  - Deliberate difference: The same features run on Windows and Linux too.
- **[PowerToys Keyboard Manager](https://learn.microsoft.com/en-us/windows/powertoys/keyboard-manager)**, compared with PowerToys v0.103.3501 (git tag) on 2026-12-21 (Windows; open-source, free).
  - Microsoft's own, simple remapping tool.
  - [Keyboard Manager docs](https://learn.microsoft.com/en-us/windows/powertoys/keyboard-manager): Remap scope, elevation, games and limits
  - [PowerToys 0.102 announcement](https://devblogs.microsoft.com/commandline/?p=11854): Tap-alone remaps
  - Does better: Official, signed and easy: a GUI remap applies immediately.
  - Does better: Part of a suite many Windows users already install.
  - Deliberate difference: Microsoft advises against using it in games because it affects frame rate.
  - Deliberate difference: Other hooking applications can break it until it is toggled.
  - Deliberate difference: Ergoptia goes beyond one-to-one remaps: tap-holds, layers, hotstrings, predictions and metrics, and the same on macOS and Linux.
- **[Hammerspoon](https://www.hammerspoon.org/)**, compared with Hammerspoon 2 (beta, JavaScript, macOS 27); Hammerspoon 1.4.27 (Lua) on 2026-12-21 (macOS; open-source, free).
  - The scripting bridge Ergoptia uses on macOS.
  - [hs.eventtap](https://www.hammerspoon.org/docs/hs.eventtap.html): Event interception API and Secure Input limit
  - [controlescape.spoon](https://github.com/xtian/controlescape.spoon): Example tap-hold in user code
  - [Issue 1103](https://github.com/Hammerspoon/hammerspoon/issues/1103): Taps stopping after garbage collection
  - Does better: Anything macOS exposes can be scripted, for people who want to build their own tools.
  - Deliberate difference: The macOS driver is built on Hammerspoon; the comparison is with scripting it by hand.
  - Deliberate difference: It is a scripting platform, and Ergoptia's macOS driver itself runs on it.
  - Deliberate difference: Ergoptia is a finished, tested application on top of it, with the same features on Windows and Linux.
- **[Circut](https://circut.app/fr/)**, compared with Circut 1.0 (build 2000) on 2026-12-21 (macOS; proprietary, one-time €39 lifetime license; 14-day free trial without account).
  Shared facts: [packages/features/hotstrings](../../packages/features/hotstrings/competitors.json).
  - [Little Big Details](https://circut.app/fr/details/): 100+ one-line quality-of-life details (editor, palette, typing, variables, packs, import, sync, system); re-read when working on hotstrings, the palette, import or app polish.
  - [Testimonials](https://circut.app/fr/testimonials/): What users value: the missed-opportunity reminder that builds habits (« le coup de génie »), didactic onboarding, no truncation in WhatsApp, Messages and Things, keyboard-only UI, easy migration, local data.
  - [Changelog](https://circut.app/versions/): Anchored changelog; 1.0 (build 2000) ended the private beta.
  - [Launch article](https://jonathanlefevre.com/articles/circut-beta): Why the product exists and how the beta was run (October 2026).
  - Does better: Didactic onboarding and keyboard-only UI across the whole app.
  - Taken: App polish (branch circut-polish)
- **[AutoHotkey](https://www.autohotkey.com/)**, compared with AutoHotkey v2.0.35 (git tag) on 2026-12-21 (Windows; open-source, free).
  Shared facts: [packages/features/hotstrings](../../packages/features/hotstrings/competitors.json).
  - [Hotstrings](https://www.autohotkey.com/docs/v2/Hotstrings.htm): End characters, options, case conformity and reset rules
  - [Hotstring function](https://www.autohotkey.com/docs/v2/lib/Hotstring.htm): Runtime options such as EndChars and MouseReset
  - [Changelog](https://www.autohotkey.com/docs/v2/ChangeLog.htm): Hotstring fixes useful as test cases
  - [Buffered hotstrings (forum)](https://www.autohotkey.com/boards/viewtopic.php?p=549479): Community workaround for keys typed during expansion
  - [TapHoldManager](https://github.com/evilC/TapHoldManager): Community tap-hold library used by the remapper entry
  - Deliberate difference: It is Ergoptia's own Windows engine; a low-level hook that exceeds the system timeout is removed silently, so tap-hold timers must not block the callback.
- **[BetterTouchTool](https://folivora.ai/)**, compared with BetterTouchTool 6.1247 on 2026-12-21 (macOS; proprietary, $15 one-time (2 years of updates); $25 lifetime).
  - An all-in-one input customizer for macOS.
  - Does better: Keyboard, trackpad, mouse and Touch Bar customization in one polished app, without code.
  - Does better: A low one-time price.
  - Deliberate difference: Ergoptia is free and open source, and its gestures, tap-holds and hotstrings also run on Windows and Linux.
- **[Keyboard Maestro](https://www.keyboardmaestro.com/main/)**, compared with Keyboard Maestro 11.1.1 on 2026-12-21 (macOS; proprietary, $36 one-time).
  - A deep macOS automation tool.
  - Does better: Visual macros with many triggers and actions, far beyond typing.
  - Does better: A one-time price with no subscription.
  - Deliberate difference: Ergoptia stays focused on typing and is free, open source and cross-platform.
- **[Interception Tools](https://gitlab.com/interception/linux/tools)**, compared with Interception Tools 0.6.8 on 2026-12-21 (Linux; open-source, free).
  - A minimal evdev pipeline for Linux plugins.
  - Does better: Composable, tiny and independent of the display server.
  - Deliberate difference: Ergoptia is a complete application rather than a building block, on all three systems.

<!-- competitors:end -->

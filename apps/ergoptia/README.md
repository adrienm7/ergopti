<!-- apps/ergoptia/README.md -->

# Ergoptia

The Ergoptia app: the keyboard drivers for Windows (AutoHotkey), macOS
(Hammerspoon) and Linux (LuaJIT), and the code, data and WebView windows
they share.

## Layout

The app moved here from `static/ergopti_plus/` with its inner layout
unchanged; its split into the module template (`src/{common,windows,macos,linux}/`,
`tests/`, `catalog/`) is the next step of the restructure plan
([section 9.8](../../docs/plans/restructure-by-product.md)). Until then the
paths manifest lists it in `legacy`, which the structure gate reads.

| Folder        | What it holds                                                                    |
| ------------- | -------------------------------------------------------------------------------- |
| `_shared/`    | Code, data, locales and WebView windows every driver reads                       |
| `windows/`    | The Windows driver; see its [README](windows/README.md)                          |
| `macos/`      | The macOS driver and its native launcher; see its [README](macos/README.md)      |
| `linux/`      | The Linux driver (alpha); see its [README](linux/README.md)                      |
| `extensions/` | Extension packs the drivers enumerate beside `_shared/`                          |
| `docs/`       | Architecture, ADRs, security notes and the test strategy of the app              |
| `old/`        | Former releases the site's version history and the layout comparisons still read |

Some folders of `_shared/` are module mounts: generated copies of package
code (manifest/paths.json `mounts`). Edit the package, never the mount.

## Paths

Code never spells this folder: Node tools read the `ergoptia` id of
`manifest/paths.json` through `require('#paths')`, and each driver reads its
generated constants. The compiled Windows bundle and the macOS app bundle
mirror the repository layout below their roots, so a path resolves the same
from a clone and from an installed app. Move the folder with
`tools/maintainer/move-folder.cjs`, never by hand.

## Tests

Each driver keeps its suite in its own `tests/` folder: `windows/tests/run_all.ahk`,
`npm run test:hs` for macOS and `npm run test:linux` for Linux, beside the
repository's JavaScript gates (`npm run test:js`).

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/codegen-competitors-readme.cjs`.

- **[QMK Firmware](https://qmk.fm/)**, compared with QMK 0.35.2 (git tag) on 2026-12-21 (keyboard firmware; open-source, free).
  - [Tap-hold docs](https://docs.qmk.fm/tap_hold): Decision modes, Chordal Hold, Flow Tap and per-key terms
  - [Tap-hold docs source](https://github.com/qmk/qmk_firmware/blob/master/docs/tap_hold.md): Millisecond comparison tables used as a test oracle
  - [Combos](https://docs.qmk.fm/features/combo): Combo window default
  - [Caps Word](https://docs.qmk.fm/features/caps_word): Idle timeout default
  - [Achordion](https://getreuer.info/posts/keyboards/achordion/index.html): Userspace predecessor of Chordal Hold
  - Does better: Mature tap-hold tuning (Permissive Hold, Chordal Hold) on the keyboard itself.
  - Does better: Supports home-row mods on letter keys.
  - Does better: Has an opposite-hand rule (Chordal Hold).
  - Does better: Has a prior-idle rule (Flow Tap) so a key struck mid-word is always a tap.
  - Does better: Lets a tap then a hold repeat the tap key.
  - Does better: Sends the modifier speculatively for mod-click.
  - Does better: Offers a leader key, tap dance and a one-shot tap toggle.
  - Does better: Publishes millisecond timeline tables for each decision mode.
  - Taken: Tap-hold decision vectors: threshold plus and minus 1 ms, roll into a thumb key, tap then hold without quick-tap, double tap (branch research-software)
  - Deliberate difference: QMK needs a programmable keyboard and a firmware build; Ergoptia runs on any keyboard.
  - Deliberate difference: Runs in keyboard firmware, so changes need a reflash and there are no per-app rules.
  - Deliberate difference: Buffers every event until the tap-hold decision.
  - Deliberate difference: Exact behaviour at exactly the term boundary is not documented.
- **[ZMK Firmware](https://zmk.dev/)**, compared with ZMK v0.3 on 2026-12-21 (keyboard firmware; open-source, free).
  - [Hold-tap behavior](https://zmk.dev/docs/keymaps/behaviors/hold-tap): Flavours, positional hold-tap, prior idle and comparison with QMK
  - [Behavior configuration](https://zmk.dev/docs/config/behaviors): Hold-tap property defaults
  - [Urob zmk-config](https://github.com/urob/zmk-config): Timeless home-row-mod settings
  - [ZMK Studio](https://zmk.dev/docs/features/studio): Runtime keymap editing
  - Does better: Supports home-row mods on letter keys.
  - Does better: Has an opposite-hand rule through positional hold-tap.
  - Does better: Has a prior-idle rule.
  - Does better: Lets a tap then a hold repeat the tap key.
  - Does better: Offers tap dance.
  - Does better: Shows a diagram comparing its flavours against the term.
  - Taken: Tap-hold decision vectors: threshold plus and minus 1 ms, roll into a thumb key, tap then hold without quick-tap, double tap (branch research-software)
  - Deliberate difference: ZMK needs a programmable, usually wireless, keyboard; Ergoptia runs on any keyboard.
  - Deliberate difference: Runs in keyboard firmware, wireless first, with runtime edits only through the alpha ZMK Studio.
  - Deliberate difference: The hold-tap page prose gives 125 ms for prior idle where its example code gives 150 ms.
- **[Kanata](https://github.com/jtroo/kanata)**, compared with Kanata v1.13.0 (git tag) on 2026-12-21 (Windows, macOS, Linux; open-source, free).
  - [Configuration guide](https://github.com/jtroo/kanata/blob/main/docs/config.adoc): Tap-hold variants, opposite hand, prior idle and timing defaults
  - [Platform known issues](https://github.com/jtroo/kanata/blob/main/docs/platform-known-issues.adoc): Hook conflicts, Unicode and ghosting
  - [v1.12.0 release](https://newreleases.io/project/github/jtroo/kanata/release/v1.12.0): Home-row-mod variants added
  - [KeyPath guide](https://malpern.github.io/KeyPath/guides/home-row-mods/): GUI over Kanata with typing-feel presets
  - Does better: One cross-platform config format for layers and tap-hold.
  - Does better: Supports home-row mods on letter keys.
  - Does better: Has opposite-hand and prior-idle rules.
  - Does better: Has an online simulator to test a configuration.
  - Does better: Reloads its configuration live.
  - Taken: Nested-letter tap-hold vectors (branch research-software)
  - Deliberate difference: Its opposite-hand variant taps on timeout by default, unlike the hold-on-timeout of most tools.
  - Deliberate difference: On Windows, Win+L locks before its hook can act, and the issue was closed as not planned.
  - Deliberate difference: Global options such as prior idle and concurrency combine with per-action ones.
- **[KMonad](https://github.com/kmonad/kmonad)**, compared with KMonad 0.4.5 (git tag) on 2026-12-21 (Linux, Windows, macOS; open-source, free).
  - [Tutorial config](https://github.com/kmonad/kmonad/blob/master/keymap/tutorial.kbd): Tap-hold variants with press and release notation
  - Does better: Supports home-row mods on letter keys.
  - Deliberate difference: Its tutorial uses a compact press and release notation that maps directly to tests.
  - Deliberate difference: It has no opposite-hand rule.
- **[keyd](https://github.com/rvaiya/keyd)**, compared with keyd v2.6.0 (git tag) on 2026-12-21 (Linux; open-source, free).
  - [keyd manual](https://github.com/rvaiya/keyd/blob/master/docs/keyd.scdoc): Overload family, idle rule and timing defaults
  - [keyd README](https://github.com/rvaiya/keyd): Device ids and application mapper
  - Does better: Supports home-row mods on letter keys through lettermod.
  - Does better: Has a prior-idle rule.
  - Deliberate difference: Runs as a Linux daemon below the display server, so it works under Wayland.
  - Deliberate difference: Its virtual device merges internal and external keyboards, which can break disable-touchpad-while-typing.
- **[xremap](https://github.com/xremap/xremap)**, compared with xremap v0.16.6 (git tag) on 2026-12-21 (Linux; open-source, free).
  - [Multi-purpose key reference](https://github.com/xremap/xremap/blob/master/doc/reference_multipurpose_key.md): Decision phases and interrupts
  - [modmap_operator.rs](https://docs.rs/crate/xremap/0.15.7/source/src/config/modmap_operator.rs): Timeout default from source
  - Deliberate difference: Emits the tap before the interrupting key instead of buffering, so event order differs from buffering engines.
- **[Karabiner-Elements](https://karabiner-elements.pqrs.org/)**, compared with Karabiner-Elements 17.0.0 on 2026-12-21 (macOS; public-domain, free).
  - [to_if_alone](https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-definition/to-if-alone/): Lone-tap semantics and cancellation
  - [to_if_held_down](https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-definition/to-if-held-down/): Held-down events and ordering
  - [Parameter defaults (source)](https://github.com/pqrs-org/Karabiner-Elements/blob/main/src/share/core_configuration/details/profile/complex_modifications_parameters.hpp): Timeout and threshold defaults
  - [Home-row mods recipe](https://gregorias.github.io/posts/home-row-mods-karabiner-elements): Community approach and its limits
  - Does better: Reloads its configuration live from a watched JSON file.
  - Deliberate difference: Ergoptia installs a remapping engine only on the user's click (maintainer decision of 2026-12-19).
  - Deliberate difference: It offers primitives rather than a tap-hold decision model.
  - Deliberate difference: to_if_alone sends down and up together, so a tapped key cannot auto-repeat.
  - Deliberate difference: Ergoptia's macOS driver builds on Karabiner rules plus Hammerspoon.
- **[PowerToys Keyboard Manager](https://learn.microsoft.com/en-us/windows/powertoys/keyboard-manager)**, compared with PowerToys v0.103.3501 (git tag) on 2026-12-21 (Windows; open-source, free).
  - [Keyboard Manager docs](https://learn.microsoft.com/en-us/windows/powertoys/keyboard-manager): Remap scope, elevation, games and limits
  - [PowerToys 0.102 announcement](https://devblogs.microsoft.com/commandline/?p=11854): Tap-alone remaps
  - Deliberate difference: Microsoft advises against using it in games because it affects frame rate.
  - Deliberate difference: Other hooking applications can break it until it is toggled.
- **[Hammerspoon](https://www.hammerspoon.org/)**, compared with Hammerspoon 2 (beta, JavaScript, macOS 27); Hammerspoon 1.4.27 (Lua) on 2026-12-21 (macOS; open-source, free).
  - [hs.eventtap](https://www.hammerspoon.org/docs/hs.eventtap.html): Event interception API and Secure Input limit
  - [controlescape.spoon](https://github.com/xtian/controlescape.spoon): Example tap-hold in user code
  - [Issue 1103](https://github.com/Hammerspoon/hammerspoon/issues/1103): Taps stopping after garbage collection
  - Deliberate difference: The macOS driver is built on Hammerspoon; the comparison is with scripting it by hand.
  - Deliberate difference: It is a scripting platform, and Ergoptia's macOS driver itself runs on it.
- **[Circut](https://circut.app/fr/)**, compared with Circut 1.0 (build 2000) on 2026-12-21 (macOS; proprietary, one-time €39 lifetime licence; 14-day free trial without account).
  Shared facts: [packages/features/hotstrings](../../packages/features/hotstrings/competitors.json).
  - [Little Big Details](https://circut.app/fr/details/): 100+ one-line quality-of-life details (editor, palette, typing, variables, packs, import, sync, system); re-read when working on hotstrings, the palette, import or app polish.
  - [Testimonials](https://circut.app/fr/testimonials/): What users value: the missed-opportunity reminder that builds habits (« le coup de génie »), didactic onboarding, no truncation in WhatsApp, Messages and Things, keyboard-only UI, easy migration, local data.
  - [Changelog](https://circut.app/versions/): Anchored changelog; 1.0 (build 2000) ended the private beta.
  - [Launch article](https://jonathanlefevre.com/articles/circut-beta): Why the product exists and how the beta was run (October 2026).
  - Does better: Didactic onboarding and keyboard-only UI across the whole app.
  - Taken: App polish (branch circut-polish)
- **[AutoHotkey (hotstrings)](https://www.autohotkey.com/)**, compared with AutoHotkey v2.0.35 (git tag) on 2026-12-21 (Windows; open-source, free).
  Shared facts: [packages/features/hotstrings](../../packages/features/hotstrings/competitors.json).
  - [Hotstrings](https://www.autohotkey.com/docs/v2/Hotstrings.htm): End characters, options, case conformity and reset rules
  - [Hotstring function](https://www.autohotkey.com/docs/v2/lib/Hotstring.htm): Runtime options such as EndChars and MouseReset
  - [Changelog](https://www.autohotkey.com/docs/v2/ChangeLog.htm): Hotstring fixes useful as test cases
  - [Buffered hotstrings (forum)](https://www.autohotkey.com/boards/viewtopic.php?p=549479): Community workaround for keys typed during expansion
  - [TapHoldManager](https://github.com/evilC/TapHoldManager): Community tap-hold library used by the remapper entry
  - Deliberate difference: It is Ergoptia's own Windows engine; a low-level hook that exceeds the system timeout is removed silently, so tap-hold timers must not block the callback.

<!-- competitors:end -->

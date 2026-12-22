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
  - Does better: Mature tap-hold tuning (Permissive Hold, Chordal Hold) on the keyboard itself.
  - Deliberate difference: QMK needs a programmable keyboard and a firmware build; Ergoptia runs on any keyboard.
- **[ZMK Firmware](https://zmk.dev/)**, compared with ZMK v0.3 on 2026-12-21 (keyboard firmware; open-source, free).
  - Deliberate difference: ZMK needs a programmable, usually wireless, keyboard; Ergoptia runs on any keyboard.
- **[Kanata](https://github.com/jtroo/kanata)**, compared with Kanata v1.13.0 (git tag) on 2026-12-21 (Windows, macOS, Linux; open-source, free).
  - Does better: One cross-platform config format for layers and tap-hold.
- **[KMonad](https://github.com/kmonad/kmonad)**, compared with KMonad 0.4.5 (git tag) on 2026-12-21 (Linux, Windows, macOS; open-source, free).
- **[keyd](https://github.com/rvaiya/keyd)**, compared with keyd v2.6.0 (git tag) on 2026-12-21 (Linux; open-source, free).
- **[xremap](https://github.com/xremap/xremap)**, compared with xremap v0.16.6 (git tag) on 2026-12-21 (Linux; open-source, free).
- **[Karabiner-Elements](https://karabiner-elements.pqrs.org/)**, compared with Karabiner-Elements 17.0.0 on 2026-12-21 (macOS; public-domain, free).
  - Deliberate difference: Ergoptia installs a remapping engine only on the user's click (maintainer decision of 2026-12-19).
- **[PowerToys Keyboard Manager](https://learn.microsoft.com/en-us/windows/powertoys/keyboard-manager)**, compared with PowerToys v0.103.3501 (git tag) on 2026-12-21 (Windows; open-source, free).
- **[Hammerspoon](https://www.hammerspoon.org/)**, compared with Hammerspoon 2 (beta, JavaScript, macOS 27); Hammerspoon 1.4.27 (Lua) on 2026-12-21 (macOS; open-source, free).
  - Deliberate difference: The macOS driver is built on Hammerspoon; the comparison is with scripting it by hand.
- **[Circut](https://circut.app/fr/)**, compared with Circut 1.0 (build 2000) on 2026-12-21 (macOS; proprietary, one-time €39 lifetime licence; 14-day free trial without account).
  Shared facts: [packages/features/hotstrings](../../packages/features/hotstrings/competitors.json).
  - [Little Big Details](https://circut.app/fr/details/): 100+ one-line quality-of-life details (editor, palette, typing, variables, packs, import, sync, system); re-read when working on hotstrings, the palette, import or app polish.
  - [Testimonials](https://circut.app/fr/testimonials/): What users value: the missed-opportunity reminder that builds habits (« le coup de génie »), didactic onboarding, no truncation in WhatsApp, Messages and Things, keyboard-only UI, easy migration, local data.
  - [Changelog](https://circut.app/versions/): Anchored changelog; 1.0 (build 2000) ended the private beta.
  - [Launch article](https://jonathanlefevre.com/articles/circut-beta): Why the product exists and how the beta was run (October 2026).
  - Does better: Didactic onboarding and keyboard-only UI across the whole app.
  - Taken: App polish (branch circut-polish)

<!-- competitors:end -->

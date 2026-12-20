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

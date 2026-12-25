<!-- packages/features/keyboard/README.md -->

# @ergopti/keyboard

What the keyboard does beyond typing: CapsWord, the navigation layer, key
combinations, keys tapped twice, and the remapping each system needs for them.

## Purpose

- **CapsWord** types one word in capitals, then ends by itself.
- **Layers**: while a key is held, the others become arrows, Home, End or a
  shortcut.
- **Key combinations**: two keys pressed together, or one tapped twice, do
  something else.
- **Symbols around a selection**: typing a bracket wraps the selected text.
- **The keyboard map** says what each key does, for the window that draws it.

Each system reaches the keys its own way. Windows uses AutoHotkey hotkeys, Linux
its own engine over evdev, and macOS a private Karabiner runtime: this package
installs it, gives it its rules and removes it. The windows and menus stay in the
application, under `keyboard/ui/`. The tap-hold keys have their own module.

The drivers still load these files from the app tree, under `keyboard/` of the
shared and per-driver folders: each is a generated mount of this package
(manifest/paths.json `mounts`, restructure plan section 9.12), byte-identical, so
the Lua module names, the AutoHotkey includes and the bundles are unchanged. Edit
the files here, never a mount; `npm run gen` and the pre-commit hook rewrite it.

## Public API

The public entry is `src/common/engine/caps_word_auto_off.lua`, the rule that ends
CapsWord. The rest of `src/common/engine/` holds the other rules macOS and Linux
share. `src/<os>/engine/` and `src/<os>/adapters/` hold each driver's side.
`src/windows/shared/` holds one AutoHotkey file the drivers' shared folder serves.

## Data

`catalog/common/wrap_symbols/` lists the symbols typed around a selection.
`catalog/platforms/macos/` holds the keys and rules the Karabiner generator reads.

## Tests

Run the module's tests from the repository root:

```sh
npm run test:caps-word-auto-off-single-source
npm run test:nav-layer-keys
npm run test:keyboard-map-model
```

`tests/common/unit/` holds the cases the drivers replay. Each driver's own tests
still live in its `tests/` folder and run on its own system.

## How to add…

- A key that ends CapsWord: change `src/common/engine/caps_word_auto_off.lua`,
  with a case in `tests/common/unit/caps_word/auto_off_vectors.json`; the three
  drivers replay it.
- A pair of symbols: add it to
  `catalog/common/wrap_symbols/wrap_symbols.json`.

<!-- packages/features/shortcuts/README.md -->

# @ergopti/shortcuts

Runs an action from the keys the user chose, and keeps the computer awake or the
application paused when asked.

## Purpose

- **Shortcuts**: a combination of keys runs one action, on each letter and digit of
  the keyboard and on the ★ key.
- **Double taps and sequences**: a key tapped twice, or two combinations in a row.
- **Anti-sleep mode**: the computer stays awake for a chosen time, with a choice of
  presets and an auto-click that looks for an image or a text.
- **Timed pause**: the application stops for a while, then starts again by itself.

The actions themselves, the workflows and the CapsWord, layer and combination keys
each have their own module. The menus and the windows stay in the application.

The drivers still load these files from the app tree, under `shortcuts/` of the
shared and per-driver folders: each is a generated mount of this package
(manifest/paths.json `mounts`, restructure plan section 9.12), byte-identical, so
the Lua module names, the AutoHotkey includes and the bundles are unchanged. Edit
the files here, never a mount; `npm run gen` and the pre-commit hook rewrite it.

## Public API

The public entry is `src/common/engine/assignment.lua`, the rule that ties keys to an
action. `sequences/` and `keep_awake/` beside it hold the double taps, the
sequences and the anti-sleep mode. Each driver's side is `src/<os>/engine/` and
`src/<os>/adapters/`. `src/windows/shared/` holds one AutoHotkey file the drivers'
shared folder serves, and `_generated/common/` the Lua copies of the data.

## Data

`catalog/common/` holds the grammar of the sequences, the anti-sleep presets and
their library, the auto-click defaults and the languages the screen reader knows.

## Tests

Run the module's tests from the repository root:

```sh
npm run test:shortcut-sequences-corpus
npm run test:auto-click-resize-vectors
```

`tests/common/unit/` holds the cases the drivers replay. Each driver's own tests
still live in its `tests/` folder and run on its own system.

## How to add…

- A preset of the anti-sleep mode: add it to
  `catalog/common/keep_awake_library.json`; the drivers read the same file.
- A rule of the sequences: change `src/common/engine/sequences/`, with a case in
  `tests/common/unit/shortcuts/sequence_vectors.json`.

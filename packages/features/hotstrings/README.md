<!-- packages/features/hotstrings/README.md -->

# @ergopti/hotstrings

The shared hotstring engine the macOS and Linux drivers run (matching,
cascades, templates, personal sources) and the cross-driver vectors every
engine replays.

## Purpose

A hotstring turns a typed trigger into its output. The macOS and Linux drivers
share this Lua engine: the matcher and its collision rules, the cascades, the
template placeholders, the personal and extension sources, the language packs
and the priority tiers. The Windows driver keeps its own AutoHotkey engine in
the app, and the browser runs `@ergopti/hotstrings-web`; both replay the same
vectors, so the four engines hold one contract.

The drivers still `require("hotstrings.engine.…")` and the tests still read
the vectors from the app's shared tree: `_shared/hotstrings/engine/` is a
generated mount of `src/common/` and `_generated/engine/`, and
`_shared/tests/corpus/hotstrings/` a mount of `tests/common/unit/`
(manifest/paths.json `mounts`, restructure plan section 9.12). Edit the files
here, never the mount; `npm run gen` and the pre-commit hook rewrite it. The
hotstring catalogue is the nested `@ergopti/hotstrings-catalog`
([catalog/README.md](catalog/README.md)), mounted at `_shared/hotstrings/data/`.

## Public API

The public entry is `src/common/matcher/init.lua`, the matcher the drivers
build their engine on. The other modules of `src/common/` (templates,
personal sources, languages, priorities, extensions) are required by the
drivers under the same `hotstrings.engine.` names as before the move.

## Data

`_generated/engine/` holds two tables generated from the catalogue
(`catalogue/personal_files.lua` and `personal_info/defaults.lua`); never edit
them by hand. `tests/common/unit/` holds the cross-driver vectors: JSON tables
of input and expected result that the Windows, macOS, Linux and browser tests
replay.

## Tests

Run the module's tests from the repository root:

```sh
npm run test:linux
```

The Linux suite runs the engine's unit tests and replays every vector; the
macOS suite (`npm run test:hs`) does the same through Hammerspoon's Lua, and
the Windows suite replays the vectors through its own engine.

## How to add…

- A collision or expansion case: add it to `tests/common/unit/vectors.json`;
  every engine replays it.
- A template placeholder: add it to `src/common/template/registry.lua` and a
  case to `tests/common/unit/template_vectors.json`.
- A matcher rule: change `src/common/matcher/init.lua` and pin it with a
  vector, since the Windows and browser engines must follow.

<!-- packages/layout/format/README.md -->

# @ergopti/format

The Ergopti layout source format: its specification and the loader that reads,
validates and compiles a source.

## Purpose

An Ergopti layout source is a TOML document describing a keyboard layout with
its tap-holds, hotstrings, magic and repeat keys. This package owns its
specification and the loader that turns the browser model into one API for the
tools and tests. The layouts themselves live in `@ergopti/layouts`.

The browser model the loader runs (`composer_model.js`, `source_model.js`,
`source_compiler.js`, `source_emulation.js`, `target_compiler.js`,
`target_export.js`) lives in the editor package, `@ergopti/editor`
(`packages/layout/editor/src/common/layout_composer/`, with `target_export.js`
in `src/web/layout_composer/`); the app pages and bundles still load it from
the app's `_shared/ui/layout_composer/`, a module mount of those folders
(restructure plan section 9.12).

## Public API

The public entry is `src/common/index.js`. It exports:

- `MODEL_SCRIPTS`: the model's script names, in the order a page loads them;
- `TABLE_NAMES`: the key tables the compiler reads;
- `createLayoutSource({ scripts, codec, tables })`: runs the scripts and the
  TOML codec in one vm context and returns the source API (`read`, `write`,
  `validate`, `compileKeylayout`, `compileEmulation`, `target` and the rest).

It reads no file and knows no repository path. In this repository,
`tools/lib/layout-source.cjs` loads the scripts, codec and tables and calls it.

## Data

`schema/layout-source-format.md` is the format's specification: the document
schema, the keys, layers, dead keys, tap-holds and the limits of each target.

## Tests

Run the module's tests from the repository root:

```sh
npm test --workspace @ergopti/format
```

`tests/common/unit/` runs the loader on small planted scripts, so it needs
nothing from the repository. The format itself is tested by the repository's
layout gates, such as `node tools/test/test-layout-source.cjs`.

## How to add…

- How to change the format: update `schema/layout-source-format.md` with the
  browser model in
  `packages/layout/editor/src/common/layout_composer/source_model.js`, then run
  `node tools/test/test-layout-source.cjs`.
- How to expose a new compiler call: add it to the object
  `createLayoutSource` returns in `src/common/index.js`.

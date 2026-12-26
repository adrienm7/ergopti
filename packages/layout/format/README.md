<!-- packages/layout/format/README.md -->

# @ergopti/format

Read, check, write and compile keyboard layouts written in TOML.

One text file describes a layout: its keys on every layer, its dead keys, tap-holds, shortcuts and custom modifiers.
This package is its reader and its compiler.

- **Read and check**: a mistake is refused with its place in the document, never guessed around.
- **From and to macOS**: an existing `.keylayout` becomes a source, and a source compiles to one that behaves the same.
- **Other systems**: `target()` gives a converter for Windows or Linux every key, action and dead key, and names what
  that system cannot hold.

The [specification of the format](schema/layout-source-format.md) is in the package. It runs in Node; a page can use the
layout editor of [ergopti.fr](https://ergopti.fr) instead.

```sh
npm install @ergopti/format
```

<!-- example -->

```js
import { compileKeylayout, read, write } from '@ergopti/format';

const source = read(`
format = "ergopti-layout"
version = 1

[layout]
id = "tiny"
name = "Tiny"

[physical]
base = "iso"

[[layers]]
id = "base"
required = []
optional = ["caps_lock"]
keys = { KeyQ = { text = "a" }, KeyW = { text = "é" } }

[[layers]]
id = "shift"
required = ["shift"]
optional = ["caps_lock"]
keys = { KeyQ = { text = "A" }, KeyW = { text = "É" } }
`);

console.log(source.layout.name, source.layers?.length);
const { text, omitted } = compileKeylayout(source);
console.log(text.includes('output="é"'), omitted.length);
console.log(read(write(source)).layout.id);
```

It prints:

```text
Tiny 2
true 0
tiny
```

The 0.x versions may still change their API; the [changelog](CHANGELOG.md) says how. The package comes from
[Ergopti](https://github.com/adrienm7/ergopti), an ergonomic layout and its apps.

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

npm receives `src/node/index.js`, which calls it on copies of the model, the codec and the tables.

This entry reads no file and knows no repository path. In this repository,
`tools/lib/layouts/layout-source.cjs` loads the scripts, codec and tables and calls it.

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

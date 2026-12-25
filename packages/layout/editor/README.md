<!-- packages/layout/editor/README.md -->

# @ergopti/editor

Edits a keyboard layout in code, checks every change, and exports it to macOS and Windows.

- **Every edit is checked**: a change returns a new layout, or throws a stable code that names what refuses it.
- **Everything a layout holds**: layers, dead keys, custom modifiers, tap-holds, shortcuts, magic and repeat keys.
- **Undo and redo**, each step named, and a typist that types through the layout as the keyboard would.
- **Exports**: the macOS bundle and `.keylayout`, and the four keyboard DLLs of Windows, without a compiler.

It is the model of the layout editor of [ergopti.fr](https://ergopti.fr), without its page: no DOM and no dependency.

```sh
npm install @ergopti/editor
```

<!-- example -->

```js
import { editor, files } from '@ergopti/editor';

// A new layout: two keys, a capital, and a circumflex dead key.
let layout = files.create('demo', 'Demo');
layout = editor.setMapping(layout, 'base', 'KeyQ', { text: 'a' });
layout = editor.addLayer(layout, 'shift', ['shift'], []);
layout = editor.setMapping(layout, 'shift', 'KeyQ', { text: 'A' });
layout = editor.setDeadKey(layout, 'circumflex', 'Circumflex', '^');
layout = editor.setDeadRule(layout, 'circumflex', 'a', { text: 'â' });
layout = editor.setMapping(layout, 'base', 'KeyW', { dead_key: 'circumflex' });

const typed = editor.simulate(layout, [
	{ code: 'KeyQ', held: ['shift'] },
	{ code: 'KeyW', held: [] },
	{ code: 'KeyQ', held: [] }
]);
console.log(typed.text);

console.log(files.keylayoutFile(layout, 'iso').filename);
const ready = editor.setExport(layout, 'windows', {
	dll_name: 'demo',
	locale: 'fr-FR',
	layout_id: '0000040c'
});
console.log(Object.keys(files.windowsDlls(ready).dlls).join(' '));
```

It prints:

```text
Aâ
demo.keylayout
x86 wow64 x64 arm64
```

The 0.x versions may still change their API; the [changelog](CHANGELOG.md) says how. The package comes from
[Ergopti](https://github.com/adrienm7/ergopti), an ergonomic layout and its apps.

## Purpose

The Lab's layout editor (`@ergopti/lab`) and the layout manager of the app
edit one layout source and export it to each system. This package holds that
editing and compiling code, the same on Windows, macOS, Linux and the site:
the editor model, the source compiler and emulation table, the target
compilers, and the layer editor model. The design is in
[packages/layout/editor/docs/layout-composer.md](docs/layout-composer.md).

The app and the site still read these files from the `layout_editor/`,
`layout_composer/` and `layer_editor/` folders of the app's shared UI tree:
each folder is a generated mount of this package's `src/common/<folder>/`,
`src/web/<folder>/` and `_generated/<folder>/` (manifest/paths.json `mounts`,
restructure plan section 9.12). Edit the files here, never the mount;
`npm run gen` and the pre-commit hook rewrite it.

## Public API

Every file is a classic script that defines one global. The public entry is
`src/common/layout_editor/editor_model.js` (`LAYOUT_EDITOR_MODEL`), which
reads `src/common/layout_composer/source_model.js`, `source_compiler.js`,
`target_compiler.js` and the generated tables in `_generated/`.
`src/common/` holds the pure scripts (no DOM, no fetch); `src/web/` holds
those that need a browser: `layout_editor/workspace.js` (IndexedDB) and
`layout_editor/unicode_names.js`, and `layout_composer/target_export.js`
(downloads). Their relative links to the app's shared UI helpers resolve in
the mount.

npm receives the pure scripts joined into one ES module, which exports the
editing model as `editor` and the reading and export of files as `files`.

## Data

The package has no hand-edited data: its tables come from the layout
registry, the keycode tables and the generator through the codegens in
`tools/codegen/` (`codegen-layout-editor-*`, `codegen-layout-composer-data-js`,
`codegen-layer-editor-data-js`, `codegen-unicode-names`,
`codegen-kbd-setup-stub-js`), which write `_generated/<folder>/`. The
Windows installer stub `_generated/layout_editor/ergopti-layout-setup.exe`
is built by makensis 3.10-2; CI regenerates it.

## Tests

Run the module's tests from the repository root:

```sh
npm run test:layout-editor-model
npm run test:layout-composer-model
npm run test:layer-editor-model
npm run test:layout-editor-target-exports
```

They still live under `tools/test/` and need only Node on every platform.

## How to add…

- An editing operation: change `src/common/layout_editor/editor_model.js`
  and its cases in `tools/test/test-layout-editor-model.cjs`, then run
  `npm run gen`.
- An export target: change `src/common/layout_composer/target_compiler.js`
  and `src/web/layout_composer/target_export.js`, with a case in
  `tools/test/test-layout-editor-target-exports.cjs`.

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/repository/codegen-competitors-readme.cjs`.

- **[Keyboard Layout Editor](https://www.keyboard-layout-editor.com/)**, compared with web, no version on 2026-12-21 (web; source-available, free).
- **[Microsoft Keyboard Layout Creator](https://www.microsoft.com/en-us/download/details.aspx?id=102134)**, compared with MSKLC 1.4 on 2026-12-21 (Windows; proprietary, free download).
  - Microsoft's official tool for real Windows layouts.
  - Does better: Produces native, installable Windows layouts with an official tool.
  - Deliberate difference: Ergopti Lab edits and analyses layouts in the browser and exports them for every system.
- **[Ukelele](https://software.sil.org/ukelele/)**, compared with Ukelele 3.7.2 on 2026-12-21 (macOS; proprietary, free (freeware licence)).
  - The reference editor for native macOS layouts.
  - Does better: The most complete editor for macOS .keylayout files, dead keys included.
  - Deliberate difference: Ergopti Lab works on every system and measures a layout as it is edited.
- **[Kalamine](https://github.com/OneDeadKey/kalamine)**, compared with Kalamine 0.40 on 2026-12-21 (Windows, macOS, Linux; open-source, free).
  - A cross-platform layout generator from one text source.
  - Does better: One simple text source produces native layouts for Windows, macOS, Linux and the web; MIT licence.
  - Deliberate difference: Ergopti Lab adds visual editing, analysis on real corpora and optimisation.
- **[Keyman Developer](https://keyman.com/developer/)**, compared with Keyman Developer 18.0 on 2026-12-24 (Windows; open-source, free).
  - Does better: Makes keyboards for phones, tablets and web pages as well as for computers.
  - Deliberate difference: Its keyboards run inside the Keyman app; Ergopti Lab writes layouts that the system runs by itself.

<!-- competitors:end -->

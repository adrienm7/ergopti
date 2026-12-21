<!-- packages/layout/layouts/README.md -->

# @ergopti/layouts

The keyboard layouts Ergopti publishes: the registry the apps download, each
layout's .keylayout and Ergopti source, the exports the site serves, and the
browser's keylayout emulation, which types any registry layout as the drivers do.

## Purpose

This package holds the layout data and its web adapter. The apps on Windows,
macOS and Linux download their layout catalogue from `catalog/common/`, and the
website serves the KLA exports of `catalog/platforms/web/`. `src/web/` types a
registry layout in the browser: the port of the drivers' keylayout emulation
(`_shared/layouts/engine/composer/keylayout_emulation.lua`, the macOS and Linux
engine, and its Windows AutoHotkey twin), held to them by the shared keystroke
corpus. Reading and validating the
Ergopti source format belongs to `@ergopti/format`. Turning a layout into
`.keylayout`, XKB, KLC or DLL files belongs to `@ergopti/generator`.

## Public API

The code entry is `src/web/index.js` (`@ergopti/layouts`), plain ES modules
with no DOM access and no clock:

```js
import {
	CATALOGUE,
	catalogueEntry,
	compileLayout,
	createTypist,
	TYPE,
	TYPE_PASS,
	SHORTCUT
} from '@ergopti/layouts';

const entry = catalogueEntry('ergopti_plus'); // any id of CATALOGUE: ergopti, ergopti_plus, bepo, ergol…
const text = await (await fetch(`/layouts/registry/${entry.file}`)).text();
const typist = createTypist(compileLayout(text, entry.keycode_convention), {
	number_row: 'native', // any [layout] setting; the manifest defaults fill the rest
	layout: { emulate_top_row: true }
});

input.addEventListener('keydown', (event) => {
	const held = {
		shift: event.shiftKey,
		caps: event.getModifierState('CapsLock'),
		option: event.getModifierState('AltGraph'),
		ctrl: event.ctrlKey,
		alt: event.altKey && !event.getModifierState('AltGraph'),
		win: event.metaKey
	};
	const { decision, text } = typist.press(
		event.code,
		held,
		event.key.length === 1 ? event.key : undefined
	);
	if (decision === TYPE || decision === TYPE_PASS) insert(text); // TYPE_PASS: then let the key act
	if (decision === TYPE) event.preventDefault();
	// SHORTCUT: `text` is the character the chord sends (Ctrl+C on the key typing c)
});
```

- `CATALOGUE`: the registry's layouts (`id`, `name`, `family`, `version`, `file`,
  `keycode_convention`, `geometry`, `languages`, `variants`), generated from
  `catalog/common/index.json`; `catalogueEntry(id)` throws on an unknown id.
- `compileLayout(text, convention, { composer })`: reads the `.keylayout` with
  `@ergopti/keyviz`'s `readKeylayout` (one parse for the drawing and the typing)
  and compiles it; a broken action or chain throws here, never on a key.
- `createTypist(model, settings)`: `press(code, held, native)` returns
  `{decision, text}` with `decision` one of `PASS` (the key is not the
  layout's: let the browser handle it, e.g. Backspace, arrows), `TYPE` (insert
  `text`, which is `''` while a dead key waits), `TYPE_PASS` (insert `text`,
  then let the key act) or `SHORTCUT` (a Ctrl, Alt or Win chord: `text` is the
  character it sends). `legend(code)`, `pending()`, `pendingText()` (the
  waiting dead key's own character), `reset()`, `flush()`, `configure(settings)`
  and `numberRow` (the ordering in effect and its refusal reason id).
- `layoutSettings(overrides)` and `LAYOUT_DEFAULTS`: the `[layout]` settings
  (`base`, `alt_gr`, `number_row`, `edges`, `layout.emulate_<row>`,
  `accented`) with the features manifest's defaults.
- `emulation`: the steps themselves (`compile`, `decide`, `step`, `resolve`,
  `keyMapIndex`, `numberRowSwaps`, `accentedChoices`…), named as in the Lua
  module.

Ergopti+ is the registry layout `ergopti_plus` (its extra dead keys and the
magic key ★ are in its `.keylayout`); the ANSI variants are `ergopti_ansi` and
`ergopti_plus_ansi`.

The data entry is `catalog/common/index.json`, the generated catalogue: one
entry per layout with its file, checksum, size, licence and metadata. Each
layout folder it names is part of the API too: `<id>/<id>.keylayout`,
`<id>/meta.toml`, `<id>/manifest.toml` and its extension files. Installed
apps read this folder over raw.githubusercontent.com at the path their
`registry.folder` names, so moving it cuts the catalogue of every app released
before the move (the maintainer dropped the earlier paths' mirrors on
2026-12-20), and the site serves it at `/layouts/registry/`.

## Data

- `catalog/common/<id>/`: one folder per registry layout, described in
  `catalog/common/README.md`. `<id>/sources/*.toml` is the layout in the
  Ergopti source format (`packages/layout/format/schema/layout-source-format.md`).
- `catalog/common/index.json`: generated from every `meta.toml` by
  `npm run build:layouts-index`. Do not edit it.
- `catalog/platforms/web/kla_iso/` and `catalog/platforms/web/kla_ergodox/`:
  each Ergopti version exported for Keyboard Layout Analyzer, served by the site
  under `/layouts/`.
- `catalog/platforms/macos/bundles/`: the released macOS keyboard-layout
  bundles (written by `tools/build/generate_macos_keylayouts.py`, one
  `Ergopti_vX.Y.Z.bundle` per version, zipped in `zipped_bundles/`); the macOS
  build packages the newest one, and the Linux XKB generator converts them.
- `catalog/platforms/macos/archive/`: the frozen .keylayout files of older
  Ergopti versions, which the site draws.
- `catalog/platforms/windows/`: the KbdEdit installers (`.exe`) and sources
  (`.kbe`) of each released Ergopti version; the Windows build releases the
  newest installer.

The site keeps serving these three folders at their former URLs,
`/ergopti/macos/bundles/`, `/ergopti/macos/0_old/` and `/ergopti/windows/`,
through entries of the public map of `manifest/paths.json`.

- `_generated/web/emulation_data.js`: the macOS keycode table, the physical-key
  rows, the `[layout]` defaults and the catalogue the web adapter reads,
  generated from `_shared/layouts/data/`, the features manifest and
  `catalog/common/index.json` by `node tools/build/gen-layouts-web-emulation-data.cjs`
  (`npm run gen`). Do not edit it.

## What the browser cannot run

- Installing or selecting a system layout: the page emulates the layout on top
  of the visitor's own, as the drivers' emulation does; it shows the layout's
  name and says nothing is installed.
- A chord's effect: a `SHORTCUT` decision names the character Ctrl, Alt or Win
  sends (Ctrl+C on the key typing c), but the browser and the OS own the
  shortcut itself. A faithful simulation shows the chord (`Ctrl + c`) and its
  usual meaning instead of running it; Cmd/Win/Ctrl + Space stay native.
- AltGr on macOS and on some keyboards: the browser reports Option or a
  Ctrl+Alt pair; the page maps them to `option` itself and should offer an
  on-screen AltGr latch (keyviz's latching modifiers) for visitors without one.
- What the visitor's own layout types on a key the emulation leaves to the OS
  (the `native` argument) is only known from `KeyboardEvent.key`.

## Tests

Run the module's tests from the repository root:

```sh
npm test --workspace @ergopti/layouts
```

`tests/web/unit/` replays the drivers' keystroke corpus
(`_shared/tests/corpus/layouts/keylayout_vectors.json` and
`emulation_vectors.json`, also replayed by the Lua contract on macOS and Linux
and by the Windows emulation) through the web adapter, so the site types what
every driver types. `tests/common/unit/` checks that the catalogue names exactly the layout
folders, that each folder holds its `.keylayout` and `meta.toml`, and that every
source and KLA export parses. The deeper checks (a source reproduces its
`.keylayout`, the drivers type what the layout says) are the repository's
layout gates, such as `node tools/test/test-layout-sources.cjs`. Neither needs
anything installed for a given platform.

## How to add…

- How to add a layout: create `catalog/common/<id>/` with `<id>.keylayout`,
  `meta.toml` and `manifest.toml` (copy `ergol/`), then run
  `npm run build:layouts-index`.
- How to change a layout's source: edit `catalog/common/<id>/sources/<id>.toml`,
  then rebuild the `.keylayout` with `node tools/layout-source.cjs`.
- How to publish a KLA export: add the JSON file to
  `catalog/platforms/web/kla_iso/` or `catalog/platforms/web/kla_ergodox/`.

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/codegen-competitors-readme.cjs`.

- **[Bépo](https://bepo.fr/wiki/Accueil)**, compared with no version found on 2026-12-21 (Linux, Windows, macOS; open-source, free).
- **[Optimot](https://optimot.fr/)**, compared with Optimot 1.8 on 2026-12-21 (Linux, macOS, Windows; source-available, free).
- **[Ergo-L](https://ergol.org/)**, compared with Ergo-L v1.0.0 on 2026-12-21 (Windows, macOS, Linux; open-source, free).
- **[Colemak](https://colemak.com/)**, compared with no version on 2026-12-21 (Windows, macOS, Linux; public-domain, free).
- **[Workman](https://workmanlayout.org/)**, compared with no version on 2026-12-21 (Windows, macOS, Linux; public-domain, free).
- **[Canary](https://github.com/Apsu/Canary)**, compared with Canary v1.0 (git tag) on 2026-12-21 (Windows, macOS, Linux; open-source, free).
- **[Engram](https://engram-layouts.xyz/)**, compared with Engram-en v2025.10.31 on 2026-12-21 (Windows, macOS, Linux, web, iOS, Android; open-source, free).
  - The former engram.dev domain now serves an online casino; never link it.
- **[Colemak Mod-DH](https://colemakmods.github.io/mod-dh/)**, compared with no version on 2026-12-21 (Windows, macOS, Linux, Android; public-domain, free).
- **[Graphite](https://github.com/rdavison/graphite-layout)**, compared with no version on 2026-12-21 (macOS; open-source, free).
- **[Hands Down](https://sites.google.com/alanreiser.com/handsdown)**, compared with no version on 2026-12-21 (keyboard firmware, macOS; open-source, free).
  - [QMK implementations](https://github.com/moutis/HandsDown): the repository itself is GPL-3.0

<!-- competitors:end -->

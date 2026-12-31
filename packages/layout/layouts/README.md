<!-- packages/layout/layouts/README.md -->

# @ergopti/layouts

Type with the Ergopti, bépo and Ergo-L keyboard layouts in a web page or in Node, dead keys included, whatever layout the computer uses.

![The Ergopti layout drawn on an ISO keyboard.](https://raw.githubusercontent.com/adrienm7/ergopti/main/packages/layout/keyviz/docs/ergopti-on-iso.png)

Let people try an ergonomic layout before they install it, or use it in a typing trainer: give the physical key
(`KeyboardEvent.code`) and the modifiers held, and get the characters the layout types. It works with any other
macOS `.keylayout` file too. The picture is drawn by
[`@ergopti/keyviz`](https://github.com/adrienm7/ergopti/tree/main/packages/layout/keyviz).

```sh
npm install @ergopti/layouts
```

<!-- example -->

```js
import { readFile } from 'node:fs/promises';
import { catalogueEntry, compileLayout, createTypist } from '@ergopti/layouts';

const { file, keycode_convention } = catalogueEntry('ergopti');
const url = new URL(import.meta.resolve(`@ergopti/layouts/registry/${file}`));
const typist = createTypist(compileLayout(await readFile(url, 'utf8'), keycode_convention));

// The keys a QWERTY keyboard marks A, S and D.
for (const code of ['KeyA', 'KeyS', 'KeyD'])
	console.log(code, typist.press(code).text, typist.press(code, { shift: true }).text);
```

It prints:

```text
KeyA a A
KeyS i I
KeyD e E
```

In a page, serve the layout file yourself and `fetch` it; the [Public API](#public-api) shows a text field. Try
it in the [playground](https://ergopti.fr/playground).

The 0.x versions may still change their API; the [changelog](CHANGELOG.md) says how. The layouts come from
[Ergopti](https://github.com/adrienm7/ergopti), whose desktop app installs or emulates them on Windows, macOS
and Linux: [ergopti.fr](https://ergopti.fr).

## Licenses

The code and the four Ergopti layouts are under the MIT license. Two layouts are the work of others: their
`.keylayout` files are unmodified, and each has its license beside it in the package. The `sources/` of bépo
write it in Ergopti's own format, under bépo's license.

| Layout                      | Author             | License                                     | Notice                               |
| --------------------------- | ------------------ | ------------------------------------------- | ------------------------------------ |
| [bépo](https://bepo.fr)     | The bépo community | [CC BY-SA 3.0](catalog/common/bepo/LICENSE) | [NOTICE](catalog/common/bepo/NOTICE) |
| [Ergo-L](https://ergol.org) | Léo Cazenave       | [WTFPL 2](catalog/common/ergol/LICENSE)     | –                                    |

## Purpose

This package holds the layout data and its web adapter. The apps on Windows,
macOS and Linux download their layout catalog from `catalog/common/`, and the
website serves the KLA exports of `catalog/platforms/web/`.

With `src/web/`, a page types a registry layout in the browser. It is the port of
the drivers' keylayout emulation. That is
`packages/layout/layouts/src/common/engine/composer/keylayout_emulation.lua` on macOS and Linux, and
its AutoHotkey twin on Windows. The shared keystroke corpus holds the three alike. Reading and validating the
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
  and compiles it. A broken action or chain throws here, never on a key.
- `createTypist(model, settings)`: `press(code, held, native)` returns
  `{decision, text}`, where `decision` is one of these:
  - `PASS`: the key is not the layout's, such as Backspace or an arrow, and the
    browser handles it;
  - `TYPE`: insert `text`, which is `''` while a dead key waits;
  - `TYPE_PASS`: insert `text`, then let the key act;
  - `SHORTCUT`: a Ctrl, Alt or Win chord, whose `text` is the character it sends.

  It also has `legend(code)`, `pending()`, `pendingText()` (the waiting dead key's
  own character), `reset()`, `flush()` and `configure(settings)`. Last, `numberRow`
  gives the ordering in effect and its refusal reason id.

- `layoutSettings(overrides)` and `LAYOUT_DEFAULTS`: the `[layout]` settings
  (`base`, `alt_gr`, `number_row`, `edges`, `layout.emulate_<row>`,
  `accented`) with the features manifest's defaults.
- `emulation`: the steps themselves (`compile`, `decide`, `step`, `resolve`,
  `keyMapIndex`, `numberRowSwaps`, `accentedChoices`…), named as in the Lua
  module.

Ergopti+ is the registry layout `ergopti_plus` (its extra dead keys and the
magic key ★ are in its `.keylayout`); the ANSI variants are `ergopti_ansi` and
`ergopti_plus_ansi`.

The data entry is `catalog/common/index.json`, the generated catalog: one
entry per layout with its file, checksum, size, license and metadata. Each
layout folder it names is part of the API too: `<id>/<id>.keylayout`,
`<id>/meta.toml`, `<id>/manifest.toml` and its extension files. Installed
apps read this folder over raw.githubusercontent.com at the path their
`registry.folder` names. Moving it therefore cuts the catalog of every app
released before the move: the maintainer dropped the earlier paths' mirrors on
2026-12-20. The site serves the folder too, at `/layouts/registry/`.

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
  `Ergopti_vX.Y.Z.bundle` per version, zipped in `zipped_bundles/`). The macOS
  build packages the newest one, and the Linux XKB generator converts them.
- `catalog/platforms/macos/archive/`: the frozen .keylayout files of older
  Ergopti versions, which the site draws.
- `catalog/platforms/windows/`: the KbdEdit installers (`.exe`) and sources
  (`.kbe`) of each released Ergopti version; the Windows build releases the
  newest installer.

[docs/history/layout_drafts/](docs/history/layout_drafts/README.md) holds the Optimot and
Optim7 drafts that led to Ergopti, which the site draws step by step.

[docs/research/](docs/research/README.md) holds why each layout was designed
the way it was, with its sources.

The site keeps serving these three folders at their former URLs,
`/ergopti/macos/bundles/`, `/ergopti/macos/0_old/` and `/ergopti/windows/`,
through entries of the public map of `manifest/paths.json`.

- `_generated/reference/azerty.keylayout`: French AZERTY, which the site draws beside Ergopti,
  generated from the layout editor's reference table by `npm run codegen:reference-keylayouts`. It is not in
  the registry: the apps do not offer it. Do not edit it.
- `_generated/web/emulation_data.js`: the macOS keycode table, the physical-key
  rows, the `[layout]` defaults and the catalog the web adapter reads. It is
  generated from `common/layouts/data/`, the features manifest and
  `catalog/common/index.json` by `node tools/build/gen-layouts-web-emulation-data.cjs`
  (`npm run gen`). Do not edit it.

## What the browser cannot run

- Installing or selecting a system layout: the page emulates the layout on top
  of the visitor's own, as the drivers' emulation does. It shows the layout's
  name and says nothing is installed.
- A chord's effect: a `SHORTCUT` decision names the character Ctrl, Alt or Win
  sends (Ctrl+C on the key typing c). The browser and the OS own the shortcut
  itself. A faithful simulation shows the chord (`Ctrl + c`) and its
  usual meaning instead of running it; Cmd/Win/Ctrl + Space stay native.
- AltGr on macOS and on some keyboards: the browser reports Option or a
  Ctrl+Alt pair. The page maps them to `option` itself and should offer an
  on-screen AltGr latch (keyviz's latching modifiers) for visitors without one.
- What the visitor's own layout types on a key the emulation leaves to the OS
  (the `native` argument) is only known from `KeyboardEvent.key`.

## Tests

Run the module's tests from the repository root:

```sh
npm test --workspace @ergopti/layouts
```

`tests/web/unit/` replays the drivers' keystroke corpus through the web adapter, so
the site types what every driver types. The Lua contract on macOS and Linux and the
Windows emulation replay the same corpus
(`common/tests/corpus/layouts/keylayout_vectors.json` and
`emulation_vectors.json`). The tests of
`tests/common/unit/` check that the catalog names exactly the layout
folders, that each folder holds its `.keylayout` and `meta.toml`, and that every
source and KLA export parses. The deeper checks (a source reproduces its
`.keylayout`, the drivers type what the layout says) are the repository's
layout gates, such as `node tools/test/test-layout-sources.cjs`. Neither needs
anything installed for a given platform.

## How to add…

- How to add a layout: create `catalog/common/<id>/` with `<id>.keylayout`,
  `meta.toml` and `manifest.toml` (copy `ergol/`), then run
  `npm run build:layouts-index`.
- How to add a layout whose license refuses commercial use: the same, with
  `distribution = "download"` in its `meta.toml`. The app then lists it and downloads it on request, its
  author and license shown first; no installer holds it, nor does this package. Such a layout ships
  its `LICENSE` and `NOTICE`, and `tools/build/check_layout_extension_payload.py` refuses a built app that has it.
- How to change a layout's source: edit `catalog/common/<id>/sources/<id>.toml`,
  then rebuild the `.keylayout` with `node tools/layout-source.cjs`.
- How to publish a KLA export: add the JSON file to
  `catalog/platforms/web/kla_iso/` or `catalog/platforms/web/kla_ergodox/`.

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/repository/codegen-competitors-readme.cjs`.

- **[Bépo](https://bepo.fr/wiki/Accueil)**, compared with no version found on 2026-12-21 (Linux, Windows, macOS; open-source, free).
  - The most established French ergonomic layout.
  - [History](https://bepo.fr/wiki/Historique): Project timeline
  - [Ergo-L comparison](https://ergol.org/bepo/): Independent criticism of pinky and index load
  - [Statistics](https://bepo.fr/wiki/Statistiques): Published row and hand shares
  - Does better: It is standardized by AFNOR and has a long-established community and association behind it.
  - Does better: Its written placement rules (paired characters adjacent, capitals on Shift) give a durable, documented design method.
  - Does better: A long-running community, standardized by AFNOR (1.1) and built into Linux and Windows 11.
  - Does better: Widely supported by trainers and tools.
  - Deliberate difference: Bépo puts digits on Shift, while Ergopti gives digits in direct access.
  - Deliberate difference: Bépo is optimized for French only, while Ergopti also optimizes English and code.
  - Deliberate difference: Bépo places m, z, w and ç in the right outer columns, while Ergopti was designed to lower outer-column use.
  - Deliberate difference: Ergopti keeps the common shortcuts on the left hand and the digits on the top row; compare both on the generated metrics.
  - Design rationale and criticisms: packages/layout/layouts/docs/research/bepo.md Design rationale and criticisms: packages/layout/layouts/docs/research/bepo.md
- **[Optimot](https://optimot.fr/)**, compared with Optimot 1.8 on 2026-12-21 (Linux, macOS, Windows; source-available, free).
  - A French layout designed to answer criticisms of Bépo.
  - [Presentation](https://optimot.fr/presentation.html)
  - [Release notes](https://optimot.fr/release-notes.html): Version history
  - [Ergo-L comparison](https://ergol.org/bepo/): Independent right-pinky measurement
  - Does better: It reaches about 2,500 characters through dead keys, a far larger repertoire than Ergopti's.
  - Does better: It offers official variants for ortholinear and split boards.
  - Does better: A very large character repertoire for scientific and literary text.
  - Deliberate difference: Optimot puts symbols first on the number row, while Ergopti gives digits in direct access.
  - Deliberate difference: Optimot is under CC BY-NC-SA (version not recorded in the research), while Ergopti is under MIT.
  - Deliberate difference: Ergopti began as Optim7, a direct derivative of Optimot.
  - Deliberate difference: Ergopti is MIT-licensed, where Optimot's license restricts commercial use.
  - Design rationale and criticisms: packages/layout/layouts/docs/research/optimot.md Design rationale and criticisms: packages/layout/layouts/docs/research/optimot.md
- **[Ergo-L](https://ergol.org/)**, compared with Ergo-L v1.0.0 on 2026-12-21 (Windows, macOS, Linux; open-source, free).
  - A modern French layout built for shortcuts and compact keyboards.
  - [Presentation](https://ergol.org/presentation/): SFU tables and design goals
  - [Analysis article](https://ergol.org/articles/analyse_et_optimisation/): Method and analyzer critique
  - [Repository](https://github.com/Nuclear-Squid/ergol): Source, corpus and analyzer
  - Does better: It fits compact boards of 33 keys thanks to its one-key-from-home rule.
  - Does better: It ships in xkeyboard-config, so Linux users need no driver install.
  - Does better: It publishes a downloadable corpus and an open analyzer that make its figures reproducible.
  - Does better: Built into Linux, with installers for Windows and macOS; designed for compact boards.
  - Deliberate difference: Ergo-L reaches accents through one dead key, while Ergopti gives direct French accented letters.
  - Deliberate difference: Ergo-L targets compact boards, while Ergopti targets full ISO keyboards with a seventh right-hand column.
  - Deliberate difference: The authors concede that dedicated English layouts do better at English.
  - Deliberate difference: Ergopti and Ergo-L make different trade-offs; the generated metrics compare them on the same corpora.
  - Design rationale and criticisms: packages/layout/layouts/docs/research/ergo-l.md Design rationale and criticisms: packages/layout/layouts/docs/research/ergo-l.md
- **[Colemak](https://colemak.com/)**, compared with no version on 2026-12-21 (Windows, macOS, Linux; public-domain, free).
  - The most popular English alternative layout.
  - [FAQ](https://colemak.com/FAQ): Design claims and conceded limits
  - [Workman author critique](https://viralintrospection.wordpress.com/2010/09/06/a-different-philosophy-in-designing-keyboard-layouts/): D/H center-column criticism
  - Does better: It ships natively in the major operating systems, so users need no driver install.
  - Does better: It moves only 17 keys from QWERTY, so migration is far cheaper than for Ergopti.
  - Does better: It is the third most popular English touch-typing layout, with a large community.
  - Does better: Low switching cost from QWERTY and built into all three systems.
  - Deliberate difference: Colemak is English only, while Ergopti targets French, English and code.
  - Deliberate difference: Both keep the left-hand shortcuts, but Colemak does it by staying close to QWERTY.
  - Deliberate difference: Platform list relies on Wikipedia, a secondary source.
  - Deliberate difference: Ergopti is designed for French and English together.
  - Design rationale and criticisms: packages/layout/layouts/docs/research/colemak.md Design rationale and criticisms: packages/layout/layouts/docs/research/colemak.md
- **[Workman](https://workmanlayout.org/)**, compared with no version on 2026-12-21 (Windows, macOS, Linux; public-domain, free).
  - An English layout that penalizes lateral stretches.
  - [Original post](https://viralintrospection.wordpress.com/2010/09/06/a-different-philosophy-in-designing-keyboard-layouts/): Design philosophy and comments
  - [carpalx thread](https://mk.bcgsc.ca/carpalx/docs/workman-thread.txt): carpalx effort comparison
  - Does better: Its hand-centered effort model with strong penalties on lateral index stretches is simple and reusable.
  - Does better: Built into Linux; a clear design rationale.
  - Deliberate difference: Workman is English only and moves the shortcut letters that Ergopti keeps on the left.
  - Deliberate difference: The research did not record official installers, so no platform is listed.
  - Deliberate difference: Ergopti is designed for French and English together.
  - Design rationale and criticisms: packages/layout/layouts/docs/research/workman.md Design rationale and criticisms: packages/layout/layouts/docs/research/workman.md
- **[Canary](https://github.com/Apsu/Canary)**, compared with Canary v1.0 (git tag) on 2026-12-21 (Windows, macOS, Linux; open-source, free).
  - [Releases](https://github.com/Apsu/Canary/releases): v1.0 with community OS builds
  - [Layouts Wiki entry](https://layouts.wiki/layouts/english/2022/canary/): Uniform statistics
  - Does better: It documents each rejected alternative in the README, which makes the design traceable.
  - Does better: It publishes a separate official form per board type (row-stagger with Angle Mod and ortholinear).
  - Deliberate difference: Canary is English only, while Ergopti targets French and English.
  - Deliberate difference: Canary was made by a community collaboration, while Ergopti has a single designer.
  - Design rationale and criticisms: packages/layout/layouts/docs/research/canary.md Design rationale and criticisms: packages/layout/layouts/docs/research/canary.md
- **[Engram](https://engram-layouts.xyz/)**, compared with Engram-en v2025.10.31 on 2026-12-21 (Windows, macOS, Linux, web, iOS, Android; open-source, free).
  - [Engram-en page](https://engram-layouts.xyz/engram-en)
  - [Zenodo archive](https://zenodo.org/records/22074579): Archived code and data
  - [Engram 2021](https://github.com/binarybottle/engram-2021): Original Engram v2.0
  - Does better: Its open pipeline runs from measured human typing preferences to a layout, with a peer-reviewed method.
  - Does better: It regenerates layouts for another language from the same preference data.
  - Deliberate difference: Engram is designed first for ortholinear boards, while Ergopti targets full ISO keyboards.
  - Deliberate difference: Engram has no French version, while Ergopti is French first.
  - Deliberate difference: Distributed through Keyman; the research did not list the platforms, so none is listed.
  - The former engram.dev domain now serves an online casino; never link it. Design rationale and criticisms: packages/layout/layouts/docs/research/engram.md Design rationale and criticisms: packages/layout/layouts/docs/research/engram.md
- **[Colemak Mod-DH](https://colemakmods.github.io/mod-dh/)**, compared with no version on 2026-12-21 (Windows, macOS, Linux, Android; public-domain, free).
  - Colemak with less center-column use.
  - [Typing effort model](https://colemakmods.github.io/mod-dh/model.html): Effort grid that justifies the mod
  - [Ergo mods](https://dreymar.colemak.org/ergo-mods.html): CurlAngle standard for row-stagger
  - Does better: It separates physical geometry (staggered, Angle-modded or matrix) from the letter assignment in its published variants.
  - Does better: It ships in xkeyboard-config and several firmware formats, so it is easy to install.
  - Does better: Variants for many keyboard shapes ship with Linux.
  - Deliberate difference: Colemak Mod-DH is English only, while Ergopti targets French and English.
  - Deliberate difference: Its effort model was written by its own author, who acknowledges the bias.
  - Deliberate difference: Ergopti covers French characters natively.
  - Design rationale and criticisms: packages/layout/layouts/docs/research/colemak-dh.md Design rationale and criticisms: packages/layout/layouts/docs/research/colemak-dh.md
- **[Graphite](https://github.com/rdavison/graphite-layout)**, compared with no version on 2026-12-21 (macOS; open-source, free).
  - [Layouts Wiki entry](https://layouts.wiki/layouts/english/2023/graphite/)
  - [Commit history](https://github.com/rdavison/graphite-layout/commits/main): Initial commit and macOS bundle
  - Does better: It publishes several analyzers' outputs side by side, a model for reproducible reference data.
  - Does better: It documents its known weak bigrams with suggested alternate fingerings.
  - Deliberate difference: Graphite is English only, while Ergopti targets French and English.
  - Deliberate difference: Graphite keeps QWERTY Shift pairs, while Ergopti uses its own AltGr symbol layer.
  - Deliberate difference: Only a macOS bundle is recorded in the research.
  - Design rationale and criticisms: packages/layout/layouts/docs/research/graphite.md Design rationale and criticisms: packages/layout/layouts/docs/research/graphite.md
- **[Hands Down](https://sites.google.com/alanreiser.com/handsdown)**, compared with no version on 2026-12-21 (keyboard firmware, macOS; open-source, free).
  - [QMK implementations](https://github.com/moutis/HandsDown): the repository itself is GPL-3.0
  - [Hands Down Neu](https://sites.google.com/alanreiser.com/handsdown/home/hands-down-neu): Recommended family
  - [More Variations](https://sites.google.com/alanreiser.com/handsdown/home/more-variations): Proposed French combos
  - Does better: It uses firmware combos and Adaptive Keys to remove the SFBs left after the letter layout is fixed.
  - Does better: It reduces pinky load from modifiers with home-row modifiers on a 34-key split board.
  - Deliberate difference: Hands Down's full benefit needs programmable firmware, while Ergopti works as an OS-level layout.
  - Deliberate difference: Hands Down is English first, while Ergopti is French first.
  - Deliberate difference: Firmware is listed as the official form; the OS bundles are not detailed per system in the research.
  - Design rationale and criticisms: packages/layout/layouts/docs/research/hands-down.md Design rationale and criticisms: packages/layout/layouts/docs/research/hands-down.md
- **[Halmak](https://github.com/MadRabbit/halmak)**, compared with Halmak 2.2 on 2026-12-21 (macOS, Linux, Android; open-source, free).
  - [keyboard-genetics](https://github.com/MadRabbit/keyboard-genetics): Generator that produced it
  - [Layouts Wiki entry](https://layouts.wiki/layouts/english/2010s/halmak/)
  - Does better: It has the lowest finger travel of 36 layouts in The Typing Cat comparison, 69.2 m.
  - Deliberate difference: Halmak's fitness ignores rolls, redirects and skipgrams, while Ergopti scores them.
  - Deliberate difference: Halmak breaks the left-hand shortcuts, which Ergopti keeps.
  - Design rationale and criticisms: packages/layout/layouts/docs/research/halmak.md Design rationale and criticisms: packages/layout/layouts/docs/research/halmak.md
- **[Bépo 1.1 (AFNOR NF Z71-300)](https://bepo.fr/wiki/Version_1.1)**, compared with Bépo 1.1 (AFNOR NF Z71-300) 1.1rc2 on 2026-12-21 (Windows, Linux; license not stated).
  - Bépo 1.1, part of the French standard NF Z71-300.
  - Does better: Built into Windows 11 and Linux: no driver needed there.
  - Deliberate difference: Ergopti needs its own driver on each system.
- **[AZERTY (French traditional)](https://en.wikipedia.org/wiki/AZERTY)**, compared with no version found on 2026-12-21 (Windows, macOS, Linux; license not stated).
  - The French default.
  - Does better: Already on every keyboard and computer in France: nothing to learn or install.
  - Deliberate difference: Ergopti is designed for comfort; the generated metrics show the difference in same-finger bigrams and travel.
- **[AZERTY AFNOR (NF Z71-300)](https://norme-azerty.fr/)**, compared with AZERTY AFNOR (NF Z71-300) NF Z71-300 on 2026-12-21 (Windows, macOS, Linux; license not stated).
  - The improved AZERTY of the French standard.
  - [AFNOR press kit](https://normalisation.afnor.org/wp-content/uploads/2019/04/dp_clavier-fr.pdf): Publication date and scope
  - [2017 draft for public inquiry](https://lafibre.info/images/doc/201706_afnor_nouveau_clavier_NF_Z_71-300.pdf): Optimization method annex
  - Does better: Letters and digits stay in place, so switching costs almost nothing; built into Windows 11 and Linux.
  - Does better: It is an official French standard, so it carries institutional legitimacy and vendor recognition that Ergopti lacks.
  - Does better: It keeps every AZERTY letter in place, so learning it costs almost nothing for AZERTY typists.
  - Deliberate difference: Ergopti changes the letters to reduce effort, which takes relearning.
  - Deliberate difference: AZERTY AFNOR does not move letters, while Ergopti reorganizes all letters to cut same-finger bigrams.
  - Deliberate difference: Accented capitals still need AltGr+Shift, while Ergopti gives direct French accented letters.
  - Design rationale and criticisms: packages/layout/layouts/docs/research/azerty-afnor.md
- **[QWERTY (US)](https://en.wikipedia.org/wiki/QWERTY)**, compared with no version found on 2026-12-21 (Windows, macOS, Linux; license not stated).
  - The global reference.
  - Does better: Universal, and assumed by shortcuts and programming documentation.
  - Deliberate difference: Ergopti types French natively and keeps shortcuts on the left hand.
- **[QWERTY US-International](https://en.wikipedia.org/wiki/QWERTY)**, compared with no version found on 2026-12-21 (Windows, macOS, Linux; license not stated).
  - QWERTY with accents through dead keys.
  - Does better: No relearning for QWERTY typists, built into every system.
  - Deliberate difference: Ergopti types accented letters directly.
- **[QWERTY-Lafayette](https://qwerty-lafayette.org/)**, compared with QWERTY-Lafayette 0.9 on 2026-12-21 (Windows, macOS, Linux; open-source).
  - QWERTY adapted for French.
  - Does better: Keeps the QWERTY letters, with drivers for all three systems.
  - Deliberate difference: Ergopti reorganizes the letters for French and English comfort.
- **[Dvorak](https://en.wikipedia.org/wiki/Dvorak_keyboard_layout)**, compared with no version found on 2026-12-21 (Windows, macOS, Linux; license not stated).
  - The oldest ergonomic alternative.
  - [US patent 2,040,248](https://patents.google.com/patent/US2040248): Original 1932 filing
  - [The Fable of the Keys](https://ideas.repec.org/a/ucp/jlawec/v33y1990i1p1-25.html): Main critique of its evidence
  - Does better: Standardized by ANSI and built into every system.
  - Does better: It is an ANSI standard with decades of history and wide recognition.
  - Deliberate difference: Ergopti is designed for French and keeps common shortcuts in reach.
  - Deliberate difference: Dvorak is English only, while Ergopti targets French and English.
  - Deliberate difference: Dvorak buys high alternation at the cost of few rolls, while Ergopti maximizes rolls without sacrificing alternation.
  - Deliberate difference: The research did not cover which systems ship it, so no platform is listed.
  - Design rationale and criticisms: packages/layout/layouts/docs/research/dvorak.md
- **[Neo 2](https://neo-layout.org/)**, compared with Neo 2 2 on 2026-12-21 (Windows, macOS, Linux; license not stated).
- **[Arensito](https://pvv.ntnu.no/~hakonhal/main.cgi/keyboard)**, compared with no version found on 2026-12-21 (Linux; license not stated, free).
  - [Development history](https://www.pvv.ntnu.no/~hakonhal/main.cgi/keyboard/arensito_devel)
  - [Comparison applet](https://pvv.ntnu.no/~hakonhal/main.cgi/keyboard/compare): Author's distance comparison
  - Does better: It optimizes the programming-symbol layer as its own problem with its own code corpus, placing symbols by what follows them.
  - Deliberate difference: Arensito needs a contoured keyboard with thumb clusters, while Ergopti targets ordinary ISO keyboards.
  - Deliberate difference: Linux is listed because the author ships an xmodmap file; no other driver was found.
  - Design rationale and criticisms: packages/layout/layouts/docs/research/arensito.md
- **[Gallium](https://github.com/GalileoBlues/Gallium)**, compared with no version found on 2026-12-21 (Windows, macOS, Linux; license not stated, free).
  - [Layouts Wiki entry](https://layouts.wiki/layouts/english/2023/gallium/): Uniform statistics
  - [Kanata configuration](https://raw.githubusercontent.com/GalileoBlues/Gallium/main/Kanata/Gallium.cfg)
  - Does better: It offers official column-stagger and row-stagger variants, a pattern that serves both laptops and split keyboards.
  - Deliberate difference: Gallium is English only, while Ergopti targets French and English.
  - Deliberate difference: Gallium puts more work on pinky and ring fingers than Colemak, per its README.
  - Design rationale and criticisms: packages/layout/layouts/docs/research/gallium.md
- **[Maltron letter layout](https://maltron.com/the-maltron-letter-layout-advantage.html)**, compared with no version found on 2026-12-21 (keyboard firmware; license not stated, sold with PCD Maltron keyboards).
  - [Malt 1977 paper, p. 6:7](https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_007.pdf): Comparison tables with Dvorak
  - [Maltron history](https://www.maltron.com/maltron-history.html)
  - Does better: It was designed together with its own contoured keyboard, so layout and hardware match.
  - Does better: Its 1977 paper is a rare primary source with explicit requirements and full comparison tables.
  - Deliberate difference: Maltron needs a thumb E key, while Ergopti works on standard ISO keyboards.
  - Design rationale and criticisms: packages/layout/layouts/docs/research/maltron.md

<!-- competitors:end -->

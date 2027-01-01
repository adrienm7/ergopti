<!-- packages/analysis/analyzer/README.md -->

# @ergopti/analyzer

Score a keyboard layout on any text: same-finger bigrams, finger load, rolls, distances and one overall mark beside QWERTY.

Compare layouts, or see what moving a key changes, in Node or in a page, with no dependency. The engine reads the
text once into n-gram counts, then maps those counts onto each layout, so a hundred layouts take well under a
second. It knows several keyboards (row-staggered, ortholinear, split), dead keys and AltGr.

```sh
npm install @ergopti/analyzer
```

<!-- example -->

```js
import { analyse, layoutFromRows, libraryLayouts, ngramsFromText } from '@ergopti/analyzer';

const text = 'The quick brown fox jumps over the lazy dog, then the others follow it there.';
const ngrams = ngramsFromText(text);

// Two layouts come with the package; yours is a table of keys and characters.
const layouts = libraryLayouts();
const [qwerty] = layouts;
const mine = layoutFromRows({
	id: 'mine',
	name: 'QWERTY with E and K swapped',
	rows: { ...qwerty.rows, KeyE: ['k', 'K', null, null], KeyK: ['e', 'E', null, null] }
});

for (const layout of [...layouts, mine]) {
	const { metrics, score } = analyse(layout, ngrams);
	console.log(
		`${layout.name}: ${metrics.sfb.toFixed(1)} % same-finger bigrams, mark ${Math.round(score.mark)}`
	);
}
```

It prints:

```text
QWERTY (US): 12.5 % same-finger bigrams, mark 100
Ergopti: 0.0 % same-finger bigrams, mark 186
QWERTY with E and K swapped: 14.6 % same-finger bigrams, mark 85
```

One sentence is only an example: compare layouts on a long text in the language you type. QWERTY always has the
mark 100 and higher is better. The mark depends on weights you can change
([how each metric is defined](docs/layout-analysis.md)); it is a help to compare, not a truth.

The package holds two layouts, QWERTY and Ergopti. The hundreds of others that the
[Lab](https://ergopti.fr) compares belong to their authors and are not in it: describe the ones you need with
`layoutFromRows`.

The 0.x versions may still change their API; the [changelog](CHANGELOG.md) says how. The package comes from
[Ergopti](https://github.com/adrienm7/ergopti), an ergonomic layout and its apps.

## Purpose

One engine scores a layout on a corpus for the `/lab/comparer` page of the
site and the Lab window of the app (Windows, macOS and Linux: the
same shared WebView page on every system). The design, the metrics and their
sources are in [packages/analysis/analyzer/docs/layout-analysis.md](docs/layout-analysis.md).
The corpora come from the corpus module and the key geometry from the app's
keycode tables; the optimizer (`@ergopti/optimizer`) searches layouts under
this engine's score.

The app and the site still read these files from
the `layout_analysis/` folder of the app's shared UI tree: that folder is a generated
mount of `src/common/`, `src/web/` and `_generated/` (manifest/paths.json
`mounts`, restructure plan section 9.12). Edit the files here, never the
mount; `npm run gen` and the pre-commit hook rewrite it.

## Public API

The public entry is `src/common/analysis_engine.js`, a classic script that
defines the global `LAYOUT_ANALYSIS` (no DOM, no fetch). Load
`_generated/analysis_data.js` first: it defines `LAYOUT_ANALYSIS_DATA`, the
fingers, keyboards, default weights and layout library the engine reads.
`src/common/` also holds the other pure scripts (`analyser_scores.js`,
`layout_formats.js`, `readers/pdf_text.js`, `shortcut_typing/shortcut_typing.js`);
`src/web/` holds the comparer page and the panels the Lab window embeds.
On npm, the engine and
its data without the layout library are one ES module, `dist/index.mjs`, whose
named exports are the members of `LAYOUT_ANALYSIS`.
Their relative links to the app's shared UI helpers (`../i18n.js`,
`../theme.css`) resolve in the mount.

## Data

`catalog/common/` holds the hand-edited JSON the codegen reads:
`analysis_model.json` (fingers, home keys, keyboards, form factors),
`score_weights.json` (the default weights of the global score),
`layout_library.json` (the imported layouts and the files left out),
`layout_credits.json`, `sources.json` (the references behind each metric),
`corpora.json`, `board_geometries.json`, `analyser_models.json` and
`keycraft_reference.json`. `npm run codegen:layout-analysis-data:js` writes
`_generated/analysis_data.js` and one `_generated/corpus_<id>.js` per
built-in corpus; `npm run codegen:hotstring-catalogue:js` writes
`_generated/hotstring_catalogue.js`.

[docs/research/](docs/research/README.md) holds the metric definitions of other
analyzers and the features they have and we lack.

## Tests

Run the module's tests from the repository root:

```sh
npm run test:layout-analysis-engine
```

The engine's tests and their hand-computed vectors still live under
`tools/test/` and the app's `common/tests/corpus/layout_analysis/`; the
comparer page has `npm run test:layout-comparer-page`. They need only Node
on every platform.

## How to add…

- A metric: compute it in `src/common/analysis_engine.js`, give it a source in
  `catalog/common/sources.json`, then run `npm run gen`.
- A layout to the library: add it to `catalog/common/layout_library.json`
  (or rerun the importer of its collection under `tools/build/`), then run
  `npm run gen`.
- A default weight: change `catalog/common/score_weights.json`, then run
  `npm run gen`.

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/repository/codegen-competitors-readme.cjs`.

- **[Genkey](https://semilin.github.io/genkey/)**, compared with genkey v1.2.1 (git tag) on 2026-12-21 (Windows, macOS, Linux; open-source, free).
  - On the same MonkeyRacer text Colemak scores 1.53% SFB in cmini and 1.20% in genkey because of the denominator; a regression test must pin the tool commit, the corpus hash, the fingering and the denominator.
- **[Keyboard Layout Analyzer](https://patorjk.com/keyboard-layout-analyzer/)**, compared with web, no version on 2026-12-21 (web; open-source, free).
- **[Ergo-L](https://ergol.org/)**, compared with Ergo-L v1.0.0 on 2026-12-21 (Windows, macOS, Linux; open-source, free).
  Shared facts: [packages/layout/layouts](../../layout/layouts/competitors.json).
  - [Presentation](https://ergol.org/presentation/): SFU tables and design goals
  - [Analysis article](https://ergol.org/articles/analyse_et_optimisation/): Method and analyzer critique
  - [Repository](https://github.com/Nuclear-Squid/ergol): Source, corpus and analyzer
  - Does better: The only analyzer found that models French dead keys, which matters for Ergopti's accented letters.
- **[cmini](https://github.com/Apsu/cmini)**, compared with cmini @0db088e (2026-08-23) on 2026-12-21 (hosted service; open-source, free).
  - Does better: The analyzer the AKL community quotes on Discord, with 18 pre-built corpora.
- **[Oxeylyzer](https://github.com/O-X-E-Y/oxeylyzer)**, compared with Oxeylyzer v0.2.0 (git tag) on 2026-12-21 (Windows, macOS, Linux; open-source, free).
- **[KLA, SteveP’s version](https://stevep99.github.io/keyboard-layout-analyzer/)**, compared with web, no version on 2026-12-23 (web; license not stated, free).
- **[KLAnext](https://klanext.keyboard-design.com/)**, compared with KLAnext v0.06 on 2026-12-23 (web; proprietary, free).
- **[KLA, Spray’s version](https://nsuspray.github.io/keyboard-layout-analyzer/)**, compared with web, no version on 2026-12-23 (web; license not stated, free).
- **[Ergo-L analyzer](https://ergol.org/stats/)**, compared with web, no version on 2026-12-23 (web; license not stated, free).
- **[Cyanophage playground](https://cyanophage.github.io/playground.html)**, compared with web, no version on 2026-12-23 (web; license not stated, free).
- **[Oxey’s Layout Playground](https://oxey.dev/playground)**, compared with web, no version on 2026-12-23 (web; license not stated, free).
- **[Layouts Wiki playground](https://layouts.wiki/playground/)**, compared with web, no version on 2026-12-23 (web; license not stated, free).
- **[Alt Alpha](https://altalpha.timvink.nl/)**, compared with web, no version on 2026-12-23 (web; license not stated, free).
- **[LayerBench](https://layerbench.github.io/)**, compared with web, no version on 2026-12-23 (web; open-source, free).
- **[Colemak-DH analysis tool](https://colemakmods.github.io/mod-dh/analyze.html)**, compared with web, no version on 2026-12-23 (web; license not stated, free).
- **[Keysolve](https://github.com/GalileoBlues/keysolve-web)**, compared with no version found on 2026-11-19 (web; open-source, free).
- **[trialyzer](https://github.com/samuelxyz/trialyzer)**, compared with trialyzer @1e70d55 (2023-06) on 2026-11-14 (Windows, macOS, Linux; open-source, free).
- **[keymui](https://github.com/semilin/keymui)**, compared with keymui @2f8d518 on 2026-11-19 (Windows, macOS, Linux; open-source, free).
- **[keycraft](https://github.com/rbscholtus/keycraft)**, compared with no version found on 2026-11-19 (Windows, macOS, Linux; open-source, free).
- **[perky](https://github.com/csmclaren/perky)**, compared with no version found on 2026-11-19 (Windows, macOS, Linux; open-source, free).
- **[klayan](https://github.com/Lysquid/klayan)**, compared with no version found on 2026-11-19 (Windows, macOS, Linux; open-source, free).

<!-- competitors:end -->

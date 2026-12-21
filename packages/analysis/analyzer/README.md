<!-- packages/analysis/analyzer/README.md -->

# @ergopti/analyzer

Measures a keyboard layout on character n-gram counts (same-finger bigrams,
distances, rolls, scores) for the Lab and the site comparer.

## Purpose

One engine scores a layout on a corpus for the `/lab/comparer` page of the
site and the Lab window of the app (Windows, macOS and Linux: the
same shared WebView page on every system). The design, the metrics and their
sources are in [docs/design/layout-analysis.md](../../../docs/design/layout-analysis.md).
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
`layout_formats.js`, `pdf_text.js`, `shortcut_typing/shortcut_typing.js`);
`src/web/` holds the comparer page and the panels the Lab window embeds.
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

## Tests

Run the module's tests from the repository root:

```sh
npm run test:layout-analysis-engine
```

The engine's tests and their hand-computed vectors still live under
`tools/test/` and the app's `_shared/tests/corpus/layout_analysis/`; the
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
run `node tools/codegen/codegen-competitors-readme.cjs`.

- **[Genkey](https://semilin.github.io/genkey/)**, compared with genkey v1.2.1 (git tag) on 2026-12-21 (Windows, macOS, Linux; open-source, free).
- **[Keyboard Layout Analyzer](https://patorjk.com/keyboard-layout-analyzer/)**, compared with web, no version on 2026-12-21 (web; open-source, free).

<!-- competitors:end -->

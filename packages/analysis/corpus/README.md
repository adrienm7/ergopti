<!-- packages/analysis/corpus/README.md -->

# @ergopti/corpus

The text corpus the layout analysis counts: texts, word frequency lists and count tables per language, with their licence register.

## Purpose

The corpus is the data every layout analysis counts: the Lab's Comparer,
Studio and Optimizer, the site's benchmarks, the app's Lab and the
dictionary layer's word lists all read it. It holds texts, word frequency
lists and count tables, each with its source and licence. Counting and
scoring belong to the analysis engine; the list of built-in corpora shown to
the user (`_shared/layouts/data/analysis/corpora.json`) and the generated
tables (`tools/codegen/codegen-layout-analysis-data-js.cjs`) stay with the
Lab.

The site publishes the folder at the URL `corpus/`, and the apps download a
Studio corpus text from the parent of this folder on GitHub, so a file's path
below this folder is also its public URL below `corpus/`. The URLs of the
layout before the module template (`corpus/original/fr/…`,
`corpus/frequency/…`, `corpus/register.json`) are still served from the new
places through the public map of `manifest/paths.json`.

## Public API

The public entry is `src/common/index.js`. It exports where the data lives,
so a consumer never spells the layout: `CATALOG_DIR`, `COMMON_DIR`,
`LANGUAGES_DIR`, `LANGUAGES` (the language folder names), `languageDir(name)`
(refuses an unknown language), `REGISTER_PATH`, `TEXT_SOURCES_PATH`,
`COUNT_TABLE_SOURCES_PATH` and `CODE_DIR`. Repository tools read the same
folders through the `corpus`, `corpus.common` and `corpus.languages` ids of
`manifest/paths.json`.

`src/common/conversion_corpus.py` is the Python script the site offers for
download, which rewrites a folder of texts for Ergopti+ shortcuts.

## Data

- `catalog/languages/<language>/original/`: the texts of one language
  (`french`, `english`, `german`, `spanish`, `italian`).
- `catalog/languages/<language>/frequency/<source>/`: word frequency lists
  (« word count » lines) and count tables (format `ergopti-count-table`) of
  one language, one folder per source (`leipzig`, `google_books`, `tatoeba`,
  `opensubtitles_2018`, …); `dutch` and `portuguese` have only these.
- `catalog/common/code/`: the code texts, which have no natural language.
- `catalog/common/register.json`: the licence register, one entry per file
  above, keyed by its path below this folder. The layout analysis codegen
  refuses a file with no entry and an entry with no file.
- `catalog/common/text_sources.json` and
  `catalog/common/count_table_sources.json`: the SHA-256 pins the importers
  (`tools/build/import-corpus-texts.cjs`, `tools/build/import-count-tables.cjs`)
  check before they write a text or a count table.

## Tests

Run the module's tests from the repository root:

```sh
npm test --workspace @ergopti/corpus
```

`tests/common/unit/` holds the entry's tests, which need only Node on every
platform. The format and provenance gates stay with the tools that read the
data: `node tools/test/test-corpus-count-tables.cjs`,
`node tools/test/test-corpus-text-sources.cjs` and the layout analysis
codegen (`npm run gen`).

## How to add…

- A text: put it in `catalog/languages/<language>/original/` (or
  `catalog/common/code/` for code), add its entry to
  `catalog/common/register.json` with its source, licence, attribution and
  status, then list it in `corpora.json` and run `npm run gen`.
- A Project Gutenberg or Wikisource text: pin it in
  `catalog/common/text_sources.json` and run
  `node tools/build/import-corpus-texts.cjs --only <output>`.
- A count table: pin its archive in `catalog/common/count_table_sources.json`,
  with its output in `catalog/languages/<language>/frequency/<source>/`, and
  run `node tools/build/import-count-tables.cjs`.
- A language: create `catalog/languages/<language>/` and add its name to
  `LANGUAGES` in `src/common/index.js`.

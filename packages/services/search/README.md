<!-- packages/services/search/README.md -->

# @ergopti/search

Finds what someone means in a list of entries, with their own words, their slips and their complaints, and says why each
one answers.

« vibraiton » finds _Vibration_, « ça corrige trop » finds _Autocorrect_ when that entry says so, and a question the list
cannot answer gives a result marked as a « maybe » instead of a confident mistake. No dependency, no request, no model.

```sh
npm install @ergopti/search
```

<!-- example -->

```js
import { createIndex } from '@ergopti/search';

const index = createIndex([
	{ id: 'sound', language: 'en', title: 'Key sounds', synonyms: ['clicking noise', 'too loud'] },
	{ id: 'size', language: 'en', title: 'Height of the keys', synonyms: ['keys too small'] }
]);
for (const { id, sure, reasons } of index.search('stop the cliking noise'))
	console.log(id, sure, reasons.map(({ word, kind }) => `${word}: ${kind}`).join(', '));
```

It prints:

```text
sound true cliking: synonym, noise: synonym
```

## Purpose

One search for every list of the project, in three ports that give the same answers: JavaScript (the pages of the
computers, the site, npm), Java (Android) and Swift (iOS). It knows nothing of settings, phones or keyboards: the caller
gives the entries. It leaves the drawing of the results to the caller, and the full text of long pages to Pagefind.

It looks at words in this order: the same word, the same root, its beginning, the same sound, then a slip (one letter up
to seven, two from eight), where a key beside the right one counts for half when the caller gives the neighbors of the
layout. Case, accents and ligatures never count. An entry is worth what its words together answer, and what its best
single text answers.

There are no word vectors, on purpose. Measured on the settings of the phones (116 questions kept aside, fastText and
ConceptNet Numberbatch, 64 numbers a word), they put no more right answers first over the synonyms, brought one or two
more into the first three, and would weigh about 2.6 MB a language under a share-alike license.

## Public API

- `createIndex(entries, { near, tuning })` reads the entries once. An entry is `{ id, title, language, description,
synonyms, keywords, section }`, the last four optional. `near` gives the letters around each letter of the layout in use.
  Make it when the search opens, not before.
- `index.search(query, { limit })` gives the best first: `id`, `language`, `score` (0 to 1), `sure`, `reasons` (each typed
  `word`, its `kind` among `word`, `start`, `stem`, `slip`, `synonym`, and the `field`), and `highlights` (the start and
  the end of each part of the title and of the description).
- `languages` lists those it has words for, and `split(text)` gives the words of a text as they are compared.

Two entries may share an `id`, one a language: the search then answers both languages, once each. Show a result that is not
`sure` as a « maybe »: it answers too little, or leaves a third of the words that count without an answer. Announce the count, and do not highlight by color alone: `mark` with a bold or underlined text.

On Android, `new SearchIndex(entries, near).search(query)` in `ergopti.search`; on iOS, `SearchIndex(entries, near:)` in
the Swift package `ErgoptiSearch`. A web view loads the four scripts of `src/common/` in the order `text.js`,
`words.js`, `entries.js`, `index.js` and calls `SEARCH_ENGINE.create(entries, { languages, tuning, near })`.

Long lists of short titles hold too. On one core of a server, with titles of three words among 3,300 different ones,
10,000 entries are read in about 90 ms and searched in about 4 ms, 30,000 in about 180 ms and 10 ms. An index is read
once: to add or remove an entry, make it again.

## Data

- `catalog/common/tuning.json`: what each kind of answer is worth.
- `catalog/common/languages/<code>.json`: for each of the 21 languages, the words that say nothing alone (`empty`), the
  `endings` with the least letters they leave (`root`), and the `sounds` of a word written as it is heard. French and
  English are measured; the others are held by the shared cases only.
- `_generated/`: the same for Java and Swift, written by `tools/build/gen-search-data.cjs` (`npm run gen`).

The synonyms belong to the caller: those of the settings of the phones are in
`packages/features/touch-keyboard/catalog/common/settings/search.json`.

## Tests

Run the module's tests from the repository root:

```sh
npm test --workspace @ergopti/search
npm run test:search-ports
npm run test:settings-search
```

`tests/common/unit/search_cases.json` holds the shared cases. `test:search-ports` replays them, and 430 questions, with
the Java engine and, where a Swift toolchain is, the Swift one: every score must be the same. `test:settings-search`
measures the search on the questions written for the settings of the phones and holds it to its floors.

## How to add…

- How to make a search find more: add what people say to the `synonyms` of the entry, then run
  `npm run test:settings-search -- --missed` for the settings. Never open the `*_held.json` questions: they are the proof.
- How to add a language: one file in `catalog/common/languages/`, one entry and one case in `search_cases.json`, then
  `npm run gen`.
- How to change a rule: the case first, then the three engines; `npm run test:search-ports` says where they part.

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/repository/codegen-competitors-readme.cjs`.

- **[MiniSearch](https://lucaong.github.io/minisearch/)**, compared with MiniSearch 7.3.0 on 2026-12-31 (web; open-source, free).
  - Does better: Indexes long documents, and adds or removes one without building the index again.
- **[Fuse.js](https://www.fusejs.io/)**, compared with Fuse.js 7.5.0 on 2026-12-31 (web; open-source, free).
  - Does better: Can search a single text without any index.
- **[FlexSearch](https://github.com/nextapps-de/flexsearch)**, compared with FlexSearch 0.8.212 on 2026-12-31 (web; open-source, free).
  - Does better: Is made for very large sets of documents, with workers and storage in a database.

<!-- competitors:end -->

<!-- packages/analysis/optimizer/README.md -->

# @ergopti/optimizer

Search for a better keyboard layout on your own texts.

It moves keys, scores each arrangement with [`@ergopti/analyzer`](https://www.npmjs.com/package/@ergopti/analyzer) and
keeps the best, within the limits you set: keys that must stay (the Ctrl + Z X C V shortcuts), letters only or
punctuation too, digits, the AltGr level. The same seed gives the same layout on every machine, in Node or in a Web
Worker.

```sh
npm install @ergopti/optimizer @ergopti/analyzer
```

<!-- example -->

```js
import * as analyzer from '@ergopti/analyzer';
import { incrementalObjective, problem, run } from '@ergopti/optimizer';

const text = 'The quick brown fox jumps over the lazy dog, then the others follow it there.';
const ngrams = analyzer.prepareNgrams(analyzer.ngramsFromText(text));

// Start from QWERTY; Z, X, C and V keep their place for the shortcuts.
const [qwerty] = analyzer.libraryLayouts();
const search = problem(analyzer, qwerty, { pinnedCodes: ['KeyZ', 'KeyX', 'KeyC', 'KeyV'] });
const { layout } = run(search, {
	objective: incrementalObjective(analyzer, ngrams),
	seed: 1,
	iterations: 2000,
	restarts: 1
});

for (const [name, candidate] of Object.entries({ QWERTY: qwerty, Found: layout })) {
	const { score } = analyzer.analyse(candidate, ngrams);
	console.log(`${name}: mark ${Math.round(score.mark)}`);
}
console.log(
	['KeyA', 'KeyS', 'KeyD', 'KeyF'].map((code) => layout.rows[code][0]).join(' '),
	'under the left hand'
);
```

It prints:

```text
QWERTY: mark 100
Found: mark 229
k r o l under the left hand
```

One sentence is only an example, and the search fits it too closely. Use a long text in the languages you type, and
several restarts. The result is the best arrangement for the analyzer's weights, not the best layout for everybody.

The 0.x versions may still change their API; the [changelog](CHANGELOG.md) says how. The package comes from
[Ergopti](https://github.com/adrienm7/ergopti), an ergonomic layout and its apps.

## Purpose

The optimizer runs a search over key swaps, scored by `@ergopti/analyzer`,
for the `/lab/optimiser` page of the site and the Lab window of the
app on Windows, macOS and Linux. Its design is in
[packages/analysis/optimizer/docs/layout-optimizer.md](docs/layout-optimizer.md).

The app and the site still read these files from
the `layout_optimizer/` folder of the app's shared UI tree: that folder is a generated
mount of `src/common/` and `src/web/` (manifest/paths.json `mounts`,
restructure plan section 9.12). Edit the files here, never the mount;
`npm run gen` and the pre-commit hook rewrite it.

## Public API

The public entry is `src/common/optimizer_core.js`, a classic script with no
DOM and no fetch: the search problem, its moves and its acceptance rule.
`src/web/` holds the page, its runner and the worker that loads the core
beside the analyzer's engine through the mounted relative paths.

## Data

None.

## Tests

Run the module's tests from the repository root:

```sh
npm run test:layout-optimizer
```

The search has `npm run test:layout-optimizer-search` and the page
`npm run test:layout-optimizer-page`; the tests still live under `tools/test/`.
They need only Node on every platform.

## How to add…

- A search move or constraint: change `src/common/optimizer_core.js` and its
  cases in `tools/test/test-layout-optimizer-search.cjs`, then run
  `npm run gen`.
- A control of the page: change `src/web/optimizer_page.js` and
  `src/web/index.html`, then run `npm run gen`.

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/repository/codegen-competitors-readme.cjs`.

- **[Genkey](https://semilin.github.io/genkey/)**, compared with genkey v1.2.1 (git tag) on 2026-12-21 (Windows, macOS, Linux; open-source, free).
  Shared facts: [packages/analysis/analyzer](../analyzer/competitors.json).
- **[Carpalx](https://mk.bcgsc.ca/carpalx/)**, compared with Carpalx 0.12 on 2026-12-21 (Windows, macOS, Linux; source-available, free).
  - [Download and requirements](https://mk.bcgsc.ca/carpalx/?download_carpalx): Perl requirements and layout files
  - Licensed CC BY-NC-SA 4.0; the latest code archive dates from 2015.
- **[Oxeylyzer](https://github.com/O-X-E-Y/oxeylyzer)**, compared with Oxeylyzer v0.2.0 (git tag) on 2026-12-21 (Windows, macOS, Linux; open-source, free).
  Shared facts: [packages/analysis/analyzer](../analyzer/competitors.json).
- **[Keyboard Layout Optimizer](https://dariogoetz.github.io/keyboard_layout_optimizer/)**, compared with web, no version on 2026-12-23 (web; open-source, free).
- **[Cyanophage optimizer](https://cyanophage.github.io/)**, compared with web, no version on 2026-12-23 (web; license not stated, free).
- **[AdNW optimizer (opt)](https://509.ch/opt.htm)**, compared with no version found on 2026-12-23 (Windows, macOS, Linux; open-source, free).
- **[keygen](https://github.com/xsznix/keygen)**, compared with keygen @37ae949 (2024-09) on 2026-11-14 (Windows, macOS, Linux; license not stated, free).
- **[GULAG](https://github.com/RusDoomer/GULAG)**, compared with no version found on 2026-11-19 (Windows, macOS, Linux; open-source, free).
- **[keyboard-genetics](https://github.com/MadRabbit/keyboard-genetics)**, compared with no version found on 2026-11-19 (Windows, macOS, Linux; license not stated, free).

<!-- competitors:end -->

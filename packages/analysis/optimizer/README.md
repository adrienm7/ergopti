<!-- packages/analysis/optimizer/README.md -->

# @ergopti/optimizer

Searches for better keyboard layouts by swapping keys under the analyzer's
score, for the Lab and the site optimizer page.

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
run `node tools/codegen/codegen-competitors-readme.cjs`.

- **[Genkey](https://semilin.github.io/genkey/)**, compared with genkey v1.2.1 (git tag) on 2026-12-21 (Windows, macOS, Linux; open-source, free).
  Shared facts: [packages/analysis/analyzer](../analyzer/competitors.json).
- **[Carpalx](https://mk.bcgsc.ca/carpalx/)**, compared with Carpalx 0.12 on 2026-12-21 (Windows, macOS, Linux; source-available, free).
  - [Download and requirements](https://mk.bcgsc.ca/carpalx/?download_carpalx): Perl requirements and layout files
  - Licensed CC BY-NC-SA 4.0; the latest code archive dates from 2015.

<!-- competitors:end -->

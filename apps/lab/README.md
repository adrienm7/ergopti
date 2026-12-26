<!-- apps/lab/README.md -->

# @ergopti/lab

Ergopti Lab, the layout workshop of the app window and of ergopti.fr/lab: it
assembles the editor, keyviz, the analyzer and the optimizer into the editor
page and the try-a-layout page.

## Purpose

The Lab is the layout editor page (`/lab` on the site, the Lab window of the
app on Windows, macOS and Linux: the same shared WebView page on every
system) and the try-a-layout page (`/lab/essayer`). It owns only the pages:
the editing and compiling code is `@ergopti/editor`, the scores
`@ergopti/analyzer` and the search `@ergopti/optimizer`.

The app and the site still read these pages from the `layout_editor/` and
`layout_try/` folders of the app's shared UI tree: each folder is a mount of
this app's `src/` folders, merged with the editor package's files
(manifest/paths.json `mounts`, restructure plan section 9.12). Edit the files
here, never the mount; `npm run gen` and the pre-commit hook rewrite it.

## Public API

The entry is `src/web/layout_editor/index.html`, which loads
`editor_page.js` (what a layer shows on the drawn keys is
`board_keys.js`) and, outside the app, `standalone.js`. The try page is
`src/web/layout_try/index.html` with `try_page.js`; its typing model
`src/common/layout_try/typing.js` is pure (no DOM). The pages load the app's
shared UI helpers (`../i18n.js`, `../theme.css`, `../host_bridge.js`) and the
packages' mounted scripts by relative path, which resolve in the mount.

## Data

The Lab has no data of its own: the pages read the generated tables of
`@ergopti/editor` and `@ergopti/analyzer` and the app's locales.

## Tests

Run the app's tests from the repository root:

```sh
npm run test:studio-try
npm run test:browser:studio-try
```

They still live under `tools/test/`; the browser test needs the Playwright
Chromium on every platform.

## How to add…

- A control of the editor page: change `src/web/layout_editor/index.html`
  and `editor_page.js`, then run `npm run gen`.
- A measure of the try page: change `src/common/layout_try/typing.js` and
  its cases in `tools/test/test-studio-try.cjs`, then run `npm run gen`.

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/repository/codegen-competitors-readme.cjs`.

- **[Keyboard Layout Analyzer](https://patorjk.com/keyboard-layout-analyzer/)**, compared with web, no version on 2026-12-21 (web; open-source, free).
  Shared facts: [packages/analysis/analyzer](../../packages/analysis/analyzer/competitors.json).

<!-- competitors:end -->

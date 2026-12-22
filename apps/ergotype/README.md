<!-- apps/ergotype/README.md -->

# @ergopti/ergotype

The typing trainer's page: drills, live measures and the layout's keyboard, for the site, the Lab and the app window.

## Purpose

Ergotype, the typing trainer (its name lives in `manifest/products.json`):
practise typing with any layout the Lab knows, installed or not. The site
frames it beside the Lab's tabs (`/lab/ergotype`); the app opens the same
page. It owns only the page: the engine is `@ergopti/ergotype-engine`, the
keyboard `@ergopti/keyviz`, the words per minute the metrics engine's, the
layouts and corpora the Lab's and the corpus module's.

Its research and screenshots sit beside it: the competitor review of 52
typing trainers, with the ideas taken and the backlog, in
[docs/competitor-review.md](docs/competitor-review.md), and the page's
screenshots in [docs/screenshots/](docs/screenshots/README.md).

## Public API

The entry is `src/web/index.html`, which loads the Lab's shared scripts, the
engine's scripts, keyviz's generated classic bundle (`KEYVIZ`) and `page.js`,
all classic scripts, since the macOS and Linux windows inline them. The Lab
tree serves it from the mount of `manifest/paths.json`; edit the files here,
never the mount.

The keyboard is the site's: keyviz in its classic look (keyviz's contrast
look under the accessibility menu's high contrast), keycaps with the
layout's name on the space bar, the next key marked; an AltGr character
shows its layer alone and a waiting dead key its outputs (the engine's
`board.js` writes those options).

## Data

None.

## Tests

Run the module's tests from the repository root:

```sh
npm run test:ergotype
npm run test:browser:ergotype
```

They live in this module: `tests/web/integration/` checks the page's
wiring on the real library, corpus and keyviz with Node, and
`tests/web/e2e/` drives the page in the Playwright Chromium, on every
platform.

## How to add…

- A setting: add its control to the page's markup in `src/web/page.js`, its
  label in every locale (i18n skill), and keep it in the page's stored
  preferences.

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/codegen-competitors-readme.cjs`.

- **[Monkeytype](https://monkeytype.com/)**, compared with web, no version (repo tag v26.50.0) on 2026-12-21 (web; open-source, free (donations)).
- **[Keybr](https://www.keybr.com/)**, compared with web, no version on 2026-12-21 (web; open-source, not stated on the pages read).
- **[10FastFingers](https://10fastfingers.com/)**, compared with web, no version on 2026-12-21 (web; proprietary, free).
- **[TypingClub](https://www.typingclub.com/)**, compared with web, no version on 2026-12-21 (web; proprietary, free for individuals and schools; optional paid School Edition).

<!-- competitors:end -->

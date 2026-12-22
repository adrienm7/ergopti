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
  - [numbers.ts](https://github.com/monkeytypegame/monkeytype/blob/master/packages/util/src/numbers.ts): wpm and consistency formulas
  - [stats.ts](https://github.com/monkeytypegame/monkeytype/blob/master/packages/event-log/src/stats.ts): Raw, accuracy and character statistics
  - [metadata.tsx](https://github.com/monkeytypegame/monkeytype/blob/master/frontend/src/ts/config/metadata.tsx): Error policies, composition display, layout emulation and opposite shift
  - [layouts.ts](https://github.com/monkeytypegame/monkeytype/blob/master/packages/schemas/src/layouts.ts): Layout list including Ergopti
  - Does better: Publishes exact definitions of speed, accuracy and consistency in its source.
  - Does better: Shows a pending dead-key composition on screen.
  - Does better: Has an opposite-shift drill.
  - Does better: Serves the test itself as its home page, so visitors can try it at once.
  - Does better: Runs leaderboards with server-side anti-cheat checks.
  - Deliberate difference: It is test-centric rather than lesson-centric.
  - Deliberate difference: About 240 layouts, including Ergopti, are added to a schema list by pull request, with no in-app editor.
- **[Keybr](https://www.keybr.com/)**, compared with web, no version on 2026-12-21 (web; open-source, not stated on the pages read).
  - [guided.ts](https://github.com/aradzie/keybr.com/blob/master/packages/keybr-lesson/lib/guided.ts): Letter unlock loop and focused key
  - [target.ts](https://github.com/aradzie/keybr.com/blob/master/packages/keybr-lesson/lib/target.ts): Confidence formula
  - [emulation.ts](https://github.com/aradzie/keybr.com/blob/master/packages/keybr-textinput-events/lib/emulation.ts): Forward and reverse layout emulation
  - [Custom keyboard guide](https://github.com/aradzie/keybr.com/blob/master/docs/custom_keyboard.md): Layout map format and dead keys
  - [Premium page issue](https://github.com/aradzie/keybr.com/issues/45): Existence of a premium tier
  - Does better: Offers reverse layout emulation for users whose keyboard or driver already remaps.
  - Does better: Distinguishes best and current confidence and focuses the weakest key.
  - Does better: Projects how many lessons remain per key.
  - Deliberate difference: It ships French layouts including Bépo, Ergo-L, Optimot and Ergopti.
  - Deliberate difference: Users report that emulation of French layouts such as Ergopti advanced the cursor only for the OS layout's keys.
- **[10FastFingers](https://10fastfingers.com/)**, compared with web, no version on 2026-12-21 (web; proprietary, free).
- **[TypingClub](https://www.typingclub.com/)**, compared with web, no version on 2026-12-21 (web; proprietary, free for individuals and schools; optional paid School Edition).
  - [Home page](https://www.typingclub.com/): Plans, languages, voice-over and editions
  - Deliberate difference: It targets schools and leads with student and school counts.
- **[Typing.com](https://www.typing.com/)**, compared with web, no version on 2026-12-21 (web; proprietary, Free, with a paid PLUS tier).
  - [Home page](https://www.typing.com/): Lessons, teacher reporting and interface languages
  - [PLUS](https://www.typing.com/plus): Paid tier
  - [Accessibility](https://typing.com/accessibility): VPAT and accessibility statement
  - Deliberate difference: It targets schools and leads with education scale figures and privacy certifications.
- **[Typelit](https://www.typelit.io/)**, compared with web, no version on 2026-12-21 (web; proprietary, free).
  - [Home page](https://www.typelit.io/): Books, ranks and subscription
  - Deliberate difference: It uses books as the hook and publishes a State of Typing report.
- **[Tap'Touche](https://taptouche.com/fr/)**, compared with web, no version on 2026-12-21 (web; proprietary, paid subscription).
  - [Bépo wiki learning page](https://bepo.fr/wiki/Apprentissage): AZERTY only, no custom layouts
  - Deliberate difference: It is a commercial French and English trainer tied to AZERTY.

<!-- competitors:end -->

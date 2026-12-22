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
  - The most popular open-source typing test.
  - [numbers.ts](https://github.com/monkeytypegame/monkeytype/blob/master/packages/util/src/numbers.ts): wpm and consistency formulas
  - [stats.ts](https://github.com/monkeytypegame/monkeytype/blob/master/packages/event-log/src/stats.ts): Raw, accuracy and character statistics
  - [metadata.tsx](https://github.com/monkeytypegame/monkeytype/blob/master/frontend/src/ts/config/metadata.tsx): Error policies, composition display, layout emulation and opposite shift
  - [layouts.ts](https://github.com/monkeytypegame/monkeytype/blob/master/packages/schemas/src/layouts.ts): Layout list including Ergopti
  - Does better: Publishes exact definitions of speed, accuracy and consistency in its source.
  - Does better: Shows a pending dead-key composition on screen.
  - Does better: Has an opposite-shift drill.
  - Does better: Serves the test itself as its home page, so visitors can try it at once.
  - Does better: Runs leaderboards with server-side anti-cheat checks.
  - Does better: A polished test with many modes and themes, a large community and leaderboards.
  - Does better: Many layouts and languages built in, {@layout} among them.
  - Deliberate difference: It is test-centric rather than lesson-centric.
  - Deliberate difference: About 240 layouts, including Ergopti, are added to a schema list by pull request, with no in-app editor.
  - Deliberate difference: Ergotype trains on the user's own layout and links to the project's layout analysis; Monkeytype is the better pure speed test.
- **[Keybr](https://www.keybr.com/)**, compared with web, no version on 2026-12-21 (web; open-source, not stated on the pages read).
  - The best-known adaptive trainer.
  - [guided.ts](https://github.com/aradzie/keybr.com/blob/master/packages/keybr-lesson/lib/guided.ts): Letter unlock loop and focused key
  - [target.ts](https://github.com/aradzie/keybr.com/blob/master/packages/keybr-lesson/lib/target.ts): Confidence formula
  - [emulation.ts](https://github.com/aradzie/keybr.com/blob/master/packages/keybr-textinput-events/lib/emulation.ts): Forward and reverse layout emulation
  - [Custom keyboard guide](https://github.com/aradzie/keybr.com/blob/master/docs/custom_keyboard.md): Layout map format and dead keys
  - [Premium page issue](https://github.com/aradzie/keybr.com/issues/45): Existence of a premium tier
  - Does better: Offers reverse layout emulation for users whose keyboard or driver already remaps.
  - Does better: Distinguishes best and current confidence and focuses the weakest key.
  - Does better: Projects how many lessons remain per key.
  - Does better: Mature adaptive lessons around the weakest keys, with detailed progress graphs.
  - Does better: Open source, with French alternative layouts built in, {@layout} among them.
  - Deliberate difference: It ships French layouts including Bépo, Ergo-L, Optimot and Ergopti.
  - Deliberate difference: Users report that emulation of French layouts such as Ergopti advanced the cursor only for the OS layout's keys.
  - Deliberate difference: Ergotype is part of the same project as the layout and the app, so lessons, layouts and statistics share one source.
- **[10FastFingers](https://10fastfingers.com/)**, compared with web, no version on 2026-12-21 (web; proprietary, free).
  - Quick word tests in many languages.
  - Does better: Fast one-minute tests and social competitions with rankings.
  - Deliberate difference: Ergotype focuses on learning a layout rather than measuring speed.
- **[TypingClub](https://www.typingclub.com/)**, compared with web, no version on 2026-12-21 (web; proprietary, free for individuals and schools; optional paid School Edition).
  - A structured, gamified curriculum.
  - [Home page](https://www.typingclub.com/): Plans, languages, voice-over and editions
  - Does better: Hundreds of guided lessons and strong classroom tooling.
  - Does better: French lesson series.
  - Deliberate difference: It targets schools and leads with student and school counts.
  - Deliberate difference: Ergotype supports alternative layouts such as Ergopti, Bépo or Ergo-L, which TypingClub does not offer.
- **[Typing.com](https://www.typing.com/)**, compared with web, no version on 2026-12-21 (web; proprietary, Free, with a paid PLUS tier).
  - A large classroom-oriented platform.
  - [Home page](https://www.typing.com/): Lessons, teacher reporting and interface languages
  - [PLUS](https://www.typing.com/plus): Paid tier
  - [Accessibility](https://typing.com/accessibility): VPAT and accessibility statement
  - Does better: Free teacher portal and real-time reporting for schools.
  - Deliberate difference: It targets schools and leads with education scale figures and privacy certifications.
  - Deliberate difference: Ergotype is open source with no account and supports alternative layouts.
- **[Typelit](https://www.typelit.io/)**, compared with web, no version on 2026-12-21 (web; proprietary, free).
  - Practice by typing whole novels.
  - [Home page](https://www.typelit.io/): Books, ranks and subscription
  - Does better: Long, engaging sessions on real literature.
  - Deliberate difference: It uses books as the hook and publishes a State of Typing report.
  - Deliberate difference: Ergotype targets layout learning with drills built from the layout and corpora.
- **[Tap'Touche](https://taptouche.com/fr/)**, compared with web, no version on 2026-12-21 (web; proprietary, paid subscription).
  - [Bépo wiki learning page](https://bepo.fr/wiki/Apprentissage): AZERTY only, no custom layouts
  - Deliberate difference: It is a commercial French and English trainer tied to AZERTY.
- **[Ratatype](https://www.ratatype.com)**, compared with web, no version on 2026-12-21 (web; licence not stated, Freemium: free with limits; paid unlimited access (Ratatype Plus) and paid ad removal).
  - A simple guided course for beginners.
  - Does better: Beginner-friendly course with certificates and classroom integration.
  - Deliberate difference: Ergotype supports alternative French layouts, not only AZERTY.
- **[TypeRacer](https://play.typeracer.com)**, compared with web, no version on 2026-12-21 (web; licence not stated, Freemium: free; Core $12/year (turns off ads); Premium $19/year).
  - The reference multiplayer typing race.
  - Does better: Live races with friends and a long-running community.
  - Deliberate difference: Ergotype is a learning tool rather than a racing game.
- **[Klavaro](https://klavaro.sourceforge.io)**, compared with no version found on 2026-12-21 (Windows, macOS, Linux; open-source, Free).
  - A free desktop tutor for any layout.
  - Does better: Offline desktop app with user-defined layouts.
  - Deliberate difference: Ergotype runs in the browser and knows the project's layouts without setup.
- **[GNU Typist (gtypist)](https://www.gnu.org/software/gtypist/)**, compared with no version found on 2026-12-21 (Windows, Linux; open-source, Free).
  - The GNU terminal typing tutor.
  - Does better: Lightweight, offline, with scriptable lessons.
  - Deliberate difference: Ergotype offers a graphical, adaptive experience.
- **[TIPP10](https://www.tipp10.com)**, compared with no version found on 2026-12-21 (web, Windows, macOS, Linux; open-source, Free).
  - A free trainer for browser and desktop.
  - Does better: Available both online and offline on all three systems.
  - Deliberate difference: Ergotype is tied to the project's layouts and analysis.
- **[KTouch](https://apps.kde.org/ktouch/)**, compared with no version found on 2026-12-21 (Linux; open-source, Free).
  - The KDE desktop tutor.
  - Does better: Course and layout editors, and a Bépo course included.
  - Deliberate difference: Ergotype runs in any browser on any system.
- **[Ngram Type](https://ranelpadon.github.io/ngram-type/)**, compared with web, no version on 2026-12-21 (web; licence not stated, Free).
  - Focused n-gram drills.
  - Does better: Simple, effective drills on frequent bigrams and trigrams with speed and accuracy gates.
  - Deliberate difference: Ergotype builds its drills from the project's corpora for the chosen layout.

<!-- competitors:end -->

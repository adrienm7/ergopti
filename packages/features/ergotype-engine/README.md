<!-- packages/features/ergotype-engine/README.md -->

# @ergopti/ergotype-engine

The typing trainer's engine: strokes of a layout, exercise drills on corpus frequencies, the strict or insert typing session and its measures.

## Purpose

The engine of Ergotype, the typing trainer (its name lives in
`manifest/products.json`). It turns a layout of the Lab's library into the
physical strokes of each character, writes the exercises (rows, hands,
fingers, bigrams, the most frequent words, passages of a text) from the
corpus module's frequencies, keeps a typing session (strict mode, where a
wrong key is refused, or insert mode, where it must be erased; a driver's
hotstring or repeat key replacing text within `REPLACE_MS` is no error) and
measures it. It is glue over existing modules and leaves to them:

- reading a key press through a layout: the Lab's « Essayer » typist
  (`layout_try/typing.js`), passed in by the caller;
- words per minute: the metrics engine's canon (`metrics_wpm.js`, the twin of
  `metrics.lua`), passed in by the caller;
- the word, bigram and character counts and the texts: the corpus module
  (through the Lab's `corpus_files.js`);
- drawing the keyboard: `@ergopti/keyviz` (this module only writes its model
  from library rows);
- the page: the Ergotype app (`apps/ergotype`).

## Public API

The browser loads the five classic scripts of `src/common/engine/`, each
defining one global: `TYPING_TRAINER_KEYS` (keys.js: `strokeIndex`,
`typableBy`, `emulatedInput`), `TYPING_TRAINER_DRILLS` (drills.js: `DRILLS`,
`allowedKeys`, `words`, `passage`, `seeded`), `TYPING_TRAINER_SESSION`
(session.js: `MODES`, `REPLACE_MS`, `create`), `TYPING_TRAINER_STATS` (stats.js: `measure`)
and `TYPING_TRAINER_BOARD` (board.js: `keyvizModel`, `marks`, `drawing`).
The Lab tree serves them through the mount of `manifest/paths.json`.

The Node entry is `src/common/index.js`: `load()` reads the same scripts into
one context and returns `{keys, drills, session, stats, board}`.

## Data

None. The frequencies and texts are the corpus module's; the layouts are the
Lab's library.

## Tests

Run the module's tests from the repository root:

```sh
npm test --workspace @ergopti/ergotype-engine
```

`tests/common/unit/` tests the session, the statistics and the drills on
synthetic data with Node only, on every platform. The Ergotype app's
integration test (`test-ergotype.cjs`) replays the engine on the real
library, corpus and keyviz.

## How to add…

- A drill: add its id to `DRILLS` in `src/common/engine/drills.js` (and its
  key restriction to `allowedKeys` when it keeps to some keys), then its
  `typing_trainer.drill.<id>` label in every locale (i18n skill).
- A language: add its frequency corpus to `LANGUAGE_CORPORA` in the app's
  page and its `typing_trainer.language.<id>` label; the mix weighs it.

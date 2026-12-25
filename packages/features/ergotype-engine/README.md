<!-- packages/features/ergotype-engine/README.md -->

# @ergopti/ergotype-engine

The engine of a typing trainer, without its page.

- **Drills**: words, letter pairs, rows, hands or fingers, drawn from the frequencies you give, or passages of a text.
- **Session**: strict (a wrong key is refused) or insert (it must be erased), with accents, case, apostrophes and
  no-break spaces as strict as you want. A text expander that corrects while you type counts no error.
- **Statistics**: speed, raw speed, accuracy and the characters missed most.
- **Board**: the next key to strike, as a model for `@ergopti/keyviz`.

It has no DOM, no timer and no dependency, and every call takes its time, so a test replays a session exactly.

```sh
npm install @ergopti/ergotype-engine
```

<!-- example -->

```js
import { drills, session, stats } from '@ergopti/ergotype-engine';

// An exercise from word frequencies; the same seed gives the same text.
const text = drills.words({
	drill: 'words_100',
	languages: [
		{
			id: 'english',
			weight: 1,
			words: [
				['the', 50],
				['and', 30],
				['typing', 5]
			]
		}
	],
	typable: () => true,
	random: drills.seeded(7),
	count: 6
});
console.log(text);

// Typed at one key every 200 ms, with one mistake that strict mode refuses.
const run = session.create('the end');
let now = 0;
for (const key of 'thre end') run.type(key, (now += 200));

/** @param {number} characters @param {number} ms */
const wpm = (characters, ms) => (ms > 0 ? characters / 5 / (ms / 60_000) : 0);
const result = stats.measure(run.snapshot(), now, { computeWpmFromEvents: wpm });
console.log(`${Math.round(result.wpm)} words per minute, ${Math.round(result.accuracy)} % right`);
```

It prints:

```text
the typing and the typing the
60 words per minute, 88 % right
```

The 0.x versions may still change their API; the [changelog](CHANGELOG.md) says how. The package comes from
[Ergopti](https://github.com/adrienm7/ergopti), an ergonomic layout and its apps.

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
one context and returns `{keys, drills, session, stats, board}`. npm receives the
same five as one ES module, under the same names.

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

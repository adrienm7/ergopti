<!-- packages/features/dictionary/README.md -->

# @ergopti/dictionary

Word lists of seven languages, to check, complete and predict words offline.

- **Seven languages**: French, English, German, Spanish, Italian, Portuguese and Dutch, 80,000 to 230,000 words each.
- **Ranked**: how frequent a word is, so the first answer is the likely one.
- **Accents**: `etait` finds `était`.
- **In context**: the words that usually follow the last one or two.

It runs in Node, without a dependency or a request. The code is under the MIT license; **the words are under
CC BY-SA 4.0**: give the credit of `listLanguages()`, and publish what you make of the lists under the same license.

```sh
npm install @ergopti/dictionary
```

<!-- example -->

```js
import { listLanguages, openDictionary } from '@ergopti/dictionary';

console.log(listLanguages().find(({ code }) => code === 'fr')?.license);

const french = openDictionary('fr');
console.log(french.has('bonjour'), french.has('bonjuor'));
console.log(french.accents('etait').join(' '));
console.log(french.complete('probl', 2).join(' '));
console.log(french.next(['je', 'ne'], 3).join(' '));
```

It prints:

```text
CC-BY-SA-4.0
true false
était
problème problèmes
peux suis sais
```

The 0.x versions may still change their API; the [changelog](CHANGELOG.md) says how. The package comes from
[Ergopti](https://github.com/adrienm7/ergopti), an ergonomic layout and its apps.

## Purpose

The dictionary is the third text layer of the application, behind the
hand-written hotstrings and before the AI predictions. It corrects a finished
word from the words before it, offers how the word being typed ends, and learns
the user's own words. It never changes a word that exists in a language
the user types. The correction is on by default, in the languages of the computer. The design
page (`{ergoptia.docs}/design/dictionary-autocorrect.md`) gives the rules, the
sources of the words and the measures.

The drivers still load these files from the app tree, under `dictionary/` of the
shared and per-driver folders: each is a generated mount of this package
(manifest/paths.json `mounts`, restructure plan section 9.12), byte-identical,
so the Lua module names, the AutoHotkey includes and the bundles are unchanged.
Edit the files here, never a mount; `npm run gen` and the pre-commit hook rewrite
it. The menu rows stay in the application, with the menu.

## Public API

The computers run the phones' engine (`src/common/engine/words/`, held to
Android's cases) through its owner, `src/common/engine/word_owner.lua`: it
downloads and loads the words of the languages written, and answers nothing until
they are all here. macOS and Linux run it in their own Lua; Windows runs it in a
small program of its own and asks it through a named pipe
(`src/windows/engine/words_host.ahk`). The public entry,
`src/common/engine/init.lua`, gives the languages with words and the excluded
applications. `src/<os>/engine/` also holds each driver's layer, which decides
when the engine is asked: after the hotstrings, outside the applications where
the user wants nothing corrected.

`src/android/engine/` is the Android engine, in plain Java 8 with no Android call.
`WordEngine` predicts the next word, completes and corrects from the words before the cursor;
`UserWords` holds what the user's own typing teaches, on the device only. The caller never gives
it a password field. It asks from a thread of its own, never from the one that draws the keys.

npm receives `src/node/index.js` and the word lists, without the engines:

- `listLanguages()`: each language with its `code`, `title`, number of `words`, `license`, `credit` and
  `contextCredit`.
- `openDictionary(code)`: `has(word)`, `frequency(word)`, `accents(word)`, `complete(start, limit)` and
  `next(before, limit)`. The English list has no word of one letter.

## Data

- `catalog/common/constants.toml`: the thresholds of the build, how much the
  computers correct and how a correction is counted.
- `catalog/common/limits.json`: the score of all the words of a language in the word engine of the phones; a generator
  writes it for Java and Swift.
- `catalog/common/charset.txt`: the letters, their capitals and their base form.
- `catalog/common/excluded_apps.json`: where the layer stays silent.
- `catalog/common/dictionaries/`: the word lists with their sources, licenses and
  notices, which no computer ships: the word files of a release are built from
  them. `node tools/build/generators/build-dictionaries.cjs` writes `fr.txt` and `en.txt`;
  never edit them by hand.

- `catalog/languages/context.toml`: how words are ranked in context, and the strengths the user
  chooses from. `context_sources.json` pins the sentences and states their license.
- `catalog/languages/<language>/context.txt`: the words that follow one or two others, written by
  `node tools/build/generators/build-word-context.cjs --inputs <folder>`; never edit it.
  `never_suggested.txt` beside it lists the coarse words, which an application may hide.

These are not mounted in the desktop applications.

## Tests

Run the module's test from the repository root:

```sh
npm run test:dictionaries
```

It rebuilds the lists and refuses a changed byte. `npm run test:word-context` (needs a JDK)
compiles the Java engine, replays `tests/android/unit/context.cases.json` and measures the quality
on sentences the data never learned from, against the floors of `context_quality.json`. `tests/common/unit/` holds the
vectors every driver replays; each driver's own tests still live in its `tests/`
folder and run on its own system.

## How to add…

- A language: add its source and license to
  `catalog/common/dictionaries/sources.json`, teach
  `tools/build/generators/build-dictionaries.cjs` to read it, then rebuild.
- A rule: change `src/android/engine/` first, then `src/common/engine/words/` and
  `src/ios/engine/`, with its cases in `tests/android/unit/context.cases.json`.

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/repository/codegen-competitors-readme.cjs`.

- **[aText](https://www.trankynam.com/atext/)**, compared with aText 3.21 (macOS), 1.41 (Windows) on 2026-12-21 (macOS, Windows; proprietary, 21-day free trial; $4.99/year or $29.99 lifetime).
  Shared facts: [packages/features/hotstrings](../hotstrings/competitors.json).
  - [aText documentation](https://trankynam.com/atext/doc/): Expansion, boundary, clipboard and Secure Input behavior
  - [aText site](https://www.trankynam.com/atext/): Auto-correction and sync features
  - [Third-party listing](https://techyorker.com/products/atext/): Price figures
  - Deliberate difference: Our layer looks every word up in a word list and corrects a letter or an accent.
- **[AutoHotkey](https://www.autohotkey.com/)**, compared with AutoHotkey v2.0.35 (git tag) on 2026-12-21 (Windows; open-source, free).
  Shared facts: [packages/features/hotstrings](../hotstrings/competitors.json).
  - [Hotstrings](https://www.autohotkey.com/docs/v2/Hotstrings.htm): End characters, options, case conformity and reset rules
  - [Hotstring function](https://www.autohotkey.com/docs/v2/lib/Hotstring.htm): Runtime options such as EndChars and MouseReset
  - [Changelog](https://www.autohotkey.com/docs/v2/ChangeLog.htm): Hotstring fixes useful as test cases
  - [Buffered hotstrings (forum)](https://www.autohotkey.com/boards/viewtopic.php?p=549479): Community workaround for keys typed during expansion
  - [TapHoldManager](https://github.com/evilC/TapHoldManager): Community tap-hold library used by the remapper entry
  - Deliberate difference: An AutoHotkey correction is a pair written by hand; ours also corrects mistakes nobody listed.

<!-- competitors:end -->

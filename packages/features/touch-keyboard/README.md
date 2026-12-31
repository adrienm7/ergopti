<!-- packages/features/touch-keyboard/README.md -->

# @ergopti/touch-keyboard

Every emoji of Unicode with a search in seven languages, and the data of a phone keyboard.

- **Emojis**: all of them by group, with their skin tones and their French name.
- **Search**: in French, English, German, Spanish, Italian, Portuguese and Dutch, accents and capitals aside.
- **Keyboard**: shapes, rows of keys, themes and settings, as JSON.

It runs in Node, without a dependency. The code is under the MIT license; the emoji names and words come from Unicode,
under [its license](https://www.unicode.org/license.txt), which the package holds beside them.

```sh
npm install @ergopti/touch-keyboard
```

<!-- example -->

```js
import { listEmoji, searchEmoji } from '@ergopti/touch-keyboard';

console.log(searchEmoji('red heart', 1)[0].emoji, searchEmoji('Hundegesicht', 1)[0].emoji);

const wave = listEmoji().find(({ emoji }) => emoji === '👋');
console.log(wave?.group, wave?.tones.length);
```

It prints:

```text
❤️ 🐶
People & Body 5
```

The 0.x versions may still change their API; the [changelog](CHANGELOG.md) says how. The package comes from
[Ergopti](https://github.com/adrienm7/ergopti), an ergonomic layout and its apps.

## Purpose

A phone keyboard on Android and one on iOS are two programs, in two languages, that must offer the same thing. What
both would otherwise write twice is data, and it lives here once. The drawing, the touch and the text stay in each
application.

The computers read one part of it: their emoji picker takes the emojis, their names and `src/common/emoji_catalogue.js`,
which searches them as the phones do. Nothing else here reaches those applications.

## Public API

The files of `catalog/common/`. The build of each application copies them or turns them into constants. The names of the
emojis reach the phones in the signed files of the languages ([how](docs/language-files.md)); no other is downloaded, and
none is changed there.

npm receives `src/node/index.js` (`listEmoji`, `searchEmoji` and `LANGUAGES`) and these files; the JSON ones are
`@ergopti/touch-keyboard/data/shapes.json`, `look.json`, `themes.json`, `arrangements.json` and
`hotstrings.json`. What only the
applications read stays here: the boards of big keys, their codes, the dictation and the rules of typing.

## Data

- `emoji/list.txt`: every emoji of Unicode, by group, with its French name and its skin tones. The first line names
  the versions.
- `emoji/words.txt`: one line for each emoji of the list, in the same order: its names in seven languages, `|`, then
  the other words that find it, without accents nor capitals.
- `emoji/license.txt`: the license of these files, which each application carries.
- `emoji.json`: the emojis most people write the most, and the names of the groups and of the skin tones.
- `shapes.json`: the keyboards one can choose, the keys of each row by their place (`KeyboardEvent.code`), the signs
  of the ?123 page, and where a letters-only keyboard puts the keys of its edges.
- `arrangements.json`: what the user can put around the letters: the keys with an action, the ready-made last rows
  and centers, and what fills the row of digits.
- `look.json`: the accents, the themes, the ready-made sets of colors and the styles of the keys. The other colors are
  derived from an accent and a neutral, and moved until they reach the contrast given here.
- `themes.json`: the ready-made themes by group, six colors each, that read at 7:1 as they are written.
- `hotstrings.json`: the families of hotstrings a phone offers, their names, an example, and whether each is on until
  the user chooses.
- `settings/pages.json` and `settings/choices.json`: the pages of settings, their sections and rows with the default of
  each, and the lists one chooses from. What only code can draw has a `slot` there.

The files npm does not receive have [their own page](docs/data.md).

## Tests

Run the module's test from the repository root:

```sh
npm run test:touch-keyboard-data
```

It holds the files to each other and to the catalogs they name. `tests/android/unit/wrap_vectors.json` holds the cases of a
sign typed over a selection, `capital_vectors.json` those of the capital that Shift gives by itself, and
`held_word_vectors.json` those of a long press on a word of the bar: the suite of each phone keyboard answers them.

## How to add…

- The emojis of a new Unicode version: change the versions in `make-emoji.mjs`, among the tools of the Android
  application, then run it. It writes `list.txt`, `words.txt` and `names/`.
- A setting: add its row in `settings/pages.json`, with its default. The check refuses an application that reads it
  with another one.
- A choice in a list: add its `id` and its `name` in the JSON file; Android finds both at the next build. An id is
  stored on the phones, so it never changes afterwards.

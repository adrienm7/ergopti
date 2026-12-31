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

The files of `catalog/common/`. The build of each application copies them or turns them into constants; none is
downloaded or changed on the phone.

npm receives `src/node/index.js` (`listEmoji`, `searchEmoji` and `LANGUAGES`) and these files; the JSON ones are
`@ergopti/touch-keyboard/data/shapes.json`, `look.json`, `themes.json`, `arrangements.json` and
`hotstrings.json`. What only the
applications read stays here: the boards of big keys, their codes, the dictation and the rules of typing.

## Data

- `emoji/list.txt`: every emoji of Unicode, by group, with its French name and its skin tones. The first line names
  the versions.
- `emoji/words.txt`: one line for each emoji of the list, in the same order: its names in seven languages, `|`, then
  the other words that find it, without accents nor capitals.
- `emoji/names/`: one file for each language of the applications of the computers, one line for each emoji of the list:
  its name as written, then `|` and the words `words.txt` lacks. A language of `words.txt` starts with `#` and the
  place of its names there, and leaves a line empty when its name reads there as written.
- `emoji/license.txt`: the license of these files, which each application carries.
- `emoji.json`: the emojis most people write the most, and the names of the groups and of the skin tones.
- `tuning.json`, `texts.json`: the numbers and the texts, outside of the settings, that both keyboards share.
- `mail.json`: how many of the e-mail addresses typed are kept, and the domains offered after an « @ ».
- `gestures.json`: what fingers that move together, and a key that writes nothing under Shift or AltGr, may do.
- `shapes.json`: the keyboards one can choose, the keys of each row by their place (`KeyboardEvent.code`), the signs
  of the ?123 page, and where a letters-only keyboard puts the keys of its edges.
- `arrangements.json`: what the user can put around the letters: the keys with an action, the ready-made last rows
  and centers, and what fills the row of digits.
- `look.json`: the accents, the themes, the ready-made sets of colors and the styles of the keys. The other colors are
  derived from an accent and a neutral, and moved until they reach the contrast given here.
- `themes.json`: the ready-made themes by group, six colors each, that read at 7:1 as they are written.
- `boards/`: the boards of big keys, one file each, and their figures ([method](docs/boards.md)). `build-boards.cjs`
  (`tools/codegen/touch-keyboard/`) places their letters and writes them; the keys themselves are in `board-designs.cjs`.
- `morse.json`, `braille*.json`, `chords.json` and `loops.json`: these codes, for the boards that write with them
  ([how](docs/ways.md)).
- `pen.json`: the weights that read a letter drawn with a finger, and how many they read; `train-pen.cjs` writes it.
- `statistics.json`: the periods and the figures of the page of the typing statistics; the times they count by are those
  of the computers.
- `practice.json`: the words of the training on these boards.
- `hotstrings.json`: the families of hotstrings a phone offers, their names, an example, and whether each is on until
  the user chooses.
- `typing.json`: the titles that a name follows after their dot, the units a no-break space ties to their
  number and the words that a hyphen joins; also what begins an item of a list.
- `settings/pages.json` and `settings/choices.json`: the pages of settings, their sections and rows with the default of
  each, and the lists one chooses from. What only code can draw has a `slot` there.
- `settings/profiles.json`: the ready-made profiles, each a set of values for some of these settings.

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

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/repository/codegen-competitors-readme.cjs`.

- **[Gboard](https://www.android.com/gboard/)**, compared with Gboard 2.3.19 (iOS); Android version not shown on 2026-12-31 (Android, iOS; proprietary, free).
  - The keyboard of Google, on Android and on iPhone.
  - Does better: Translates while the text is typed.
  - Does better: Rewrites a text and changes its tone, on some phones.
  - Deliberate difference: Ergoptia answers an abbreviation by itself; here the full text is a suggestion to tap.
  - Deliberate difference: Ergoptia reads and writes layouts of any kind; here the page names a list to choose from.
- **[Microsoft SwiftKey](https://support.microsoft.com/en-us/swiftkey-keyboard/)**, compared with SwiftKey 9.13.21.4 (Android), 4.3.8 (iOS) on 2026-12-31 (Android, iOS; proprietary, free).
  - The keyboard of Microsoft, which learns the words of its user.
  - Does better: With an account, the words it learned follow to another phone.
  - Does better: Translates from the keyboard, on Android.
  - Does better: Rewrites a text in another tone.
  - Deliberate difference: Ergoptia has no account: its settings go to another phone as a file.
  - Deliberate difference: Ergoptia shows no ads.
- **[Samsung Keyboard](https://www.samsung.com/us/support/answer/ANS10001592/)**, compared with Samsung Keyboard 5.9.31.3 on 2026-12-31 (Android; license not stated, free, on Galaxy phones).
  - The keyboard already on Galaxy phones and tablets.
  - Does better: Already on the phone, with nothing to install.
  - Does better: Translates from the keyboard.
  - Does better: Reads whole words written with a finger or a stylus.
  - Deliberate difference: Ergoptia works on Android phones of any brand.
  - Deliberate difference: Ergoptia changes a layout by itself; here another app of Samsung does it.
- **[iPhone keyboard](https://support.apple.com/guide/iphone/type-with-the-onscreen-keyboard-iph3c50f96e/ios)**, compared with Built into iOS 27.3.1 on 2026-12-31 (iOS; license not stated, free, part of iOS).
  - The keyboard already on every iPhone.
  - Does better: Already on the phone, with nothing to install.
  - Does better: Its text replacements follow to the other devices of the same person.
  - Does better: Dictation works without the Internet in many languages.
  - Deliberate difference: Ergoptia keeps a history of what was copied; here only the last copy is offered.
  - Deliberate difference: Ergoptia has hundreds of layouts, and each key can be changed.
- **[HeliBoard](https://github.com/HeliBorg/HeliBoard)**, compared with HeliBoard 4.2 on 2026-12-31 (Android; open-source, free).
  - An open-source Android keyboard that never uses the Internet.
  - Does better: Never asks for access to the Internet.
  - Deliberate difference: Ergoptia reads a word drawn with a finger by itself; here a closed library has to be added.
  - Deliberate difference: Ergoptia has its dictionaries inside; here they are added one by one.
- **[FlorisBoard](https://florisboard.org/)**, compared with FlorisBoard 0.5.2 on 2026-12-31 (Android; open-source, free).
  - An open-source Android keyboard with many themes, still in beta.
  - Does better: Never asks for access to the Internet.
  - Does better: Its themes can be shared as extensions.
  - Deliberate difference: Ergoptia corrects and suggests words; here both are planned.
- **[AnySoftKeyboard](https://anysoftkeyboard.github.io/)**, compared with AnySoftKeyboard 1.14-r1 on 2026-12-31 (Android; open-source, free).
  - An open-source Android keyboard with many languages to install.
  - Does better: Never asks for access to the Internet.
  - Does better: Dozens of languages, each as a pack to install.
  - Deliberate difference: Ergoptia has its languages inside, with nothing more to install.
- **[Unexpected Keyboard](https://github.com/Julow/Unexpected-Keyboard)**, compared with Unexpected Keyboard 2.3.0 on 2026-12-31 (Android; open-source, free).
  - A light open-source Android keyboard, made for programmers.
  - Does better: Every key takes up to eight more signs, one in each direction.
  - Does better: Never asks for access to the Internet.
  - Deliberate difference: Ergoptia reads a word drawn with a finger; here that is only asked for.
  - Deliberate difference: Ergoptia changes a key from its settings; here a layout is written as code.
- **[Typewise](https://apps.apple.com/us/app/typewise-custom-keyboard/id1470215025)**, compared with Typewise 4.4.50 (Android), 4.4.8 (iOS) on 2026-12-31 (Android, iOS; proprietary, free; more with a subscription or a single payment).
  - A keyboard of large hexagonal keys.
  - Does better: On iPhone, translates and rewrites a text.
  - Deliberate difference: Ergoptia has every feature for free; here several languages at once are paid for.
- **[FUTO Keyboard](https://keyboard.futo.tech/)**, compared with FUTO Keyboard 0.1.30 on 2026-12-31 (Android; source-available, one payment, left to the good will of each).
  - An Android keyboard that never uses the Internet, dictation included.
  - Does better: Never asks for access to the Internet.
  - Does better: Its own dictation works without the Internet.
  - Deliberate difference: Ergoptia is free, and its code can be changed and sold; here only a use without profit may change it.

<!-- competitors:end -->

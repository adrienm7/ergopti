<!-- packages/features/touch-keyboard/README.md -->

# @ergopti/touch-keyboard

What the phone keyboards share: the emojis and their search words, the shapes of the keyboard, its colors and themes, and the settings they offer.

## Purpose

A phone keyboard on Android and one on iOS are two programs, in two languages, that must offer the same thing. What
both would otherwise write twice is data, and it lives here once. The drawing, the touch and the text stay in each
application.

No driver of a computer mounts this package, so nothing here makes those applications heavier.

## Public API

The files of `catalog/common/`. The build of each application copies them or turns them into constants; none is
downloaded or changed on the phone.

## Data

- `emoji/list.txt`: every emoji of Unicode, by group, with its French name and its skin tones. The first line names
  the versions.
- `emoji/words.txt`: one line for each emoji of the list, in the same order: its names in seven languages, `|`, then
  the other words that find it, without accents nor capitals.
- `emoji/license.txt`: the license of both, which each application carries.
- `shapes.json`: the keyboards one can choose, the keys of each row by their place (`KeyboardEvent.code`), the signs
  of the ?123 page, and where a letters-only keyboard puts the keys of its edges.
- `arrangements.json`: what the user can put around the letters: the keys with an action, the ready-made last rows
  and centers, and what fills the row of digits.
- `look.json`: the accents, the themes, the ready-made sets of colors and the styles of the keys. The other colors are
  derived from an accent and a neutral, and moved until they reach the contrast given here.
- `hotstrings.json`: the families of hotstrings a phone offers, their names, an example, and whether each is on until
  the user chooses.
- `settings/pages.json` and `settings/choices.json`: the pages of settings, their sections and rows with the default of
  each, and the lists one chooses from. What only code can draw has a `slot` there.

## Tests

Run the module's test from the repository root:

```sh
npm run test:touch-keyboard-data
```

It holds the files to each other and to the catalogs they name.

## How to add…

- The emojis of a new Unicode version: change the versions in `make-emoji.mjs`, among the tools of the Android
  application, then run it. It writes both files.
- A setting: add its row in `settings/pages.json`, with its default. The check refuses an application that reads it
  with another one.
- A choice in a list: add its `id` and its `name` in the JSON file; Android finds both at the next build. An id is
  stored on the phones, so it never changes afterwards.

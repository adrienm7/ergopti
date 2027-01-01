<!-- packages/features/handwriting/README.md -->

# @ergopti/handwriting

Reads what a pen or a finger writes on a phone and turns it into words, on the
device.

## Purpose

The writing area of the phone keyboards takes the place of the keys. This package
reads its ink: whole words, several on a line, with their accents, their capitals,
digits and the usual signs. Nothing leaves the phone, and the ink is forgotten once
it is read.

A small network trained here gives each moment of the ink the letters it may be.
The words the keyboard already knows then choose among them, with what the user
types often. The rest, such as opening the area or writing in the field, stays in
the application.

What it cannot do yet: languages without words in the keyboard, letters of other
alphabets than the Latin one, and text written from right to left.

## Public API

`src/android/engine/` and `src/ios/engine/` hold the same engine in Java and in
Swift. `Ink` is what was written, `Reader` gives its words with their readings, the
likeliest first, and `Gesture` says what a stroke orders instead of writing. `Tree`
is what the reader asks of the words, which each keyboard already holds in its own
form.

## Data

- `catalog/common/model.bin`: the network, one byte per weight. Never edit it.
- `catalog/common/model.json`: how it was trained, and what it reads right.
- `catalog/common/credits.json`: the writings it learned from, which the settings
  of the phones and the licenses page of the site name.

`tools/codegen/handwriting/train_handwriting.py` writes the first two from the two
files its header names, with the same result each time on the same machine.

## Tests

Run the module's test from the repository root:

```sh
npm run test:package-units
```

`tests/common/unit/reading.cases.json` holds inks and strokes with what they must
give. `npm run test:android` and `npm run test:ios` replay it.

## How to add…

- A writing to learn from: read it in `tools/codegen/handwriting/ink_sources.py`,
  name it in `catalog/common/credits.json`, train the model again, then record the
  cases that change. Its license must allow a program under the MIT license.
- An order: add it to both `Gesture` files, with cases that give it and cases of
  letters that nearly do.

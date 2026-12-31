# Several keyboards for one user

A user may have several keyboards. Each is a layout with the languages typed on it, and a name if they want one. The
same layout may be there twice, with other languages. Both phones follow the rules below; their numbers are in
`catalog/common/keyboards.json`, and `tests/android/unit/keyboards_vectors.json` holds the cases Java and Swift replay.

## What is stored

- Who has one keyboard stores no list. The layout and the languages are the settings they always were: nothing changes
  for them, and a backup made before says it all.
- From the second keyboard on, the setting `keyboards` holds the list and `keyboard` the one in use. The list then tells
  the languages; the setting `layout` follows the keyboard in use, for the pages that draw it.
- When one keyboard is left, without a name of its own, the list goes and the settings of old tell it again.
- An identity (`k3`) is never given again while a later one is there: an action or an application that names a keyboard
  does not lead to another one.
- An application that remembers a keyboard stores `keyboard:` and its identity where it stored a layout. A layout alone,
  from an older version, still works.

## Changing

- Hold the space bar still, slide up to a keyboard, lift. The next one is the nearest. A finger that goes along the bar
  moves the cursor as before, and one that comes back to the bar changes nothing.
- The same slide sideways without a hold is what other keyboards do, and what their users complain about: it fires on a
  hurried space. It exists here only where the space bar does not move the cursor.
- The button of the layout in the top bar goes to the next one; a long press on it lists them all.
- The actions `nextkeyboard`, `prevkeyboard`, `keyboards` and `keyboard=<identity>` can be given to a gesture, a key or a
  shortcut of a physical keyboard.
- A screen reader has one action for each keyboard on the space bar, and hears the new one after a change.

A change takes no word away: what is typed stays, and the keys that follow go on with it. Nothing is corrected until the
words of the new languages are read.

## What follows the languages of the keyboard in use

With a list, and only then:

- Words: suggestions, corrections, the next word, grammar and glide typing. A word that one of the languages knows is
  left alone.
- Dictation and reading aloud: the first language is the main one.
- Long presses: the accents of the languages of the keyboard come first, in the order `accents` gives in
  `keyboards.json`; the others stay behind them. The signs a user chose for a key are never moved.
- Hotstrings: a family that writes one language (`language` in `hotstrings.json`) waits while the keyboard has none of
  it, and stays on in the settings. The others, and those of the user, are always there.
- Emojis offered for a word: only their names in these languages count, and the keywords, which are of no language. The
  search finds them in every language.

## What a language declares

`languages` in `keyboards.json` says how each language is written:

- `letters`: what the keys write is the text. Suggestions and corrections work on it.
- `conversion`: the keys spell, and the text is chosen among candidates. The letters typed are underlined until then.

A keyboard may hold both kinds. It then has one way to write for all its `letters` languages and one for each language
that converts, and needs a key to go from one to the other (`inputs()` in both engines). No language converts yet:
[conversion_input.md](../../../../apps/ergoptia/docs/research/conversion_input.md) says what Japanese, Chinese and Korean
would take. Adding one changes neither the list nor what is stored.

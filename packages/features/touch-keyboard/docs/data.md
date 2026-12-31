<!-- packages/features/touch-keyboard/docs/data.md -->

# The data only the applications read

These files of `catalog/common/` stay out of the npm package: they serve the phone applications, and for the names of the
emojis the computers. The [README](../README.md#data) describes the others.

- `emoji/names/`: one file for each language of the applications of the computers, one line for each emoji of the list:
  its name as written, then `|` and the words `words.txt` lacks. A language of `words.txt` starts with `#` and the
  place of its names there, and leaves a line empty when its name reads there as written.
- `tuning.json`, `texts.json`: the numbers and the texts, outside of the settings, that both keyboards share.
- `spoken.json`: the language an application takes when the phone speaks none of ours, the other codes of some of them,
  and how each one counts.
- `mail.json`: how many of the e-mail addresses typed are kept, and the domains offered after an « @ ».
- `gestures.json`: what fingers that move together, and a key that writes nothing under Shift or AltGr, may do.
- `boards/`: the boards of big keys, one file each, and their figures ([method](boards.md)). `build-boards.cjs`
  (`tools/codegen/touch-keyboard/`) places their letters and writes them; the keys themselves are in `board-designs.cjs`.
- `morse.json`, `braille*.json`, `chords.json` and `loops.json`: these codes, for the boards that write with them
  ([how](ways.md)).
- `pen.json`: the weights that read a letter drawn with a finger, and how many they read; `train-pen.cjs` writes it.
- `practice.json`: the words of the training on these boards.
- `language_files.json`: the files of the languages, which the phones download by themselves, and how often they look
  for newer ones ([how](language-files.md)); `fresh_words.json`: what the phones say of them.
- `typing.json`: the titles that a name follows after their dot, the units a no-break space ties to their
  number and the words that a hyphen joins; also what begins an item of a list.
- `statistics.json`: the periods and the figures of the page of the typing statistics; the times they count by are those
  of the computers.
- `strikes.json`: what the settings of Android alone say of the shortcuts struck several times or in a row.
- `drawn.json`: what a drawn word may be beside those of the dictionaries, such as « c’est » in one move.
- `settings/profiles.json`: the ready-made profiles, each a set of values for some of these settings.

## The texts in 21 languages

`locales/<code>.json` holds what both applications say, flat keys in alphabetical order, `en.json` the reference. A
counted text (`{count}`) has one form for each way its language counts, as `spoken.json` names them. A word the
computers already say is written as they write it. `test-phone-texts.cjs` refuses a missing text, a name that is not
filled, and a form too many or too few.

The applications show the French of `texts.json` and `fresh_words.json` until every page reads these files.

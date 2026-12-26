<!-- packages/features/dictionary/CHANGELOG.md -->

# @ergopti/dictionary

## Unreleased

- Words, pairs of words and e-mail addresses typed often: one Lua source decides what is learned,
  offered and forgotten, and the Windows and Android files are generated from it. The Android
  keyboard uses it: it no longer writes down a code typed before a word. On
  Windows, macOS and Linux a completion weighs the words the user types often, read from the typing
  statistics while they are on: nothing more is stored, and erasing the statistics erases them.
- Words in context: the next word, completion and correction ranked from the words before them,
  with learning on the device, for the Android keyboard. In French they also learn from free
  conversations and from how often words come up in text messages.
- A touch is measured from where the user's fingers fall for each key, when the keyboard has learned it, so a touch
  between two keys costs less to correct.
- German, Spanish, Italian, Portuguese and Dutch words, predicted, completed and corrected in
  context: data for the Android keyboard.
- Words written on purpose in messages (« mdr », « tkt », « lol ») are known, so never corrected.
- Moved out of the application: the shared engine, the word lists and each driver's layer.

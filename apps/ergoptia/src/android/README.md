# Ergopti keyboard for Android (prototype)

An input method in plain Java, without any dependency or network permission. It
types with any layout of the repository's library and expands the shipped hotstrings.

- `src/`: `Clavier` (the service: text, hotstrings, physical keyboard), `KeyboardView`
  (drawing and touch), `Board` and `Bottom` (where the keys go), `Layout`, `Hotstrings`
  (the engine), `Fond` (background), `Store`; the app's
  page is `Reglages` (the menu and its pages), `Ui` (its cards and rows), `Dialogues` (its windows) and
  `Backup` (export and import of the settings).
- `Palette`: every color, derived from an accent and a neutral; `Gestes`: the gestures of
  several fingers; `Spoken`: the keys for a screen reader.
- `Emojis`: the page of emojis, with `EmojiRows` (the list), `EmojiTones` (the skin tones), `Emoji` (the list of Unicode and the search) and `EmojiUses`
  (the most used ones, whose counts fade by half in two weeks).
- `ClipPage`: the page of copied texts, with `ClipRows` and `ClipCell` (its three styles), `ClipChips` and
  `ClipFilter` (days, hours, applications, words), `ClipKind` (links, addresses, colors, codes) and `Clips` (what is kept).
- `Page`: what both pages share; `PageInput` is where the keys write during a search or an edit.
- `data/emoji-list.txt`, `data/emoji-words.txt`: every emoji of Unicode with its French name and skin tones, and
  its names and keywords in seven languages. `tools/make-emoji.mjs` writes both; run it with the new
  versions when Unicode or CLDR publishes one.
- `data/families.json`: the hotstring families offered, and which are on at first.
- `tools/make-assets.mjs` writes the layouts and hotstrings from the shared data;
  `tools/build-apk.cjs` builds and signs the APK.
- `tests/unit/EngineCheck.java` compares the engine with the web engine and lays out
  every layout; `KeyboardTest.java` runs the keyboard under Robolectric.

It is a prototype: French texts only, and no gate runs it yet.

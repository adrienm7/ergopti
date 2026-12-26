# Ergopti keyboard for Android (prototype)

An input method in plain Java, without any dependency or network permission. It
types with any layout of the repository's library and expands the shipped hotstrings.

- `src/`: `Clavier` (the service: text, hotstrings, physical keyboard), `KeyboardView`
  (drawing and touch), `Board` and `Bottom` (where the keys go), `Layout`, `Hotstrings`
  (the engine), `Fond` (background), `Emojis`, `Store`; the app's
  page is `Reglages` (the menu and its pages), `Ui` (its cards and rows), `Dialogues` (its windows) and
  `Backup` (export and import of the settings).
- `Palette`: every color, derived from an accent and a neutral; `Gestes`: the gestures of
  several fingers; `Spoken`: the keys for a screen reader.
- `data/families.json`: the hotstring families offered, and which are on at first.
- `tools/make-assets.mjs` writes the layouts and hotstrings from the shared data;
  `tools/build-apk.cjs` builds and signs the APK.
- `tests/unit/EngineCheck.java` compares the engine with the web engine and lays out
  every layout; `KeyboardTest.java` runs the keyboard under Robolectric.

It is a prototype: French texts only, and no gate runs it yet.

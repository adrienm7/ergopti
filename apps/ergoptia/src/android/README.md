# Ergopti keyboard for Android (prototype)

An input method in plain Java, without any dependency. It types with any layout of the
repository's library and expands the shipped hotstrings. Only the search of GIFs goes on
the Internet (`Web`): it is off until the user turns it on, and sends nothing before a touch.

- `src/`: `Clavier` (the service: text, hotstrings, physical keyboard), `KeyboardView`
  (drawing and touch), `Board` and `Bottom` (where the keys go), `Layout`, `Hotstrings`
  (the engine), `Fond` (background), `Store`; the app's
  page is `Reglages` (the menu and its pages), `Ui` (its cards and rows), `Dialogues` (its windows) and
  `Backup` (export and import of the settings).
- `Palette`: every color, derived from an accent and a neutral; `Gestes`: the gestures of
  several fingers; `Spoken`: the keys for a screen reader.
- `Stand`: where the keyboard stands (whole width, one hand, floating) on a narrow and on a wide screen; `Stage` holds
  the keys there, with the buttons and the bar that move them; `Stands`: the choice, over the keys and in the settings.
- `Modifiers`: the row of a terminal, whose keys reach the application as key events; Ctrl and Alt wait for one key.
- `Aims`: where this user touches each key and how far its area moves; its file `touches` holds a count and two means
  per key, stays on the device and in no backup, and learns nothing in a password. `AimsPicture` shows it in the settings.
- `Emojis`: the page of emojis, with `EmojiRows` (the list), `EmojiTones` (the skin tones), `Emoji` (the list of Unicode and the search) and `EmojiUses`
  (the most used ones, whose counts fade by half in two weeks).
- `ClipPage`: the page of copied texts, with `ClipRows` and `ClipCell` (its three styles), `ClipChips` and
  `ClipFilter` (days, hours, applications, words), `ClipKind` (links, addresses, colors, codes) and `Clips` (what is kept).
- `Page`: what both pages share; `PageInput` is where the keys write during a search or an edit.
- What the keyboard of iOS needs too lives in the touch-keyboard package: every emoji of Unicode, and its names
  and keywords in seven languages. `tools/make-emoji.mjs` writes both files; run it with the new versions when
  Unicode or CLDR publishes one.
- `tools/make-data.cjs` turns the JSON files of the packages (shapes of the keyboard, colors…) into the constants of
  one class, `Shared`: a name or a default changes there, once for every phone.
- `tools/make-assets.mjs` writes the layouts and hotstrings from the shared data;
  `tools/build-apk.cjs` builds and signs the APK.
- `tests/unit/EngineCheck.java` compares the engine with the web engine and lays out
  every layout; each `*Test.java` runs the keyboard under Robolectric for one subject,
  over the bench they share (`Bench.java`). A new file of that name joins the run by itself.
  `GuardTest.java` holds what it keeps private and what it does with broken files, silent
  sites and refusals.

## Build and test

`npm run test:android` builds the app with a throwaway key, runs every suite over that
build, one worker per core, and holds their coverage to `tests/coverage.json`, which only rises
(`npm run test:android -- --raise`). `npm run test:android -- --classes` also prints
what each class still lacks, and `node_modules/.cache/android-coverage/index.html` shows
it line by line. The lint of Android reads the sources too: an error fails, and each rule keeps
at most the warnings of `tests/lint.json`. `npm run format` formats the Java files with the
options of `.java-format.json`. The tests need the Ubuntu packages listed in
`tools/lib/android-app.cjs` and a JDK 17; `tools/libraries.cjs` downloads the locked
libraries of `tools/libraries.json` once. CI runs the same command
(`.github/actions/build-android`) for a change to this folder or to the shared data
the build reads.

`npm run bench:android` measures what the keyboard costs (`tests/bench/Bench.java`): its start, its first
display, a key, a layer, its drawing, its memory and each part of the APK. Save a run with `-- --save=<file>`,
change one thing, then compare with `-- --against=<file>`. The times are those of the computer and only compare two
versions; the bytes and the questions asked to the application are the same on a phone, where each question
waits for another process.

`.github/workflows/android-emulator.yml` types on emulated phones, from the oldest Android the app accepts to the newest.
`tests/device` is a probe that runs inside the keyboard's process: `tools/type-on-systems.cjs` asks it for the insets,
the views and the places of the keys, with gestures and with three buttons, upright and on the side, and fails when a key
lies under the bar of Android. `tools/type-from-bundle.cjs` types with the APKs made from the App Bundle, and
`tools/type-in-fields.cjs` in the fields of real applications.

`tools/build-bundle.cjs` packs the same build as the App Bundle Google Play asks for; a release keeps it with its run
(`android-app-bundle`). `store/` holds the texts of the store page, and `docs/howto/publish-on-google-play.md` the steps.

A release carries `Ergoptia-android.apk` when the repository secrets
`ANDROID_KEYSTORE_BASE64` and `ANDROID_KEYSTORE_PASS` are set; without them it goes on
without the APK and says so. The version is the one of `data/release.json`, whose `code`
must grow with each published version.

The texts are French only for now.

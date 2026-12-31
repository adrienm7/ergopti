# Ergoptia keyboard for iOS (prototype)

A keyboard extension in Swift, without any dependency. It types with any layout
of the repository's library, expands the shipped hotstrings, suggests and
corrects words, offline. What iOS allows and refuses, and why the engine is a
port, is in
[docs/research/ios-keyboard.md](../../docs/research/ios-keyboard.md); what it has of the Android keyboard is in
[docs/research/ios-parity.md](../../docs/research/ios-parity.md). Who tries it on a device without the App Store reads
[docs/research/ios-try.fr.md](../../docs/research/ios-try.fr.md), in French.

- `src/core/`: everything the keyboard decides, without UIKit, so that it is tested
  on Linux too. `KeyboardModel` is the state between two touches, `Typist` turns
  keys into text, `Hotstrings` is the engine, `Board` places the keys, `Palette`
  derives every color, `big/` holds the boards of big keys (each `Way` makes letters of its signals), `Settings` reads what the user chose, `Sizes` says where the keys stand on each screen, `Backup`
  writes the file both phones read, `Statistics` counts what was typed each day, in numbers alone.
- `src/shared/`: what the app and the keyboard both use: `KeyboardView` draws and
  follows the fingers (`BigFingers` and `BigKeysDrawing` on a board of big keys), `Store` holds the files.
- `src/keyboard/`: the extension: its controller, the bar, the strip beside a keyboard for one hand, and the pages over
  the keys (`PageView`: the emojis, the layouts, the copied texts), whose search our own keys write in (`SearchText`).
- `src/core/widgets/`: what each widget shows, from the catalogue both phones share (`widgets.json`): `Figures` computes,
  `WidgetFaces` turns the numbers into a `WidgetPage` whose texts, scales and spoken sentence are all chosen, `Told` says why
  there is nothing. A number that is not known is never a zero.
- `src/drawing/`: how those pages are drawn, by the widgets and by the page of the app that shows them all, and what a
  touch does (`WidgetTouch`).
- `src/widgets/`: the extension: when iOS draws a widget again, and the buttons of the Control Center. The list of the
  widgets and their menus are written in `out/widgets` by `tools/make-widgets.mjs`. It compiles the few files of the core
  that `project.yml` names, and never links its package, so that it stays small.

  The widgets read four small files of the shared folder: the figures, `worn.json` (the layouts and the colors, written by
  the app and by the keyboard), `given.json` (what the keyboard gives with full access) and the note. They ask for the
  latter in `wanted.json`: the keyboard counts the keys and the languages only while a widget shows them, and erases them
  when none did for seven days, for iOS tells nobody that a widget was taken away.

- `src/app/`: the app: a place to try the keyboard, the layouts, the settings.
- `data/settings.toml`: the pages of settings. Most rows are an id of the data both
  phones share (`packages/features/touch-keyboard`), where their label, their
  choices and their default are. A new row needs no code in the app.
- `project.yml`: the Xcode project, which `tools/make-project.mjs` generates in `out/`.
  The icon is drawn there too, from the site's logo (`tools/make-icon.mjs`).

The word engine is the Swift target of the dictionary package.

## Build and test

`npm run build:ios` writes the resources from the shared data, then the project
on a Mac with XcodeGen. `npm run test:ios` runs the tests without a screen, on
Linux or a Mac. `npm run test:ios-simulator` builds the app, types with it on an
iPhone and an iPad simulator, and leaves their pictures in `out/shots`.
Add `-- iphone-1-of-3` for one part of it: `tools/lib/ios-parts.cjs` has them, and
`ios-keyboard.yml` gives each its own Mac. When ours was not shown for a field, the
run says how far it went, and `out/results/<part>-lost.log` holds what iOS said then.
Add `-- build` to only learn whether the app and its tests compile: `ios-keyboard.yml` does it with
`what: build`, and for each push of dev that reaches the app.

`npm run build:ios-ipa`, on a Mac after `build:ios`, builds the app for a real
device and packs it in `out/ipa`, for anyone to sign with their own account; no
account is ours. By hand, `ios-keyboard.yml` does it with `what: ipa`. On any
system, `node tools/build/ios.cjs check-ipa <file>` says what is wrong in such a file.
Its build number ends with that of the run which made it: elsewhere, give it as `GITHUB_RUN_NUMBER`.

The texts are French only for now, like those of the Android keyboard.

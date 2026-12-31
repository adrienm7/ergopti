# Ergoptia keyboard for iOS (prototype)

A keyboard extension in Swift, without any dependency. It types with any layout
of the repository's library, expands the shipped hotstrings, suggests and
corrects words, all on the device. What iOS allows and refuses, and why the engine is a
port, is in
[docs/research/ios-keyboard.md](../../docs/research/ios-keyboard.md); what it has of the Android keyboard is in
[docs/research/ios-parity.md](../../docs/research/ios-parity.md). Who tries it on a device without the App Store reads
[docs/research/ios-try.fr.md](../../docs/research/ios-try.fr.md), in French.

- `src/core/`: everything the keyboard decides, without UIKit, so that it is tested
  on Linux too. `KeyboardModel` is the state between two touches, `Typist` turns
  keys into text, `Hotstrings` is the engine, `Board` places the keys, `Palette`
  derives every color, `files/` keeps the files of the languages up to date, `big/` holds the boards of big keys (each `Way` makes letters of its signals), `Settings` reads what the user chose, `Sizes` says where the keys stand on each screen, `Backup`
  writes the file both phones read, `Statistics` counts what was typed each day, in numbers alone.
- `src/shared/`: what the app and the keyboard both use: `KeyboardView` draws and
  follows the fingers (`BigFingers` and `BigKeysDrawing` on a board of big keys), `Store` holds the files.
- `src/keyboard/`: the extension: its controller, the bar, the strip beside a keyboard for one hand, and the pages over
  the keys (`PageView`: the emojis, the layouts, the copied texts), whose search our own keys write in (`SearchText`).
- `src/app/`: the app: a place to try the keyboard, the layouts, the settings, and the only part that asks the network:
  it brings the files of the languages (`Languages`, `WebSite`).
- `data/settings.toml`: the pages of settings. Most rows are an id of the data both
  phones share (`packages/features/touch-keyboard`), where their label, their
  choices and their default are. A new row needs no code in the app.
- `project.yml`: the Xcode project, which `tools/make-project.mjs` generates in `out/`.
  The icon is drawn there too, from the site's logo (`tools/make-icon.mjs`).

The word engine is the Swift target of the dictionary package.

## The files of the languages

The app carries what types at once: the usual layouts, every board of big keys, the hotstrings of no language. The words,
the hotstrings of each language, the names of the emojis and the other layouts come apart, in files that both phones
share ([how](../../../../packages/features/touch-keyboard/docs/language-files.md)). The app checks each one, then makes the
folder the keyboard maps: iOS gives a keyboard too little memory to do it.

The keyboard finds them in the folder both share. Without one it only sees what its own package carries, which is
nothing in the light app: the complete one, which everybody gets, has them all there. Only the light app uses the network:
it looks for newer files about once a week, when it opens or when iOS wakes it, which it does less and less for an app
never opened. Old words go on working meanwhile.

## Build and test

`npm run build:ios` writes the resources from the shared data, then the project
on a Mac with XcodeGen. With `-- --test-key` it also makes the files of the languages, signed with a throwaway key, for
the tests, and puts them in the app, unless `PHONE_DATA=light` asks for the one that downloads them. `npm run test:ios` runs the tests without a screen, on
Linux or a Mac. `npm run test:ios-simulator` builds the app, types with it on an
iPhone and an iPad simulator, and leaves their pictures in `out/shots`. With `-- figures` it only builds the release app and
measures its openings, its keys and its memory: the short run, `what: figures` in `ios-keyboard.yml`.
Add `-- iphone-1-of-3` for one part of it: `tools/lib/ios-parts.cjs` has them, and
`ios-keyboard.yml` gives each its own Mac. When ours was not shown for a field, the
run says how far it went, and `out/results/<part>-lost.log` holds what iOS said then.
Add `-- build` to only learn whether the app and its tests compile: `ios-keyboard.yml` does it with
`what: build`, and for each push of dev that reaches the app.

`npm run build:ios-ipa`, on a Mac after `build:ios`, builds the app for a real
device and packs it in `out/ipa` with the published files of every language, or of those `PHONE_LANGUAGES` names
(`fr,en`), for anyone to sign with their own account; no account is ours. `npm run build:ios-ipa -- light` then packs the
same build without them. For a prerelease (`PHONE_FILES_RELEASE=<tag>`) they are those of that
prerelease, in `PHONE_FILES_FOLDER`; `node tools/build/ios.cjs read` has the app read them there first. A release carries both, made by the action
`build-ios`: a stable one stops without them, a prerelease says what it misses. By hand, `ios-keyboard.yml` runs the same action with `what: ipa`. On any
system, `node tools/build/ios.cjs check-ipa <file>` says what is wrong in such a file.
Its build number ends with that of the run which made it: elsewhere, give it as `GITHUB_RUN_NUMBER`.

The texts are French only for now, like those of the Android keyboard.

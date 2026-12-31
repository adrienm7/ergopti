# Ergopti keyboard for Android (prototype)

An input method in plain Java, without any dependency. It types with any layout of the
repository's library and expands the shipped hotstrings. Two things go on
the Internet (`Web`): the files of the languages the user chose (`LanguageFiles`), with the names of the emojis and
the rarer layouts, and the search of GIFs, off until the user turns it on. A signed list says what these files are;
[their rules](../../../../packages/features/touch-keyboard/docs/language-files.md) are those of both phones: `FileKeeper`
applies them, `FileCatalog` reads the list, `LanguageFile` opens a file.

- `src/`: `Clavier` (the service: text, hotstrings), `KeyboardView`
  (drawing and touch), `Board` and `Bottom` (where the keys go), `Layout`, `Hotstrings`
  (the engine), `Fond` (background), `Store`; the app's
  page is `Reglages` (the menu and its pages), `Ui` (its cards and rows), `Dialogues` (its windows) and
  `Backup` (what the file of the settings holds).
- `Palette`: every color, derived from an accent and a neutral; `Gestes`: the gestures of
  several fingers; `Spoken`: the keys for a screen reader or a switch: their names, the accents of a long press,
  what is told when Shift, the page or the layout change, and nothing of a password without headphones.
- `Stand`: where the keyboard stands (whole width, one hand, floating) on a narrow and on a wide screen; `Stage` holds
  the keys there, with the buttons and the bar that move them; `Stands`: the choice, over the keys and in the settings.
- Themes: `themes.json` of the touch-keyboard package holds the ready-made ones, six colors each, from which `Palette` derives
  the others; `ThemePages`, `ThemeTile` and `ThemeEditor` choose and change them, `ThemeText` writes one as a line of text.
  A contact sheet of them all is `out/shots/themes_sheet.png` after the tests.
- `KeyShape`: the outline of a key; `Motion`: its short movement once struck, off until asked for, in power saving and when
  Android removes the animations.
- `WordsPage`: the learned words, seen, searched, added, corrected, forgotten, and put in or taken from a file. `UndoBar`
  takes back the last changes of the words or of the whole settings; `TryField` is the field to try at the bottom of every page.
- `Finder`: the search of the settings; the pages tell it their lines while they are drawn (`Ui.lines`), so a new one is
  found without a list to keep. `SearchBox` is its field in the menu. A row marked `more` in the shared pages waits under
  « Plus de réglages » until the user changes it.
- `SystemBackup`: what the backups of Android take and give back, in the order that fits under the 25 MB of the cloud:
  settings and numbers, layouts, learned words, copies, then pictures. What was typed goes to the cloud only when the phone
  encrypts the backup; private copies and the keys of the sites never go. `res/xml/transfer.xml` names every file allowed.
- `BackupPage`: the profiles (`Profiles`), the file of the settings and the way back. `Worn` is a context with other
  settings, so that a keyboard shows them before they are taken; `Changes` says what differs, in the words of the pages.
- `Held`: what a long press gives, the user's own signs by key; `HeldPage` is its page, and `HeldUses` may order them by use. `Tools`: the
  order of the buttons of the bar, put in order in `Sorted`, a list with handles to drag or to press.
- `Feel`: what the hand and the ear get for a key; `Sounds` computes our own sounds of the keys, so none is recorded nor
  carried, and `FeelRows` tries both in the settings.
- `FieldKeys`: « / », « @ » and « .com » beside Space where the field asks for them, and what a long press on a digit gives;
  `Palm`: what is no finger, from the size of the touch; `Walk`: whether the user walks, to aim wider, off at first.
- `Eraser`: Backspace held, and the finger that slides from it to remove words and give them back.
- `Dictee`: the dictation with an engine of the phone; `Dictated` tells the signs and the orders said aloud (their names are
  `dictation.json` of the touch-keyboard package), `Speech` puts them in the field, `Offline` says what works without the network.
- `Lying`: the settings as a screen on its side, or an unfolded one, sees them, with sizes of its own.
- `Physical`: a Bluetooth or USB keyboard. Each key goes through the tap-hold engine of the
  [tap-hold package](../../../../packages/features/tap-hold/README.md), then writes with the layout or reaches the
  application, as Android gave it when nothing changed it. `Places` names the keys by their scan code and holds the shapes
  (ISO, ANSI, Apple), `Keyboards` what each keyboard keeps, `Roles` the keys with two roles or several taps, `HomeKeys` the letters that hold a modifier, `Navigation` the layer
  and what the user changed on it, `PhysicalPage` their settings. All but the layouts are off until asked for.
- `SystemLayouts`: the name under which Android finds the layouts of `data/system-layouts.json` for its own settings,
  written as key character maps by `tools/make-system-layouts.cjs`. They serve a game, a terminal or the locked screen,
  where no keyboard application writes; one character for each key, and no layout whose accents wait behind a « 1dk ».
- `Shortcuts`: the actions of Ctrl or Alt with a key of a physical keyboard, and of two modifiers struck together; what no
  action takes reaches the application.
- `Needs`: the actions with something given, a pair of signs, an application, a link, a workflow; `ActionPick` asks for it.
  `Workflows` holds those of the user, written as the computers write theirs, and runs one with the engine of the workflows package until the keys leave.
- `Keylayout` reads a macOS layout as the computers do, through the rows and the states of `MacLayout`.
- `Modifiers`: the row of a terminal, whose keys reach the application as key events; Ctrl and Alt wait for one key.
- `Aims`: where this user touches each key and how far its area moves; its file `touches` holds a count and two means
  per key, stays on the device and in its backups, and learns nothing in a password. `AimsPicture` shows it in the settings.
- `Stats`: the typing statistics, on until turned off: five numbers per day in the file `typing`, as the computers count
  them, never the text, on the device and in its backups only; nothing in a password or private field. `StatsPage` shows and
  erases them.
- `Names`: the names of the contacts and of the applications as known words, each off until asked for; they are read into
  memory, written nowhere, and never learned.
- `Glide`: which word a finger drew over the keys, on any layout; `Drawn` holds its words and listens to the text before
  ([method and measures](../../../../packages/features/touch-keyboard/docs/swipe-typing.md)).
- `Big`: a board of few big keys, which comes with a layout of its own; `Stroke` reads the finger (touch, slide, slide
  back, circle), `Guess` writes the word of keys with several letters, `Practice` is the training screen and
  `BoardPicture` the drawing in the list ([boards](../../../../packages/features/touch-keyboard/docs/boards.md)).
- `Way`: boards whose keys are only a part of a letter, `Morse`, `Braille` (`BrailleCode` holds its codes, `BrailleWords`
  reads the contracted ones), `Chords`, `Pen` and `Loops` (`Loop` follows the finger, `LoopFace` draws the area); `Scan`: one button for all
  ([ways to write](../../../../packages/features/touch-keyboard/docs/ways.md)).
- `Speller`: the spell checker of Android, over the words of the keyboard while it lives (`Lexicon`), or its own.
- `Emojis`: the page of emojis, with `EmojiRows` (the list, whose cells are plain views that share one brush), `EmojiTones` (the skin tones), `Emoji` (the list of Unicode and the search), `EmojiNames` (their names and keywords, an index that `tools/emoji-names.mjs` packs) and `EmojiUses`
  (the most used ones, whose counts fade by half in two weeks).
- `ClipPage`: the page of copied texts, with `ClipRows` and `ClipCell` (its three styles), `ClipChips` and
  `ClipFilter` (groups, days, hours, applications, words), `ClipKind` (links, addresses, colors, codes) and `Clips` (what is
  kept). `ClipOrder` is where the pinned ones are put in order; `ClipTips` is what the bar offers of them.
- `ClipParts`: the link, the code, the date… that a longer copy holds. `ClipLinks`: its links without their trackers. Both
  read their rules in `packages/services/clipboard/catalog/common/clipboard.json`, written by hand.
- `ClipPictures`: the pictures copied in other applications, kept unless turned off, within limits of number, weight and age.
- `Memes`: the user's own pictures, found by the words they give them (`MemesPage`), in the page of the GIFs without asking
  any site. `Sticker` makes a sticker of one: only a plain background is removed, as telling a subject from any other takes a
  model of tens of megabytes, and Android has none of its own to lend. The one of Google (ML Kit) comes through the Google Play
  services: a closed library, absent from the phones without them. `Fit` turns a picture into a form the field takes.
- Several copies chosen together, texts and pictures, are given in their order (`Clavier.give`): `Fit` makes every picture
  ready first, and those the field refuses go to the clipboard as one copy.
- `ClipLimits`: when each copy leaves. The copies marked as sensitive and those of a password field have a time of their own;
  they are written in a `Vault`, a file encrypted with a key of the Android Keystore, and `Forget` removes them on time
  through an alarm of Android, even when no keyboard opens. After a restart of the phone they go when the keyboard starts.
- `Sealed`: the files of the pictures marked as sensitive, encrypted with the same key, 16 MB at most each. They are only in clear in
  memory, and an application reads one through a pipe (`Partage`).
- `Typed`: the passwords typed, off until asked for, offered again in the same application only; in a `Vault` too.
- `ClipSafe`: the rows of the settings that tell the room the history takes and empty it.
- `ClipFile`: the history on the disk. It is read while the keys are already there and written off the thread that draws,
  the last list only. With 5,000 copies of 200 letters it opens as fast as with 50, a letter of a search takes 3 ms
  on a computer, and it holds 6 MB of memory.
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

R8 packs the classes: it leaves out what nothing calls and renames nothing (`data/shrink.pro`). A class found by its
name alone needs a line there. R8 also joins classes that look alike, so a crash report may name another one: the mapping of the same version gives the true class and line. Each release holds it as
`Ergoptia-android-mapping.txt.gz`, outside the APK, a build leaves it in `out/mapping.txt`, and the App Bundle carries
it for the Play Store. Once it is unpacked, with the jar of R8 that `tools/libraries.json` names:
`java -cp <r8.jar> com.android.tools.r8.retrace.Retrace mapping.txt report.txt`.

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
display, a key, a layer, its drawing, its memory and each part of the APK; and, in `Pages.java`, its pages, a word drawn
over the keys, an hour of typing and what it does once hidden. `-- --where` also tells which lines allocate and which
take the time, step by step. Save a run with `-- --save=<file>`,
change one thing, then compare with `-- --against=<file>`. The times are those of the computer and only compare two
versions; the bytes and the questions asked to the application are the same on a phone, where each question
waits for another process.

### What it costs

Measured on 2026-12-27 on the four cores of a cloud machine, before and after the pass that removed the work done twice.
A memory is what Java takes back once the thing is dropped, counted by a collector that leaves no dead space: the same
code gives the same bytes, and a measure that moves is refused. The bytes, the questions and the wake-ups are those of a phone, and `tests/budgets.json` holds them; the times only
compare two versions, and a slow phone takes several times more.

| Step                                      | Bytes before | Bytes now |  Median |    95th |   Worst |
| ----------------------------------------- | -----------: | --------: | ------: | ------: | ------: |
| A key, from the finger to the suggestions |     66.5 KiB |  49.6 KiB | 0.90 ms | 3.99 ms | 13.6 ms |
| A key, from the finger to its letter      |              |           | 0.14 ms | 1.17 ms |  6.0 ms |
| Space, with its correction                |              |           | 0.63 ms | 4.72 ms |  6.0 ms |
| The drawing after a key                   |      4.5 KiB |   1.6 KiB | 0.55 ms | 3.36 ms | 85.6 ms |
| A frame where nothing changed             |      2.9 KiB |   0.8 KiB | 0.20 ms | 0.71 ms |  5.2 ms |
| Another layer, drawn                      |      4.9 KiB |   2.5 KiB | 0.15 ms | 0.28 ms | 0.31 ms |
| A word drawn over the keys, to its text   |    439.1 KiB |  55.6 KiB | 5.07 ms | 9.40 ms | 12.3 ms |
| The keyboard shown again                  |     54.5 KiB |  24.8 KiB | 0.97 ms | 1.62 ms |  6.1 ms |
| The keyboard hidden                       |      0.4 KiB |   0.3 KiB | 0.30 ms | 0.65 ms |  1.9 ms |
| One move of a floating keyboard           |            0 |         0 | 0.02 ms | 0.02 ms | 0.06 ms |

Hidden, it wakes the phone zero times. An hour of typing leaves about 0.1 MiB, all of it caches that fill once. When Android lacks memory it gives back what can be read again (`Clavier.onTrimMemory`): 6 MiB of objects when words are drawn over the keys, which is off by default, and only 0.6 MiB of the 36.7 MiB of the whole process on an emulated Android 14 with the usual settings. The words of two
languages take 4.6 MiB and the hotstrings 1.2 MiB. The light APK weighs 0.8 MiB, of which the code is 0.55, the emojis 0.07 and the usual layouts 0.07; the complete one weighs 12.3 MiB and its fonts of emojis.
The pages (emojis, copied texts, layouts, settings) are timed too, but almost all they allocate is the simulator's: only
their change means something. The settings used to make their first page twice and now make it once.

On an emulated Android 14 (`tools/measure-frames.cjs`, 2026-12-27) a key takes 1.07 frames. The main thread spends 0.55 ms
on each (median; 95th 2.3 ms, worst 7.0 ms), and the keyboard hidden for 20 seconds uses no processor time. It holds 31 MiB
shown and 36 MiB just after it hides. The emulator draws without a graphics processor, so the whole time of a frame (about
60 ms there) says nothing of a phone.

`tools/measure-opening.cjs` times the first opening there. On 2026-12-27 the main thread took 121 ms after an install and
58 ms after a restart on Android 14, 105 and 60 ms on Android 8 (medians). The words were ready 0.8 s after an install, which
unpacks and prepares them once, and under 0.1 s after a restart. The emojis took 0.1 to 0.4 s of another thread at each
start; they are now read at the first word that may name one.

Three things were made lighter on 2026-12-29, measured on a computer only: the emulated phones have not timed them yet.

| Step                                          |     Before |       Now |
| --------------------------------------------- | ---------: | --------: |
| Preparing French and English after an install |     246 ms |    157 ms |
| The service created, once the process is warm |  4,770 KiB | 4,371 KiB |
| The page of emojis opened and drawn           | 32,073 KiB | 9,153 KiB |

The rarer layouts, the hotstrings of each language and the names of the emojis left the application on 2026-12-30
([language files](../../../../packages/features/touch-keyboard/docs/language-files.md)). Same bench, before and after:

| Step                                 |    Before |       Now |
| ------------------------------------ | --------: | --------: |
| The light APK, whole                 | 1,110 KiB |   816 KiB |
| The service created, once it is warm | 4,370 KiB | 4,323 KiB |
| The first display, by a new process  | 9,363 KiB | 8,328 KiB |
| The keys made                        |   716 KiB |   660 KiB |
| A key, from the finger to its tips   |  49.1 KiB |  49.0 KiB |

Two languages are read at a time, each part of a file straight where it stays, and the network is only watched two
seconds after the start (`Downloads.LISTENS_AFTER`).

`npm run pictures:android` draws the pictures of the website again, light and dark, from
the keyboard of this source (`tests/pictures/Pictures.java`). Run it when the look changes;
it fails when the keyboard no longer does what a caption of the site says.

`.github/workflows/android-emulator.yml` types on emulated phones, from the oldest Android the app accepts to the newest; its input `systems` tries fewer of them again after a repair.
`tests/device` is a probe that runs inside the keyboard's process: `tools/type-on-systems.cjs` asks it for the insets,
the views and the places of the keys, with gestures and with three buttons, upright and on the side, and fails when a key
lies under the bar of Android. `tools/restore-backup.cjs` has Android back the keyboard up, installs it anew and reads
what came back. `tools/type-with-keyboard.cjs` types with a hardware keyboard, by the kernel of the
phone, so with the scan codes and the times a Bluetooth one gives. Since Android 15, a keyboard nobody set up gets the
layout of the language of the keyboard in use, so an AZERTY one with ours: Ctrl and the place of Q then selects all.
`tools/install-over.cjs` installs the complete application over the light one, then the light one over it, and reads what
the phone kept. `tools/type-from-bundle.cjs` types with the APKs made from the App Bundle, and
`tools/type-in-fields.cjs` in the fields of real applications. `tools/measure-frames.cjs` reads what Android itself counts while
a sentence is typed: frames, memory shown and hidden, and the processor used once hidden, which fails when it is not at rest.

`tools/build-bundle.cjs` packs the same build as the App Bundle Google Play asks for; a release keeps it with its run
(`android-app-bundle`). `store/` holds the texts of the store page, and `docs/howto/publish-on-google-play.md` the steps.

A release is signed with the repository secrets `ANDROID_KEYSTORE_BASE64` and
`ANDROID_KEYSTORE_PASS`; `node tools/build/android.cjs check-key` says whether a keystore can
sign. A stable release stops without both APKs; a prerelease goes on without them and says so. The version is the one of `data/release.json`, whose `code`
must grow with each published version.

Two applications come from the same code: `Ergoptia-android.apk`, which carries the files of every language and the font of
every emoji style, and `Ergoptia-android-light.apk`, which downloads them. The first is the second with those files
added (`tools/carried-files.cjs`), and nothing else: a build that finds more stops. Each installs over the other.
The complete one is made unless `PHONE_DATA=light` asks for the other, and `PHONE_LANGUAGES=fr,en` makes a smaller one:
`ANDROID_KEYSTORE=… ANDROID_KEYSTORE_PASS=… PHONE_FONTS_FOLDER=… node tools/build/android.cjs release <folder>`. The fonts
come from `make-emoji-fonts.mjs <folder> --carried`. It takes the published files, so it stops until
some are published; a build for a prerelease (`PHONE_FILES_RELEASE=<tag>`) takes those of that prerelease from
`PHONE_FILES_FOLDER`, and `node tools/build/android.cjs read` has the application read them there first. A trial build (`--test-key`) makes the files from this repository instead, signed by a key of its own.
The tests and the measures run on the light one, and weigh both.

The texts are French only for now.

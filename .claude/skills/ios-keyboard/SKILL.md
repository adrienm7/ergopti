---
name: ios-keyboard
description: Apply the iOS keyboard's rules (Swift without dependency, core decisions without UIKit so they test on Linux, settings read from the shared catalogue, adapters only in the app folder). Use when writing, editing or reviewing Swift under apps/ergoptia/src/ios, or for "clavier iOS", "iPhone", "bug iOS", "fix the iOS keyboard".
---

# iOS keyboard

A keyboard extension in Swift without dependency. `src/core/` decides without
UIKit, so `npm run test:ios` runs its tests on Linux too;
`npm run test:ios-simulator` needs a Mac.

## This folder holds adapters only

`apps/ergoptia/src/ios` holds what calls iOS: the extension, the views, the
app, the files. What both phones or every system share is not written here
(skill `shared-first`):

- Settings, their defaults and their lists are read from the touch-keyboard
  catalogue (`packages/features/touch-keyboard/catalog/common/settings`);
  `apps/ergoptia/src/ios/data/settings.toml` only names its rows, and gives what iOS alone has.
- An engine (sums, words, glide, emoji search, hotstrings matching) moves to
  the shared Rust core (`docs/plans/shared-core.md`), linked as a static
  library, and replays the shared case file; do not grow a Swift-only engine.

## The keyboard is drawn first

iOS shows its own keyboard, until the field is left, when ours takes about three
seconds. Only what the first drawing shows is read before it, through
`Carried.swift` in the core, and `OpeningTests` holds its time in a budget on
Linux. The rest (hotstrings, emojis) goes in `readTheRest()` of
`KeyboardViewController.swift`, and the release run on a simulator refuses it
earlier. What does not change is kept for the next opening (`Kept`): iOS keeps
the process. The log says how long each part took, « built in ».

## Every line and branch of the core is run by a test

`npm run test:ios` measures `src/core/` and the word engine, and refuses a file
that has more unrun places than `apps/ergoptia/src/ios/tests/coverage.json`
admits (`tools/coverage/phones/`). The rules are those of skill
`android-keyboard`: a test that checks a result, else the code goes, else a
reason in `coverage-reasons.json`; `-- --places` and `-- --raise` work alike.

`src/app/`, `src/keyboard/` and `src/shared/` need UIKit: on Linux `test:ios`
only finds in them a name nothing declares (`tools/lib/ios-names.cjs`). A name
of Apple used for the first time goes in
`apps/ergoptia/src/ios/tests/apple-names.txt`. A wrong
argument or type is found by a Mac alone: `ios-keyboard.yml` with `what: build`
says it in some minutes, and runs for each push of dev that reaches the app.
Ask for it before any change of these folders is joined.

A page of the app or of the keyboard is tested alone in `apps/ergoptia/src/ios/tests/screens/`
(`what: screens`): `Reader` gives what VoiceOver reads, in its order, and touches
a button by its identifier. Assert what the user sees or hears, and what a touch
keeps: a test that only shows a view counts for nothing. No keyboard is opened
there, and no text is typed: the search and the names are written by `Keys`. What
needs the real keyboard stays in `apps/ergoptia/src/ios/tests/ui/`.

Only the simulator run on Apple silicon notes which of their lines run, and it refuses nothing. The
job « Add up the lines the simulators ran » lists them by file on the page of the
run (`tools/coverage/phones/screens.cjs`), the parts added together. iOS starts
the keyboard and ends it, so the keyboard writes its own measure when it appears
and when it leaves (`RunLines.swift`, in that build alone). No Mac has run this
yet. A decision made there is still best moved to `src/core/`.

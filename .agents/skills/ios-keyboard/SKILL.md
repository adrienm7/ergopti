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

## Every line and branch of the core is run by a test

`npm run test:ios` measures `src/core/` and the word engine, and refuses a file
that has more unrun places than `apps/ergoptia/src/ios/tests/coverage.json`
admits (`tools/coverage/phones/`). The rules are those of skill
`android-keyboard`: a test that checks a result, else the code goes, else a
reason in `coverage-reasons.json`; `-- --places` and `-- --raise` work alike.

`src/app/`, `src/keyboard/` and `src/shared/` need UIKit: nothing measures them
yet. Only the simulator run on a Mac could, and this is not tried:

- `src/app/` and what it uses of `src/shared/`: `-enableCodeCoverage YES` on
  both `xcodebuild` calls of `run-simulator.mjs`, then
  `xcrun xccov view --report --json` on each result.
- `src/keyboard/`: iOS starts the extension, not the test, and kills it without
  its exit handlers. A build for the measure must call
  `__llvm_profile_write_file()` when the keyboard disappears, into the shared
  container, where the run collects the file for `llvm-cov`.
- Until then a decision made there is out of reach: move it to `src/core/`.

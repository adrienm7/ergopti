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
  The pages, their order and what iOS lacks are in `pages.json` (skill `shared-first`).
- An engine (sums, words, glide, emoji search, hotstrings matching) moves to
  the shared Rust core (`docs/plans/shared-core.md`), linked as a static
  library, and replays the shared case file; do not grow a Swift-only engine.

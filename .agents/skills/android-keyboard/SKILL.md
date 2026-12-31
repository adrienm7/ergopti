---
name: android-keyboard
description: Apply the Android keyboard's rules (plain Java without dependency, shared data compiled by make-data.cjs into Shared, settings defaults read from Shared.Defaults, adapters only in the app folder, the Robolectric suite). Use when writing, editing or reviewing Java under apps/ergoptia/src/android, or for "clavier Android", "bug Android", "fix the Android keyboard".
---

# Android keyboard

The keyboard is plain Java without dependency, built by `tools/build/mobile/android.cjs`
(javac, d8, aapt) and tested under Robolectric with `npm run test:android`.

## This folder holds adapters only

`apps/ergoptia/src/android` holds what calls Android: the input method, the
views, the settings screens, the files. What both phones or every system share
is not written here (skill `shared-first`):

- Data lives in the packages (`packages/features/touch-keyboard/catalog`, the
  clipboard and layouts catalogues). `apps/ergoptia/src/android/tools/make-data.cjs` compiles it into the
  class `Shared`; a name that is gone stops the build.
- A setting's default is `Shared.Defaults.<ID>`, generated from
  `packages/features/touch-keyboard/catalog/common/settings/pages.json`: `prefs.getBoolean("caps", Shared.Defaults.CAPS)`,
  never a literal or a hand constant. `npm run test:phone-setting-defaults`
  refuses a new copy; the old ones are a ratchet that only goes down.
- An engine (sums, words, glide, emoji search, hotstrings matching) moves to
  the shared Rust core (`docs/plans/shared-core.md`), called through JNI, and
  replays the shared case file; do not grow a Java-only engine.

## Every line and branch is run by a test

`npm run test:android` measures what its suites run and refuses a file that has
more unrun places than `apps/ergoptia/src/android/tests/coverage.json` admits
(`tools/coverage/phones/`).

- A new line or side of a condition comes with a test that checks a result.
  `npm run test:android -- --places` prints what no test runs.
- What no input reaches is removed. What must stay (an API that may answer
  null, a line for real hardware) gets a reason in `coverage-reasons.json`,
  which names its exact text; a reason that matches nothing is refused.
- `npm run test:android -- --raise` writes the counts that went down. It also
  tightens the time budgets: leave those out when the machine is slow.

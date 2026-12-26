<!-- packages/services/updater/README.md -->

# @ergopti/updater

Decides whether a release is newer than the installed one, and when to look for one.

- **Version ordering**: the SemVer order, prereleases included, exact even for numbers above 2^53. A tag that is not
  a version is never « newer », so an odd tag cannot start an update.
- **Check schedule** (`@ergopti/updater/schedule`): when the next check is due, from the last success, the failures
  since and the time the app started.

Both are pure functions: no network, no timer, no dependency. Downloading and installing stay yours.

```sh
npm install @ergopti/updater
```

<!-- example -->

```js
import { compareVersions, isNewerVersion } from '@ergopti/updater';

console.log(isNewerVersion('v2.5.0', '2.5.0-dev.4'));
console.log(isNewerVersion('nightly', '2.5.0'));
console.log(['2.5.0', '2.5.0-dev.10', '2.4.9', '2.5.0-dev.9'].sort(compareVersions).join(' < '));
```

It prints:

```text
true
false
2.4.9 < 2.5.0-dev.9 < 2.5.0-dev.10 < 2.5.0
```

The 0.x versions may still change their API; the [changelog](CHANGELOG.md) says how. The package comes from
[Ergopti](https://github.com/adrienm7/ergopti), an ergonomic layout and its apps.

## Purpose

Each driver checks the releases of its channel on a schedule, verifies the
signature of the asset it downloads and installs it: in place on Windows and
Linux (the AppImage, the archives and their native publication helper), and
through Sparkle on macOS. This package holds the shared engine (release
parsing, sources, install budgets, channels, schedule), the shared data, and
each driver's engine and adapters. The update check dialog, the changelog
and download windows and the About menu are views and stay in the app
(restructure plan section 9.2).

The drivers still load these files from the app tree, under `updater/` of
the shared and per-driver folders: each is a generated mount of this package
(manifest/paths.json `mounts`, restructure plan section 9.12), byte-identical,
so the Lua module names, the AutoHotkey includes, the Windows source seals
and the bundles are unchanged. Edit the files here, never a mount;
`npm run gen` and the pre-commit hook rewrite it.

## Public API

The public entry is `src/common/data/version.js`, the canonical version
ordering every driver replays (`catalog/common/version_vectors.json`);
`src/common/data/schedule.js` is the check schedule. `src/common/engine/` is
the shared Lua engine, and `src/<os>/engine/` and `src/<os>/adapters/` hold
each driver's side (`src/linux/native/` the archive publication helper in C).

npm receives the two JavaScript files alone.

## Data

`catalog/common/` holds the hand-edited JSON: `channels.json` (the update
channels), `defaults.json`, `asset_signing.json`, the Windows release
toolchain pin, the AppImage recipient libraries, the shared test vectors
(`*_vectors.json`) and its README. `_generated/macos/adapters/release_stage.sh`
is the macOS staging script whose proxy expansions the codegen writes.

## Tests

Run the module's tests from the repository root:

```sh
npm run test:version-compare-contract
```

`test:update-channels-contract`, `test:update-schedule-contract`,
`test:release-install-contract` and `test:update-asset-signature` cover the
rest of the shared contract. `tests/common/unit/` holds the feeds, release
bodies and check sessions every driver replays; each driver's updater tests still live in its
`tests/` folder and run on its own system.

## How to add…

- A channel: add it to `catalog/common/channels.json` and its cases to
  `catalog/common/channel_vectors.json`, then run `npm run gen` and
  `npm run test:update-channels-contract`.
- A version rule: change `src/common/data/version.js` and every driver's
  ordering together, with cases in `catalog/common/version_vectors.json`.

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/repository/codegen-competitors-readme.cjs`.

- **[Sparkle](https://sparkle-project.org/)**, compared with Sparkle 2.11.0 on 2026-12-21 (macOS; open-source, free).
- **[WinSparkle](https://winsparkle.org/)**, compared with WinSparkle 0.9.4 on 2026-12-21 (Windows; open-source, free).

<!-- competitors:end -->

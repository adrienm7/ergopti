<!-- packages/features/gestures/README.md -->

# @ergopti/gestures

Turns touchpad taps and swipes into the actions the user assigned: the shared
direction, step and sensitivity rules, and each driver's reader and engine.

## Purpose

Each driver reads the touchpad its own way: raw input and the precision
touchpad settings on Windows, the private multi-touch frames on macOS, evdev
multi-touch slots on Linux. This package holds those readers, the rules they
share (when travel is a direction, when a continuous gesture steps again, how
sensitive a swipe is) and the engine that runs the action of each slot. The
gesture menus and the conflict notices are views and stay in the app, and so
does the catalogue of assignable actions.

The drivers still load these files from the app tree, under `gestures/` of the
shared and per-driver folders: each is a generated mount of this package
(manifest/paths.json `mounts`, restructure plan section 9.12), byte-identical,
so the Lua module names, the AutoHotkey includes and the bundles are
unchanged. Edit the files here, never a mount; `npm run gen` and the
pre-commit hook rewrite it.

## Public API

The public entry is `src/common/direction.lua`, the direction classifier.
`src/common/incremental.lua` is the step rule, `src/common/sensitivity.lua` the
sensitivity options and `src/common/contact_join.lua` the late-finger rule.
Windows ports the first two to AutoHotkey (`src/windows/engine/direction.ahk`,
`incremental.ahk`) and replays the same cases. `src/<os>/engine/` and
`src/<os>/adapters/` hold each driver's side.

The shared rules read `settings.engine.value_check` from the app's shared
tree, and the driver engines the app's logger, settings and shortcuts modules.

## Data

`src/windows/adapters/precision_touchpad_registry.toml` lists the Windows
touchpad settings the driver backs up and changes;
`tools/codegen/actions/codegen-touchpad-registry.cjs` projects it to AutoHotkey. The
slots and their defaults are settings of the app's features manifest.

## Tests

Run the module's tests from the repository root:

```sh
npm run test:gesture-slots-single-source
```

`tests/common/unit/` holds the direction and step cases the three drivers
replay. `test:gesture-defaults-single-source` checks the defaults; each
driver's gesture tests still live in its `tests/` folder and run on its own
system.

## How to add…

- A direction or step rule: change `src/common/direction.lua` or
  `incremental.lua` and its AutoHotkey port together, with a case in
  `tests/common/unit/`.
- A Windows touchpad setting: add it to
  `src/windows/adapters/precision_touchpad_registry.toml`, then run
  `npm run gen`.

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/repository/codegen-competitors-readme.cjs`.

- **[BetterTouchTool](https://folivora.ai/)**, compared with BetterTouchTool 6.1247 on 2026-12-21 (macOS; proprietary, $15 one-time (2 years of updates); $25 lifetime).
  Shared facts: [apps/ergoptia](../../../apps/ergoptia/competitors.json).
  - Does better: A gesture can do something else in each app.
- **[Touchégg](https://github.com/JoseExposito/touchegg)**, compared with Touchégg 2.0.18 on 2026-12-22 (Linux; open-source, free).
  - Does better: Reads pinch gestures.
  - Does better: Animates a window as the fingers move.

<!-- competitors:end -->

<!-- packages/features/workflows/README.md -->

# @ergopti/workflows

Runs the sequences of steps a user builds: keys, text, clicks, waits, screen
checks and commands.

## Purpose

A workflow is a named list of steps, run like any other action: from a shortcut,
a gesture, a held key or a hotstring. Steps can depend on a condition, repeat, and
keep a value for a later step. This package checks a workflow, runs it step by
step, stops it when a step takes too long, and asks before an imported one runs a
command.

The three systems share one model and one interpreter: macOS and Linux run the
Lua code, Windows an AutoHotkey port of it, and the same cases check both. The
editor window stays in the application.

Android runs a Java port, `src/android/engine/`, which replays the same cases.
`catalog/common/phone.json` names the steps a phone does and says why the others
do not run there; a workflow with one of these is refused before it starts. The
keyboard keeps the same file as the computers and runs one workflow at a time,
never in a password field. iOS runs none yet.

The drivers still load these files from the app tree, under `shortcuts/` of the
shared and per-driver folders: each is a generated mount of this package
(manifest/paths.json `mounts`, restructure plan section 9.12), byte-identical, so
the Lua module names, the AutoHotkey includes and the bundles are unchanged. Edit
the files here, never a mount; `npm run gen` and the pre-commit hook rewrite it.

## Public API

The public entry is `src/common/engine/model.lua`: the check of a workflow file.
`interpreter.lua` turns the steps into effects and `runner.lua` gives them their
deadlines. `src/windows/engine/` holds the AutoHotkey port; the `workflows.lua` of
`src/macos/engine/` and `src/linux/engine/` carries out the effects.

## Data

`catalog/common/steps.json` lists the kinds of step, their fields and their
limits; its README describes the file a user can export.

## Tests

Run the module's test from the repository root:

```sh
npm run test:workflow-model-vectors
```

`tests/common/unit/` holds the cases the drivers replay. Each driver's own tests
still live in its `tests/` folder and run on its own system.

## How to add…

- A kind of step: declare it in `catalog/common/steps.json`, give it its effect in
  `src/common/engine/interpreter.lua` and in the AutoHotkey port, then add a case
  to `tests/common/unit/interpreter_vectors.json`. Say in
  `catalog/common/phone.json` whether a phone does it, or why not.

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/repository/codegen-competitors-readme.cjs`.

- **[Keyboard Maestro](https://www.keyboardmaestro.com/main/)**, compared with Keyboard Maestro 11.1.1 on 2026-12-21 (macOS; proprietary, $36 one-time).
  Shared facts: [apps/ergoptia](../../../apps/ergoptia/competitors.json).
  - Does better: Records what you do to create the actions of a macro.
  - Does better: Runs a macro at a set time.
- **[Power Automate for desktop](https://learn.microsoft.com/en-us/power-automate/desktop-flows/introduction)**, compared with Power Automate for desktop 2.69 on 2026-12-24 (Windows; proprietary, included in Windows 11).
  - Does better: Records what you do to create a flow.
  - Does better: Acts on the buttons and fields of a window, not only on its image.

<!-- competitors:end -->

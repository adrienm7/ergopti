# ErgoptiPlus — Windows driver (AutoHotkey v2)

The Windows implementation of ErgoptiPlus.

> **The three driver trees do not currently mirror each other.** Measured: of 53
> distinct depth-≤2 subdirectories across `windows/`, `macos/` and `linux/`, only
> 10 are present in all three (18.9 % tree identity). Making them identical is
> measured by `tools/test/test-driver-tree-parity.cjs`
> (invariant I1). Until that lands, use the cross-driver path table in
> [`docs/ERGOPTI_PLUS.md`](../../../../docs/ERGOPTI_PLUS.md) §2.1 to locate the
> counterpart of a file — do not assume the same relative path.
>
> Two name collisions to know before navigating: `layouts/engine/` is the
> **physical layout remap** here and the **hotstring expansion engine** on macOS;
> `settings/engine/registry.ahk` is a **Windows-registry** wrapper while
> `packages/features/hotstrings/src/macos/engine/expander/registry.lua` is the **hotstring registry**.

## Entry point

`Ergoptia.ahk` is the driver entry: directives, the `#Include` manifest, the
global error net (armed via `OnError`), and the boot orchestration (config load,
feature-map build, layout probes, hotkey registration, deferred post-"ready"
tasks). It holds **only** orchestration — feature logic lives in the modules it
includes.

> Source-file rule: AHK v2 files MUST be UTF-8 **with BOM** and **LF** line
> endings. Without the BOM the parser silently aborts mid-file; the LF rule keeps
> one line-ending convention across the repo so no mixed-ending parser edge case
> can hide a test. Edit with tooling that preserves both; never append via a POSIX
> `cat >>`. The suite enforces it (`npm run test:ahk-encoding`).

## Developer mode

`powershell -ExecutionPolicy Bypass -File tools\dev\run-app\run-windows-dev.ps1` (from
the clone root, or `npm run dev:windows`) asks a running ErgoptiPlus to close,
then runs this `Ergoptia.ahk` with AutoHotkey v2 x64 and the same `vendor\`
helpers, AI runtimes and `%LOCALAPPDATA%\Ergoptia\paths.toml` as the exe. A saved
driver `.ahk` reloads it (`core/lifecycle/engine/dev_source.ahk`), as does the tray's Reload; the
updater stays off. See `apps/ergoptia/docs/design/developer-mode.md`.

## Layout

| Path                 | Role                                                                                                                                                                                             |
| -------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `Ergoptia.ahk`       | Thin entry: directives + include manifest + error net + boot.                                                                                                                                    |
| `adapters/`          | OS-isolation layer — every `DllCall`, `Send*`, `WinGet*`, file/COM call lives here (one file per port of `common/core/ports/contracts.json`), so domain code stays OS-agnostic.                  |
| `infra/`             | Infrastructure helpers (no UI windows): boot, configuration, logger, paths, registry. Foldered submodules (`hotstrings/engine/`, `metrics/engine/`, `core/timing/engine/`) for the large ones.   |
| `modules/<feature>/` | One folder per feature (`gestures/`, `keystats/`, `keymap/`, `llm/`, `tap_holds/`, `shortcuts/`, …).                                                                                             |
| `ui/<window>/`       | One folder per UI window (`menu/`, `tooltip/`, `onboarding/`, `healthcheck/`, `changelog/`, `spotlight/`, `wpm/`, `model_browser/`, `hotstrings_config_window/`), each with an `init.ahk` index. |
| `build/`             | Untracked build output (compiled bundle).                                                                                                                                                        |
| `_generated/`        | Codegen output — never hand-edited (regenerated from `common/`).                                                                                                                                 |
| `tests/`             | `meta/` (source-introspection guards), unit/integration tests, `e2e/`, `helpers/`, `stubs/`.                                                                                                     |

## Running the tests

The canonical commands for every layer (AHK, Lua, JS, encoding) live in
[`../../../../docs/TESTING.md`](../../../../docs/TESTING.md). In short, the AHK suite
is run by pointing AutoHotkey64 at the runner:

```
& "C:\Program Files\AutoHotkey\v2.0.x\AutoHotkey64.exe" /ErrorStdOut tests\run_all.ahk
```

To syntax-check the full include graph, compile it with `Ahk2Exe` (`/in Ergoptia.ahk /out %TEMP%\probe.exe`, exit 17 on a syntax error). Never use `/validate`: the flag is ignored and the script RUNS
without launching the driver.

## Conventions

Repository-wide delivery rules live in [`AGENTS.md`](../../../../AGENTS.md),
Windows semantics in the
[`ahk-driver` skill](../../../../.agents/skills/ahk-driver/SKILL.md), and logging
in the shared [`logger contract`](../common/core/logger/data/SPEC.md).
Hard-won gotchas live in
[`../../../../docs/memory/README.md`](../../../../docs/memory/README.md). Work that is
known but not done lives in the gate that measures it: each ratchet under
`tools/test/` carries its own count and, in its header, what would move it.

## Generated files

`_generated/` holds what the build writes for this system; never edit it by hand.
`tools/build/generators/generators.cjs` names the script of each file, and `npm run gen`
runs them all. What a reader may miss:

- `personal_shortcuts.ahk` is not in the repository: the editor of personal shortcuts writes
  it on the user's computer.
- `prompt_builder.ahk` is the shared Lua module translated, since AutoHotkey cannot require
  a Lua file.
- `exe_version_info.ahk` holds compiler directives only.
- `registry_limits.ahk` holds the byte limits read before the timing registry loads.

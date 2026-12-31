---
name: linux-driver
description: Apply the Linux driver's LuaJIT, evdev, uinput, command-resolver and tap-hold engine invariants. Use when writing, editing, or reviewing Lua under apps/ergoptia/src/linux, or for "corrige le driver Linux", "bug Linux", "fix the Linux daemon", "tap-hold on Linux".
---

# Linux driver foot-guns

Universal code rules live in `AGENTS.md`; the strict convention lint is the
formatting authority. This file covers what has actually gone wrong, or is
provably wrong today, in the Linux driver. Paths are relative to
`apps/ergoptia/src/linux/`. A skill is read as current, so verify a claim before
acting on it and correct this file when it is wrong; the stale-reference gate
(`npm run test:agent-skills-references`) catches moved paths, not changed
behavior.

## This folder holds adapters only

The Linux folder (`src/linux`, in the app and in every package) holds only what calls evdev, uinput, D-Bus and the desktops: hooks, injection, windows, menus,
files, permissions. A rule table, a list of words or keys, a default, a limit
or a text found here belongs in its module's catalogue, generated into this
system; an engine (parsing, matching, correcting, deciding) belongs in the
shared core. Follow skill `shared-first` before adding a behavior here.

## What still holds

### No login shell; every program through the trusted resolver

A user's aliases and PATH must never change what the daemon runs
(`decision-absolute-command-paths` in `docs/memory/maintainer-decisions.md`).
Never run `sh`/`bash` with `-l` or `-i`; user actions and workflow steps run
`/bin/sh -c`. A `/usr/bin/<tool>` literal is not safe here (NixOS has none):
name a program with `require("core.process.engine.system_commands").path(name)`
when the command is built, never at module load, where a missing optional
tool would stop the daemon. Only `/bin/sh` and `/usr/bin/env` may be
literal. A capability probe is `ShellRunner.has_command(name)` (or
`SystemCommands.has`), which asks the same resolver; never a `command -v`
of your own. Inside a Flatpak the resolver trusts read-only `/app` and
`/usr` mounts instead of root ownership. A new process (a worker, a child
`luajit -e`) owns its resolver's `init`. A test declares the programs a
fixture has with `helpers.with_available_programs`, or swaps the resolver's
answer for a stand-in; it never prepends a folder to PATH or answers a
`command -v` line, which production no longer runs. A shell text kept in a
constant or table writes a program as `@{name}` and is passed through
`SystemCommands.fill` when it runs; an absent program then exits 127, so an
`a || b` cascade goes on. The installer scripts are
still `pending` in `tools/test/absolute-command-paths-allowlist.json`; never
add a new bare name to a pending file: the gate counts them.

### CI runs LuaJIT and exercises both event backends

`npm run test:linux` probes `luajit`, then `lua5.4`, then `lua`. Develop against
5.4 locally and you are not testing what gates the merge.

- **`utf8` is absent under LuaJIT.** `tests/run.lua` installs `compat.utf8`
  before any test module loads. Under 5.4 the shim is redundant, so a module
  that depends on its exact shape breaks only on LuaJIT.
- **No bitwise operators.** LuaJIT is 5.1-based; `&`, `<<` and `//` are 5.3+.
  `device_finder.lua` spells the EV_KEY bit test out arithmetically for exactly
  this reason. A `&` compiles fine on 5.4 and is a syntax error in CI.
- **`os.execute` return type.** 5.1/LuaJIT return a number, 5.2+ return `true`.
  Every call site must accept both (`result == true or result == 0`).
- **The unit lane installs `luv`** and admits its real event-loop and file-event
  integrations. Polling tests explicitly load the dependency as absent, so
  installed libraries cannot silently change the branch under test. **`lfs`
  remains optional**, so test discovery can still shell out.
- Plain `lua5.1` is not viable: `goto` is 5.2+.

### A `local` declared after the function that reads it is a nil global

The single most repeated defect in this driver — **five occurrences**, two of
them on 2026-08-06 alone. The function binds the nil GLOBAL instead of the
local, and the read silently does nothing: no error, no log, just a counter that
stays at zero or a state that never applies.

Declare module state in the state section at the top, above every reader. This
has its own entry in `docs/memory/linux-web-release.md`
(`project-lua-closure-before-local-nil-global`).

### A value must be named at EVERY boundary it crosses

Nine defects in one session had one shape: a value computed correctly and lost
at a boundary that drops whatever it does not name by hand — the writer's
`allowed` set, `get_app_stats`'s projection, the reader's code-to-table map, an
i18n envelope. Nothing errors; the symptom is a panel of zeroes, which reads as
"nobody uses this feature".

When adding a value that must reach the database or a page, grep the whole path
for anything that ENUMERATES fields and add it to every one. Then test the
join, not the units: this driver has shipped a walk and a writer that were each
correct in isolation while the flush called neither.

### Writing a table nobody reads is the same blank panel as not writing it

Both halves land in the same change, or the second half looks like the first
half not working. The same rule applies to adapters: `platform/system/notifier.lua` was
deleted once under ADR-008 for having no callers — the file made the port matrix
answer "does Linux notify?" affirmatively by inspection while the practical
answer was no.

### Hardware is still unverified in CI

The Linux e2e job is stubbed — no real evdev, no real ydotool. `EVIOCGRAB` and a
ydotool injection have never run in this repo's CI. Treat every runtime claim as
verified by reading, and validate on real hardware before shipping.

`tests/hardware/` exists for exactly this and is the right home for anything a
runner cannot answer.

## Settled decisions, so you do not reopen them

- The grab is the default (`opts.grab = true`, `--no-grab` the escape hatch;
  `project-linux-grab-is-a-contract-not-a-flag`).
- New shell-outs go through `core/process/adapters/shell_runner.lua`; many
  direct `io.popen`/`os.execute` sites remain, and migrating one is welcome,
  re-deriving quoting at a new site is not.
- kanata is gone (2026-09-24): tap-holds and the navigation layer run in the
  daemon. `device_finder` still drops `/devices/virtual/` so the daemon cannot
  read its own uinput device back.

## Tap-holds run in the daemon (`tap_hold/engine/`)

- **`engine.lua`** is pure: evdev events in, events out, with the
  Windows semantics (hold taken at key-down; a tap only within the key's
  threshold, no sooner than the minimum tap duration, with no other key
  pressed, repeated or released, no click and no wheel in between). Keep it
  free of I/O so it stays testable. Time reaches it only through `tick(now)`:
  RCtrl's one-shot Shift is held only past its threshold, as on Windows, so
  the keyboard hook ticks it before each key event, at that event's stamp,
  and from its pump once every queued event is dispatched, on an estimate of
  the events' clock that must never run ahead (the kernel stamps on the wall
  clock, and without luv the daemon's clock counts whole seconds). While a
  key holds the layer no other key is a tap-hold, as no Windows one is: each
  is the layer's key, itself, or nothing for LAlt tapping Backspace. Per-key
  Windows rules (a tap with no hold, the Backspace logic of LAlt and RCtrl)
  are tables in the engine, each citing its `.ahk` block. The minimum tap
  duration applies to every tap that waits for its release; Windows checks
  it only for LShift, LCtrl, RShift, CapsLock holding the layer and LAlt
  holding it with a tap other than Backspace. Decided 2026-11-10: the Linux
  rule holds on every OS (Windows follows; the ordered-pair policy applies
  the same minimum to a pair's release-judged tap).
- **`loader.lua`** lays the user's `tap_hold.toml` over
  `packages/features/tap-hold/catalog/common/defaults.toml` key by key and field by field, but only
  when the file says `inherit_defaults = true`; otherwise it starts from no
  keys, so an empty file is the keyboard's own behavior.
  A hold modifier drops the default layer and the reverse; `tap_action = ""`
  is the native key and `"none"` swallows it; a malformed user file is
  reported, never half-applied.
- **`writer.lua`** writes only the keys the user changed, through the
  shared TOML codec, via temp file then rename, and refuses to overwrite a file
  that does not parse. Then it reloads the manager. The section-wide restore
  and clear are not writer commands: `tap_hold/engine/scope.lua` renders them
  through `render_scope()` (the preset written explicitly, never inherited)
  and publishes both files in the shared scope transaction.
- **`manager.lua`** is the single owner of "is a tap-hold active":
  the feature switch (config.toml `[tap_holds] enabled`, beside the two
  timings since config schema v22) and the daemon's pause meet in one place. It installs the engine only through
  `set_remapper()` of `platform/input/keyboard_hook.lua`, which releases everything the previous
  engine held before swapping — so switching off, pausing, reloading or
  stopping while CapsLock is down cannot leave Ctrl pressed. Never hand the
  hook an engine any other way.

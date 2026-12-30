---
name: cross-driver-parity
description: Preserve behavior and single sources across the Windows, macOS, Linux and web drivers (shared tree, single-source tests, parity suites, generated manifests, absolute command paths, intentional asymmetries). Use when a change affects more than one driver or a shared constant, or for "parité entre les OS", "même comportement sur les trois OS", "cross-platform parity".
---

# Cross-driver parity

## The layout

```
apps/ergoptia/
├── _shared/      canonical data + logic shared by every driver
│   ├── core/  data/  lua/  modules/  tap_hold/  tests/  ui/
├── windows/      AHK v2 driver
├── macos/        Hammerspoon / Lua driver
├── linux/        Lua driver
└── extensions/
```

`_shared/` is the source of truth. Each layer resolves the shared root in exactly
one place — but per `project-shared-tree-layout` in
`docs/memory/shared-architecture.md`, several sites
bypass that SSOT, so **only the test suites catch a rename**. Never assume a move
is safe because the code compiles.

## Shared first (mandatory)

This skill keeps today's copies in step; skill `shared-first` stops new ones.
Before adding a behavior, a setting or a port, follow `shared-first`: data in
the module's catalogue, generated into each system, engines in the shared
Rust core, one shared case file every port replays. A system folder holds
adapters only. The phones are drivers too: Android (Java) and iOS (Swift)
follow the same rule.

## The rule

When you change a value, default or behavior that more than one driver
implements, you must either:

1. **Move it into `_shared/`** and have every driver read it from there, or
2. **Add a single-source test** that pins the copies together so drift fails CI.

Never leave two hand-maintained copies with no test between them. That is how
"fixed on Windows, still broken on macOS" ships.

### Commands are named by absolute paths on every OS

A user's alias or PATH must never change what any driver runs: every
external command names its program by an absolute path (`/bin/rm` on macOS,
a `%SystemRoot%\System32` path on Windows, `/usr/bin/...` on Linux once its
NixOS-safe resolver exists) and none runs through a login or interactive
shell. A fix on one OS checks the other two; `tools/test/test-absolute-command-paths.cjs`
scans all three.

## The enforcement suites

All of these run inside `npm run test:js` — you do not invoke them individually
in normal work, but knowing what they cover tells you which one your change will
trip:

| Family                                              | What it pins                                                                                                       |
| --------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------ |
| `test:port-compliance`                              | ported logic matches its source driver                                                                             |
| `test:priority-parity`                              | resolution priority identical across drivers                                                                       |
| `test:manifest-parity`, `test:manifest-equivalence` | feature/menu manifests agree                                                                                       |
| `test:*-single-source`                              | one constant, one home (LLM defaults, temperature, max-tokens, Ollama port, versions, WPM, keycodes, buffer caps…) |
| `test:no-fallbacks`                                 | no hardcoded fallback shadowing a configured value                                                                 |
| `test:git-mv-resilience`, `test:doc-paths`          | path references survive moves                                                                                      |

The `*-single-source` family is the template: when you introduce a new shared
constant, **add its single-source test in the same commit**. Copy the closest
existing one in `tools/test/` — they are deliberately near-identical.

## Manifests and codegen

Several artifacts are generated, not hand-written — `npm run build:manifest`,
`build:menu`, `build:domain`, and the `codegen:*` scripts (terminators, prompt
builders, LLM profile data, keycode data, contracts). If you hand-edit a
generated file your change is reverted on the next build **and** the parity test
fails. Edit the source and regenerate.

## Running the other drivers' suites

```bash
npm run test:hs       # macOS Lua
npm run test:linux    # Linux Lua
```

Run the suite for every driver you touched, plus `npm run test:js` which holds
the cross-driver gates. See `ship-fix` for the full gate.

## Known intentional asymmetries

Do not "fix" these — they are documented decisions in the routed topics under
`docs/memory/`:

- macOS does not read `menu_manifest.json`'s `hotstrings_menu` / `layout_menu`
  keys (a drift gate exists; the migration does not).
- Per-driver tooltip border alphas differ on purpose.
- The Windows VK-keyed finger map is a deliberate third copy left untouched by DC-1.
- AHK vs Hammerspoon word-boundary framing diverges by design.
- Home row modifiers: macOS (Karabiner rules) holds one key under a waiting
  letter and arms only the last of two layer one-shots held together.

Check `docs/memory/README.md` before assuming a difference is a bug.

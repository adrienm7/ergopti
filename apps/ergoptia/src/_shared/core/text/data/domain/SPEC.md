# Ergoptia — Domain Modules Specification (Hexagonal Architecture — Step 2)

This folder contains the **pure domain module** specifications and reference
implementations for Ergoptia. Domain modules contain business logic that is
completely platform-agnostic — no OS API calls, no driver-specific imports.

---

## 1. Motivation

Domain logic currently lives inside driver files mixed with OS calls. This
makes unit testing impossible (you cannot run AHK or Hammerspoon in CI) and
cross-driver divergence inevitable (two drivers, two implementations, two bugs).

By extracting pure domain logic into this folder:

- JS reference implementations can be unit-tested in CI without any OS.
- Driver implementations are validated against shared test vectors.
- A future Linux or web driver implements the same logic without re-deriving it.

---

## 2. Folder Contents

```
apps/ergoptia/src/_shared/core/text/data/domain/
├── SPEC.md                  ← This file
├── Registry.spec.js         ← Hotstring data model + lookup contract
├── Expander.spec.js         ← Expansion decision contract
├── Terminators.spec.js      ← Terminator catalogue + enable/disable contract
├── PromptBuilder.js         ← Reference implementation: LLM prompt construction
├── ProfileSelector.js       ← Reference implementation: profile resolve + prompt inject
└── GestureRecognizer.spec.js ← Gesture detection contract
```

Files named `*.spec.js` define a **contract + test vectors** only; the
reference implementation lives in the driver. Files named `*.js` (no `.spec`)
are **canonical reference implementations** — driver adapters are expected to
port them faithfully and validate against their test vectors.

> **Note — LLM output diff-coloring.** It used to have a JS reference here
> (`TokenParser.js`, a word-level prefix diff). That was superseded by the
> 2-tier intra-word semantic diff `process_prediction`, whose canonical home is
> `packages/services/ai/src/common/engine/api/parser_core.lua` (AHK port `packages/services/ai/src/windows/engine/api/parser.ahk`),
> pinned cross-driver by `packages/services/ai/tests/common/unit/process_prediction_vectors.json`.
> `TokenParser.js` was removed (2026-06-13) as superseded, orphaned dead code.

---

## 3. Architecture

```
Ports (OS adapters)       Domain modules             Shared assets
────────────────────      ──────────────────         ─────────────
KeyboardHook ──────────▶  Registry                   packages/services/ai/catalog/common/profiles.json
TextSender   ◀──────────  Expander ──────────────▶   packages/services/ai/catalog/common/inference.json
TooltipRenderer ◀───────  (LLM output diff-coloring → packages/services/ai/src/common/engine/api/parser_core.lua)
HttpClient   ◀──────────  PromptBuilder (ref impl)
TimerScheduler ◀────────  ProfileSelector (ref impl)
Notifier     ◀──────────  Terminators (catalogue)
TrayMenu     ◀──────────  GestureRecognizer (spec)
```

Domain modules:

- **MUST NOT** import from `apps/ergoptia/src/windows/` or `apps/ergoptia/src/macos/`.
- **MUST NOT** call any OS API directly.
- **MAY** import from `apps/ergoptia/src/_shared/` (tooltip, ports, llm JSON files).

---

## 4. Module Summary

| Module            | Type | What it owns                                                           |
| ----------------- | ---- | ---------------------------------------------------------------------- |
| Registry          | Spec | Hotstring data model, O(1) tail-char bucket lookup, group lifecycle    |
| Expander          | Spec | Match decision pipeline, backspace count, replacement emit             |
| Terminators       | Spec | Terminator catalogue, enabled state, O(1) char lookup                  |
| PromptBuilder     | Impl | Context truncation, tail extraction, token budget, temperature formula |
| ProfileSelector   | Impl | Profile registry, active selection, template variable injection        |
| GestureRecognizer | Spec | Frame centroid, direction locking, threshold constants                 |

---

## 5. Driver Compliance

| Module            | AHK adapter                                          | HS adapter                                   |
| ----------------- | ---------------------------------------------------- | -------------------------------------------- |
| Registry          | `lib/hotstrings/hotstring_engine.ahk`                | `hotstrings/engine/expander/registry.lua`    |
| Expander          | `hotstrings/hotstrings.ahk` + `hotstring_engine.ahk` | `hotstrings/engine/expander/expander.lua`    |
| Terminators       | `lib/hotstrings/hotstring_prefix_watcher.ahk`        | `hotstrings/engine/expander/terminators.lua` |
| PromptBuilder     | `ai/engine/api/common.ahk`                           | `ai/engine/prediction/prompt_builder.lua`    |
| ProfileSelector   | `ai/engine/settings/profiles.ahk`                    | `ai/engine/settings/profiles.lua`            |
| GestureRecognizer | `modules/gestures.ahk` (registry-only)               | `gestures/engine/engine.lua`                 |

---

## 6. References

- [Registry.spec.js](./Registry.spec.js)
- [Expander.spec.js](./Expander.spec.js)
- [Terminators.spec.js](./Terminators.spec.js)
- [PromptBuilder.js](./PromptBuilder.js) — canonical reference
- [ProfileSelector.js](./ProfileSelector.js) — canonical reference
- [GestureRecognizer.spec.js](./GestureRecognizer.spec.js)
- [Ports specification](../../../ports/SPEC.md)
- [LLM profiles JSON](../../../../../../../../packages/services/ai/catalog/common/profiles.json)
- [LLM inference JSON](../../../../../../../../packages/services/ai/catalog/common/inference.json)

<!-- docs/memory/README.md -->

# Project memory

This index routes durable Ergopti engineering knowledge. Read only the topics
needed for the current task; loading the complete memory catalog wastes context
and makes stale details harder to notice.

## Topics

- [Workflow and verification](workflow-and-verification.md) — repository
  safety, targeted gates, hosted CI evidence, audit evidence, and generated
  artifacts.
- [Shared architecture](shared-architecture.md) — ownership, shared data,
  logging, i18n, menus, and cross-driver invariants.
- [Windows and AutoHotkey](../../apps/ergoptia/docs/memory/windows-ahk.md) — AHK v2 syntax, startup, callbacks,
  suspension, files, menus, WebView2, and the native DLL build.
- [Windows live checks](../../apps/ergoptia/docs/memory/windows-live-checks.md) — driving a real, isolated
  Windows driver for the maintainer's checks: smoke hooks, tray clicks, timers
  and modal dialogs, real keys, and why a second driver spoils them.
- [macOS and Hammerspoon](../../apps/ergoptia/docs/memory/macos-hammerspoon.md) — event taps, lifecycle
  ownership, timers, tasks, clipboard, Karabiner, test isolation, packaging,
  and AppleEvents.
- [Text input and configuration](text-input-and-config.md) — hotstrings,
  the dictionary autocorrection and completion layer, synthetic input, typing
  order, TOML, caches, and locale data.
- [Linux, web, and release](linux-web-release.md) — Linux input contracts,
  native port boundaries, CI runner prerequisites, website details,
  deployment, and release assets.
- [Maintainer decisions](maintainer-decisions.md) — settled product and
  engineering choices (labels, policies, scope, update and CI layout) that
  should not be raised again; read before proposing a change of behaviour.
- Competitors — each module lists the products it is compared with in its own
  `competitors.json` (schema `manifest/competitors.schema.json`, gate
  `npm run test:competitors`); read it before working on that module and add
  what you study or take there, never in a global list.
- [Rejected proposals](rejected_proposals.md) — measured ideas that should not
  be raised again without changed evidence.

Procedures (how to verify, commit, integrate, release or read a field
report) live in the skills under `.agents/skills/`; this index holds the
knowledge those procedures rely on. Route a "how do I" question to a skill.

## Maintenance

A topic that concerns one module lives in that module's `docs/memory/`
folder (the Windows and macOS drivers' topics are in
`apps/ergoptia/docs/memory/`) and keeps its routing line here, so this index
stays the one entry point.

Store only non-obvious, durable knowledge that is not already evident in code,
tests, an ADR, or the repository instructions. Prefer updating an existing
entry to adding a near-duplicate. Every claim names the mechanism and the action
future work should take.

Do not store completed audit transcripts, branch history, commit summaries,
temporary measurements, or TODO snapshots. Git and audit artifacts own that
history. When retiring an artifact, retain only a verified invariant or a
measured rejected proposal that prevents repeated work.

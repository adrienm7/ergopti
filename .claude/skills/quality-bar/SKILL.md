---
name: quality-bar
description: Apply the maintainer's repository-wide quality bar (best solution over the quickest, SOLID and DRY, no magic values, derived color tokens, no px, zero !important, WCAG 2.2 AAA, performance budgets, robustness on strange setups). Use when designing, writing or reviewing any code, UI, CSS or tooling, or for "fais-le proprement", "la meilleure solution", "review this design".
---

# Repository quality bar

The maintainer's rules for the whole repository (decided 2026-12-21): the
drivers, the shared engines and packages, the app windows and WebViews, the
Lab, the website and the tooling. Each rule that can be checked belongs in a
gate; where existing code does not meet it yet, the gate is a ratchet that only
moves toward the rule, never away from it.

## Choosing a solution

- Choose the best solution for users, performance, accessibility and
  maintainability, even when it takes much longer to build. Quality includes
  the speed of the result once built. Record a real trade-off in an ADR.
- Reuse an established, well-maintained package before writing one; never add
  a third-party service, tracker, or network dependency without the
  maintainer's decision.

## Shared first (mandatory)

Nothing is written twice. A system folder (`src/windows`, `src/macos`,
`src/linux`, `src/android`, `src/ios`, the same in `packages/*/src`) holds
only that system's adapters. Data (settings, defaults, lists, texts, limits,
rule tables) lives once in its module's catalogue and is generated into
each system; engines live once in the shared core (one Rust crate,
`ergopti_core`); every port replays one shared case file. Follow skill
`shared-first` before adding or porting any behavior.

## Engineering principles

- SOLID, DRY (one source of truth for every value, string, token, route and
  datum), KISS, YAGNI, separation of concerns, single responsibility,
  composition over inheritance, explicit dependencies (no hidden globals), pure
  functions for data transforms, depend on interfaces not internals.
- No magic values, no silent fallbacks, fail fast with a clear error
  (`AGENTS.md`). Small files and functions, consistent naming, documented and
  typed public APIs.
- Gates to keep green and ratcheted: duplication, complexity and file length,
  import boundaries and cycles, dead code and unused exports, types, lint, the
  repository convention lint.

## Names

- Separate the words of a name with an underscore, never a hyphen: files,
  folders, branches, ids (maintainer, 2026-12-30). Existing names change in one
  planned rename (`TODO.md`), never one by one on a branch.
- A hyphen stays only where an outside format or a published address imposes
  it: skill names, npm packages, HTTP headers, CSS properties, command options,
  site addresses already published, files of other projects.

## Content and data

- Separate content from presentation: user-facing text, structure and data
  live in data or content files (i18n catalogues, manifests, TOML), never
  inside rendering code, so a non-coder can change them.
- Nothing is typed by hand that the repository already knows: numbers, lists,
  names (products.json), defaults and metrics come from their single source or
  a generator.

## Styling (every CSS: app windows, WebViews, Lab, website)

- No hard-coded color: only custom properties. One or two base hues; every
  shade, gradient, border, shadow and dark-theme value is derived from them, so
  changing one value re-themes everything. Contrast stays AAA for any base hue.
- No `px`: rem, em, %, ch, viewport units and clamp(), breakpoints included.
- Zero `!important`. A simple cascade: explicit `@layer` order on the website
  (never in an app window before its WebView floors rise, which
  `test-app-windows-engine-floor.cjs` holds), flat low
  specificity, no ID selectors, no dependence on file order, no dead CSS. One
  token file per UI surface is the single source of its scales.

- Blocks of one column share their edge, a control stands level with its label,
  gaps and paddings of one kind are equal, numbers line up. A lone drawing or
  main action stands in the middle of a wide row or fills it; a grayed button
  or an empty progress bar with nothing to say is not shown. The visual geometry
  gate (`visual-geometry.playwright.cjs`, `npm run test:browser:app-geometry`
  and `test:browser:site-geometry`) measures it on every window and page;
  `--only=<screen> --shots=<folder>` shows one screen's defects framed. Write a
  departure made on purpose on its element, with its reason, as
  `data-geometry-intended="<rule>: <reason>"`. `visual-geometry-left.json`
  lists what is left to fix and only shrinks (`--shrink`).
- A computed figure says what it is made of, and the same gate redoes the sum:
  `data-figure-of="difference: .mine, .other"` (`difference`, `gap`, `total`,
  `mean`, `same`), its selectors looked up in the nearest `[data-figures]`, or
  `data-figure-of="data: <reason>"` for one made of nothing shown. It also
  refuses the products' former names. `--fonts=wide` draws in DejaVu, as a
  hosted runner does.

## Accessibility, performance and robustness

- WCAG 2.2 AAA for every user interface, native menus and dialogs included as
  far as each OS allows; responsive and fully keyboard-operable.
- Performance is measured and budgeted (startup, hot paths, page loads); a
  budget only moves toward faster. Use skill `perf-profiling` before changing
  a hot path.
- Assume strange setups: no JavaScript, blockers, old browsers or OS
  versions, no GPU, little RAM, slow or no network, missing images or fonts.
  Degrade to a plain but correct result, never to a broken one.

Website specifics (hosting, locales, page budgets) are in skill `website`.

---
name: website
description: Apply the maintainer's ergopti.fr website rules on top of skill quality-bar. Use when writing, editing, or reviewing anything under apps/site, the site content, its build tooling, or the packages/*/web adapters it embeds.
---

# Website quality bar

The maintainer's rules for ergopti.fr (decided 2026-12-21), on top of the
repository-wide skill `quality-bar`. They are acceptance criteria, not wishes:
each one that can be checked is enforced by a gate, and a red gate blocks the
change like any other.

## Choosing a solution

- Always choose the best solution for users, performance, accessibility and
  maintainability, even when it takes much longer to build. Quality includes
  the speed of the result. Record a real trade-off in an ADR.
- Reuse established packages instead of reinventing them (search is Pagefind
  with our own accessible UI; no third-party services).

## Hosting and locales

- GitHub Pages at `https://ergopti.fr` (CNAME kept in the build output): static
  files, no custom headers, no server redirects. Old URLs keep working through
  generated static redirect pages, with a test that every old route is covered.
- English at the root (x-default); French later under `/fr/`. Every string
  comes from one i18n file per locale; examples come from per-locale data.

## Content and data

- Content is separated from presentation: prose, page structure, FAQs,
  comparisons and Learn articles live in content files with a schema validated
  in CI; components only render. A non-coder edits the site by editing content.
- Nothing is hard-coded that the repository knows: numbers, lists, layouts,
  metrics, package APIs, actions and hotstrings come from generated data, and
  layout metrics are computed by our own analyzer.
- Visitors try features live through the real engines' `packages/<module>/web`
  adapters; the site never re-implements engine logic.

## Styling

- No hard-coded colour anywhere. One or two base hues; every shade, gradient,
  border, shadow and dark-theme value is derived from them, so changing one
  value re-themes the site. AAA contrast holds for any base hue (hue-sweep test).
- No `px`: rem, em, %, ch, viewport units and clamp() only, breakpoints included.
- Zero `!important`, without exception. A simple cascade: explicit `@layer`
  order, flat low specificity, no ID selectors, no dependence on file order,
  no dead CSS. One token file is the single source for every scale.

## Accessibility, performance and robustness

- WCAG 2.2 AAA, checked on every page in light, dark and forced colours.
- Every page, not only the home page: LCP gated at 1.0 s (target 0.5 s) on the
  slow mobile profile, FCP 0.5 s, CLS 0, TBT 0, INP 50 ms on islands; zero JS on
  static pages; budgets only move down.
- Responsive from 320 px-equivalent to ultrawide, touch, mouse and keyboard, zoom
  400 % without horizontal scroll.
- Works without JavaScript, behind ad blockers, in very old browsers (IE11 gets
  a plain but correct page; fallbacks generated from the tokens at build), with
  no GPU, 1 GB of RAM, a very slow network, and images that load late or never.

## Engineering

- SOLID, DRY, KISS, YAGNI, separation of concerns, explicit dependencies,
  typed public APIs, small units, no magic values, fail fast.
- Gates: duplication, complexity and file length (ratcheted), import
  boundaries and cycles, dead code, types, lint, plus SEO, links, HTML
  validity, budgets, accessibility and visual regression at four widths.

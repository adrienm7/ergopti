---
name: website
description: Apply the ergopti.fr website rules on top of skill quality-bar (GitHub Pages hosting, locales, content as data, page budgets, no-JS and old-browser support). Use when writing, editing or reviewing anything under apps/site, the site content, its build tooling or the packages web adapters it embeds, or for "le site", "page du site", "the website".
---

# Website quality bar

The maintainer's rules for ergopti.fr (decided 2026-12-21). Skill
`quality-bar` holds the repository-wide rules (best solution, engineering
principles, content as data, derived colour tokens, no `px`, zero
`!important`, WCAG 2.2 AAA, budgets that only move down); this skill adds what
is specific to the site. They are acceptance criteria, not wishes: each one
that can be checked is enforced by a gate, and a red gate blocks the change
like any other.

## Hosting and locales

- GitHub Pages at `https://ergopti.fr` (CNAME kept in the build output): static
  files, no custom headers, no server redirects. Old URLs keep working through
  generated static redirect pages, with a test that every old route is covered.
- English at the root (x-default); French under `/fr/`, which
  addresses nobody and follows `apps/site/src/web/content/learn/TRANSLATING.md`
  (voice, typography, one word per idea). Every string
  comes from one i18n file per locale; examples come from per-locale data.
- Search is Pagefind with our own accessible UI; no third-party service.

## Content and data

- Prose, page structure, FAQs, comparisons and Learn articles live in content
  files with a schema validated in CI; components only render, so a non-coder
  edits the site by editing content.
- Layout metrics are computed by our own analyzer, and visitors try features
  live through the real engines' `packages/<module>/web` adapters; the site
  never re-implements engine logic.

## Styling

- AAA contrast holds for any base hue, proven by a hue-sweep test.
- One token file is the single source of every scale of the site.

## Page budgets and robustness

- Every page, not only the home page: LCP gated at 1.0 s (target 0.5 s) on the
  slow mobile profile, FCP 0.5 s, CLS 0, TBT 0, INP 50 ms on islands; zero JS on
  static pages.
- AAA checked on every page in light, dark and forced colours.
- Responsive from 320 px-equivalent to ultrawide, touch, mouse and keyboard, zoom
  400 % without horizontal scroll.
- Works without JavaScript, behind ad blockers, in very old browsers (IE11 gets
  a plain but correct page; fallbacks generated from the tokens at build), with
  no GPU, 1 GB of RAM, a very slow network, and images that load late or never.

## Gates

Duplication, complexity and file length (ratcheted), import boundaries and
cycles, dead code, types and lint, plus SEO, links, HTML validity, budgets,
accessibility and visual regression at four widths.

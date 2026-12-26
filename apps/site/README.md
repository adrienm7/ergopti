<!-- apps/site/README.md -->

# @ergopti/site

The project website, a SvelteKit app prerendered to static pages that
presents the layout, the app and the Lab.

## Purpose

The site is the public face of the project at its `CNAME` domain: the layout
pages, the app's presentation and installation pages, the Lab pages that frame
the shared UI, the benchmarks and the downloads. It is web-only, so all its
code sits in `src/web/`. It reads, never owns, the layout sources, the app's
shared UI, the corpus and the benchmarks: `tools/build/site/build-site-static.cjs`
assembles them into the public tree from the `public` map of
`manifest/paths.json`, so their URLs survive a folder move.

## Public API

The public entry is `src/web/app.html`, the SvelteKit page shell. Nothing of
the site is imported by another module; `vite.config.js` at the repository
root points SvelteKit at `src/web/` through the `site` path id, and the site's
own modules import each other through the `#lib/*` alias.

## Data

- `src/web/static/`: the hand-edited public assets (`img/`, `media/`,
  `documents/`, `demo/`, `CNAME`, `favicon.ico`), served at the site root.
- `src/web/content/data/_generated/`: what the pages read about the products,
  written by the generators of `tools/codegen/`; never edit it by hand.

## Tests

Run the module's tests from the repository root:

```sh
npm run test:site-public-map && npm run test:site-former-routes && npm run test:site-languages && npm run test:site-directory-redirect && npm run build
```

The site's gates still live in `tools/test/` (`test-site-*.cjs` and the
Playwright scans under `tools/test/browser/`); the build prerenders every page
and fails on a broken link. They run the same on Windows, macOS and Linux, with
Node only; the browser scans also need Playwright's Chromium.

## How to add…

- How to add a page: create `src/web/routes/<url>/+page.svelte`, and link it
  from `src/web/lib/js/siteNavigation.js` when it belongs in the menu.
- How to add an image, a video or a document: put it in
  `src/web/static/img/`, `media/` or `documents/`; it is served at `/img/…`,
  `/media/…` or `/documents/…`.
- How to rename a page: keep its old URL in `LEGACY_PAGES` of
  `src/web/lib/js/siteNavigation.js`, which `test-site-former-routes.cjs`
  checks.

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/repository/codegen-competitors-readme.cjs`.

- **[Circut](https://circut.app/fr/)**, compared with Circut 1.0 (build 2000) on 2026-12-21 (macOS; proprietary, one-time €39 lifetime licence; 14-day free trial without account).
  Shared facts: [packages/features/hotstrings](../../packages/features/hotstrings/competitors.json).
  - [Little Big Details](https://circut.app/fr/details/): 100+ one-line quality-of-life details (editor, palette, typing, variables, packs, import, sync, system); re-read when working on hotstrings, the palette, import or app polish.
  - [Testimonials](https://circut.app/fr/testimonials/): What users value: the missed-opportunity reminder that builds habits (« le coup de génie »), didactic onboarding, no truncation in WhatsApp, Messages and Things, keyboard-only UI, easy migration, local data.
  - [Changelog](https://circut.app/versions/): Anchored changelog; 1.0 (build 2000) ended the private beta.
  - [Launch article](https://jonathanlefevre.com/articles/circut-beta): Why the product exists and how the beta was run (October 2026).
  - Does better: The Little Big Details page, an honest list of non-features and an anchored changelog.
- **[Linear](https://linear.app/)**, compared with web, no version on 2026-12-21 (web; proprietary, Free $0; Basic $10 and Business $16 per user/month billed yearly).
- **[Raycast](https://www.raycast.com/)**, compared with Raycast for Windows v2.18.1.0; Mac version not shown on 2026-12-21 (macOS, Windows, iOS; proprietary, free (snippets included); Pro from $8/month).
  Shared facts: [packages/features/hotstrings](../../packages/features/hotstrings/competitors.json).
  - [Snippets manual](https://manual.raycast.com/snippets.md): Expansion modes, timing, exclusions and import
  - [Windows changelog v0.58](https://www.raycast.com/changelog/windows/4): Removal of the expand-within-words toggle on Windows
  - [Windows 2.0](https://www.raycast.com/changelog/windows/2-0): Windows general availability
  - [Pricing](https://www.raycast.com/pricing): Free and Pro plans
  - Does better: Full on-screen keyboard graphics and realistic interface mockups (seen on raycast.com on 2026-12-21).
- **[Stripe Docs](https://docs.stripe.com/)**, compared with web, no version on 2026-12-21 (web; proprietary, free to read).
- **[teenage engineering](https://teenage.engineering/)**, compared with web, no version on 2026-12-21 (web; proprietary, free to read).

<!-- competitors:end -->

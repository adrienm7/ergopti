<!-- docs/site-redesign/README.md -->

# Website redesign

Research notes, the five visual directions and the plan for rebuilding the
project website (`apps/site`). The maintainer picks one direction; the full site
is then built in it.

## Findings

### Competitors

- **Bépo** (bepo.fr) is a MediaWiki site: a long overview page linking to deeper
  wiki pages, with authority (AFNOR 2019 standard) but no hero, no interactive
  keyboard and a dated look. Its "Projets similaires" page already links to us.
- **Optimot** (optimot.fr) has a clean, minimal top nav (Présentation, Pilotes,
  Entraînement) and a light/dark toggle, but the content is thin: no comparison
  and no install walkthrough on the home page.
- **Ergo‑L** (ergol.org) has the best information architecture of the French
  layouts: separate entries for the layout, alternatives, keyboards by size,
  the analyzer, FAQ and learning. It claims to beat other layouts without
  showing figures on the home page.
- **Colemak / Mod‑DH** show finger-coloured diagrams for ISO, ANSI and matrix
  boards, "what changed" diagrams and a small metric table — good ideas, plain
  presentation.
- **Karabiner‑Elements** has a versioned download button with an OS dropdown and
  three feature blocks that each lead into the docs. **Kanata** lives in its
  README, with an honest one-line "similar projects" list. **Espanso** asks the
  problem as a question in its hero and keeps per-OS install steps on their own
  page.
- **Cyanophage's playground** lists many metrics per layout with sorting and
  deep links that encode the layout in the URL.

None of them combines a modern product page, measured comparisons and
generated reference docs. That is the gap this redesign fills.

### Best-in-class patterns

- **Apple product pages:** a sticky local nav per product (Overview, Tech
  specs, Compare, Buy); one section template (short display headline, one
  sentence, one image); footnoted numeric claims; a compare page with one
  column per model and rows grouped by category.
- **Raycast:** a big keyboard graphic as the hero picture, and a copyable
  Homebrew command next to the download button.
- **Linear:** "Name. Description." feature lines, New/Beta badges, a restrained
  dark palette.
- **Tailwind and Stripe docs:** task-based docs landing page, grouped sidebar,
  on-page table of contents, code blocks labelled with file names, every page
  also available as Markdown.

### Takeaways for the new site

1. Short, separate pages per product rather than long pages: each product
   (layout, app, Lab, trainer, analyzer, hotstrings, packages) gets an overview
   page with a sticky local nav to its sub-pages.
2. The keyboard drawn by `@ergopti/keyviz` is the hero picture.
3. Every number on the site comes from the repository at build time: layout
   metrics from the analyzer, counts from the catalogues, versions from the
   registry, package docs from each package's manifest and doc comments.
4. Comparison tables are real `<table>` elements with `scope`, are not
   colour-only, and footnote the corpus and method under the table.
5. Software and trainer comparisons are stated honestly, including where we are
   weaker (Linux is alpha, Ergo‑L beats Ergopti on same-finger bigrams).
6. Motion is CSS only and is turned off under `prefers-reduced-motion`; nothing
   waits for a scroll to become readable.

## Framework

Keep **SvelteKit 3 static** (adapter-static, every page prerendered) and set
`csr = false` on presentation and docs pages, so they ship no JavaScript at
all; only the interactive pages (keyboard explorer, Lab, Studio, trainer)
hydrate.

Astro 7 with Svelte islands was the main alternative: zero JS by default,
content collections and built-in i18n routing. It would ship the same HTML for
the static pages, but it adds a second framework next to SvelteKit. The Lab,
Studio and trainer pages, the `#lib`/`#manifest` imports and about thirty site
gates (`tools/test/test-site-*`, the Playwright scans) would have to be ported,
while another session is changing those pages now. SvelteKit with `csr = false`
reaches the same Lighthouse targets without that migration.

## Directions

Each direction has the same four pages (home, layout, app, comparison) with the
same French content and the same measured data. Only the visual system and
the layout change.

| Direction       | Pitch                                                                                                                  | Mockup                                                                                           | Screenshots                             |
| --------------- | ---------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------ | --------------------------------------- |
| Épure           | Product-page minimalism: white and light grey, huge Inter Tight type, one raspberry accent, sticky product nav.        | [artifact](https://claude.ai/artifact/3Y2VBFA2N9Ej3X2kx6vtsS), [files](mockups/epure/)           | [shots](mockups/epure/shots/)           |
| Nocturne        | Developer-tool dark theme: Geist, bento grids, the finger-coloured keyboard with a soft rainbow glow.                  | [artifact](https://claude.ai/artifact/XzDRwHyHGW3cA6pbtTF6iz), [files](mockups/nocturne/)        | [shots](mockups/nocturne/shots/)        |
| Dix doigts      | Warm and playful: flat full-width colour fields taken from the finger hues, round Rubik type, chunky cards.            | [artifact](https://claude.ai/artifact/96c2rt7uYnBwttPWKEoTHE), [files](mockups/dix-doigts/)      | [shots](mockups/dix-doigts/shots/)      |
| Fiche technique | Precision instrument: aluminium ground, one orange pointer, numbered panels, metrics drawn as graduated scales.        | [artifact](https://claude.ai/artifact/SpKnCpHd7UinLJWwfcwZDd), [files](mockups/fiche-technique/) | [shots](mockups/fiche-technique/shots/) |
| Encre           | Editorial French typography: white paper, black ink, one ink-blue accent, Instrument Serif titles, asymmetric columns. | [artifact](https://claude.ai/artifact/CZNuqSkqESb6JBG8CQTQw8), [files](mockups/encre/)           | [shots](mockups/encre/shots/)           |

The artifacts are private to the maintainer's account. The mockup files are
static HTML that open directly in a browser. Their keyboards are keyviz SVG
rendered from `packages/layout/layouts/catalog/common/ergopti/ergopti.keylayout`.
The layout metrics were computed by the analyzer on the `fr_wikipedia_1m`
corpus on an ISO board on 2026-12-21. The software and trainer comparisons are
a first draft to be checked before the real site states them.

## Planned structure

- `/` — home: the four tools, the measured score, the packages.
- `/ergopti/` — the layout: overview, `caracteristiques`, `installer`,
  `apprendre`, `historique`.
- `/ergoptia/` — the app: overview, `fonctionnalites`, `abreviations`,
  `ia`, `metriques`, `installer`, `configuration`.
- `/lab/`, `/lab/ergotype/`, `/lab/comparer/` — the existing tools, framed by
  the new shell.
- `/comparer/` — layouts (analyzer metrics), software and typing trainers.
- `/developpeurs/` — one generated reference page per package.
- `/accessibilite/`, `/a-propos/`.

The old URLs keep working through `LEGACY_PAGES`.

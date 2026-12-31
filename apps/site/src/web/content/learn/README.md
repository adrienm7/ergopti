<!-- apps/site/src/web/content/learn/README.md -->

# Learn content

The site's reference section on keyboard layouts, typing ergonomics and text
expansion: articles, a glossary and the pages of the layouts. The files are
framework-agnostic Markdown with YAML front-matter; the site renders them, and
nothing here depends on SvelteKit. `npm run test:site-learn-content` checks
every rule of this page.

## Layout of the folder

- `<locale>/articles/<slug>.md`: the articles, served at `/learn/<slug>` and listed by
  subject on `/learn`. They are the only collection of texts: what used to be a blog
  joined them, and `siteNavigation.js` forwards its addresses (maintainer, 2026-12-29).
- `<locale>/glossary/<slug>.md`: one glossary term per file, served at
  `/learn/glossary/<slug>`.
- `drafts/<locale>/<slug>.md`: articles whose steps nobody has tried yet on a real
  machine. The site does not read them; a tried article moves to `<locale>/articles/`.
- `<locale>/layouts/<slug>.md`: one keyboard layout per file, served at
  `/learn/layouts/<slug>`, with our analyzer's measures after its text.
- `<locale>/glossary-set.json`: the name and description of the locale's
  glossary (the `DefinedTermSet`).
- `pages.json`: the product pages a body may link to, by id.
- `demos.json`: the interactive demo hooks a term or a body may name.
- `demo-drawings.json`: what each demo draws at build time, by page and by language. A demo
  without an entry draws nothing yet.
- `figures.json`: the keyboards a body may draw, with the options each one takes.
- `files.json`: the files of the repository a body may show, by id.
- `data-keys.json`: the values a body may show from generated data.
- `statuses.json`: how each language writes a release status.
- `planned.json`: slugs planned but not written yet; a link to one is valid
  and the renderer shows its text without a link until the file lands.

English lives in `en/`, French in `fr/` with the same slugs, served under
`/fr/`. A translation holds its words only, and takes its sources, dates and
relations from the English page; [TRANSLATING.md](TRANSLATING.md) says how to
write one. Every English page has its translation, and changing the English
words asks for it to be read again (`translates`). The URL
prefixes above are the renderer's choice: the content never spells a URL of
the site, only the link forms below.

## Front-matter

Every file starts with `---`, the YAML block, and `---`. Common keys:

| Key             | Required | Meaning                                                                                |
| --------------- | -------- | -------------------------------------------------------------------------------------- |
| `type`          | yes      | `article`, `term` or `layout`; must match the folder.                                  |
| `slug`          | yes      | The file name without `.md`; lowercase words joined by `-`.                            |
| `locale`        | yes      | The locale folder (`en`, `fr`).                                                        |
| `title`         | yes      | The page title, at most 65 characters (an article's at least 10).                      |
| `summary`       | yes      | The plain answer shown first, at most 320 characters, no Markdown.                     |
| `description`   | yes      | The meta description, 50 to 160 characters.                                            |
| `sources`       | yes      | At least one `{title, url, publisher?, accessed}`; `url` is https, `accessed` a date.  |
| `last_reviewed` | yes      | `YYYY-MM-DD`, the day a person last checked the page against its sources; never shown. |
| `related_terms` | no       | Glossary slugs; each must exist in the locale.                                         |
| `related`       | no       | Articles, as `article:<slug>`; each must exist.                                        |
| `keywords`      | no       | The searches the page answers, for the SEO map; plain phrases.                         |
| `pages`         | no       | Product page ids of `pages.json` the page leads to.                                    |

An `article` also has a `category`, its subject: one of those of a term, below. The page of
Learn groups the articles by subject, then by title.

A `term` also has:

| Key        | Required | Meaning                                                                                                                                      |
| ---------- | -------- | -------------------------------------------------------------------------------------------------------------------------------------------- |
| `term`     | yes      | The defined term as written in running text (`Same-finger bigram`).                                                                          |
| `aliases`  | no       | Other names and abbreviations (`SFB`), the JSON-LD `alternateName`.                                                                          |
| `category` | yes      | One of `metrics`, `ergonomics`, `hardware`, `operating-systems`, `input`, `text-expansion`, `layouts`, `ergopti` (our own layout), `typing`. |
| `demo`     | no       | A hook id of `demos.json` where the browser emulation can show it live.                                                                      |

A term's `summary` is its one-sentence definition; the body adds the detail.

## Pages written for one language

An article may be written for French readers rather than translated: other
examples, other measures, other sources. Its French file says `translates: none`,
carries every key an English page carries, and passes the same checks, plus the
French ones of TRANSLATING.md.

A `layout` also has:

| Key                | Required | Meaning                                                                                                               |
| ------------------ | -------- | --------------------------------------------------------------------------------------------------------------------- |
| `layout`           | yes      | The layout's name.                                                                                                    |
| `made_for`         | yes      | The languages it was designed for (`fr`, `en`), on which its measures are shown.                                      |
| `measured`         | yes      | Its id in the analyzer's library, listed in `layout_metrics_selection.json`; `none` when our keyboard cannot type it. |
| `measured_version` | no       | The version measured, when the page tells of a later one.                                                             |

Its body has four headings, the same for every layout: where it comes from, the
idea, what it does well, what it costs. The studies the pages are written from
are in the layouts package, `docs/research`.

## Dates

No page has a date (maintainer, 2026-12-29): most of these texts need no regular update,
and a date would only make a true page look old. `last_reviewed` and `accessed` stay in the
files for the person who checks them; the pages, their structured data and their social tags
carry none, and a key such as `published` is refused. A text that depends on its time
names it (« in December 2026 »), and never says « this year ».

## Body

- Plain language: short sentences, common words, a term defined the first time
  it is used. The summary must be readable on its own.
- When an article's title asks a question, its second-level headings are questions people
  search for too, each ending with `?`. Another article may use statements.
- Links: `[text](term:<slug>)`, `[text](article:<slug>)`
  and `[text](page:<id>)` for the site; an external link is a full `https://`
  URL that also appears in `sources` when it supports a claim.
- Quotations: in quotation marks, word for word. A translation adds the
  original after its own words, « … »{en: …}, listed at the end of the page.
- Generated values: `{{data:<key>}}`, a key of `data-keys.json`. A share prints
  its « % » itself; any other unit is written after it. Never type a
  measured number of Ergopti or of another layout by hand: the analyzer's
  output changes with the corpus and the layout version.
- Demos: a line `::demo{name="<id>"}` alone, with an id of `demos.json`.
- Figures: a line `::figure{name="<id>" <option>="<value>"}` alone, with an id and the
  options of `figures.json`. The keyboard is drawn at build time, without a script, from the
  same table as the generated values.
- Files: a line `::file{name="<id>"}` alone, with an id of `files.json`. The page prints
  the file of the repository itself at build time: an example is never copied into a text.
- Platforms: Ergoptia's maturity on an OS is never written in the text. A
  sentence that lists Linux with Windows and macOS follows « Linux » with
  `{{data:platforms.ergoptia.linux.badge}}`, the stage declared in
  `manifest/platforms.json`: the page shows the stage in brackets, and nothing but
  « Linux » once it is stable.
- Medical topics describe what sources say and point to a health professional;
  they make no diagnosis, treatment or prevention claim of their own.
- Other layouts and tools are described fairly, with their own sources.

## JSON-LD

The renderer builds the structured data from the front-matter alone:

- A term is a `DefinedTerm`: `name` from `term`, `alternateName` from
  `aliases`, `description` from `summary`, `termCode` from `slug`, `url` from
  its route, `inDefinedTermSet` the locale's set.
- `glossary-set.json` is the `DefinedTermSet`: `name`, `description`, and
  `hasDefinedTerm` listing the locale's terms.
- An article or a layout is an `Article`: `headline` from `title`, `description`,
  `inLanguage` from `locale`, and `citation` from `sources`. It has no date.

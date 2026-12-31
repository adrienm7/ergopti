<!-- apps/site/src/web/content/learn/README.md -->

# Learn content

The site's reference section on keyboard layouts, typing ergonomics and text
expansion: pillar articles, a glossary and technical posts. The files are
framework-agnostic Markdown with YAML front-matter; the site renders them, and
nothing here depends on SvelteKit. `npm run test:site-learn-content` checks
every rule of this page.

## Layout of the folder

- `<locale>/articles/<slug>.md`: pillar articles, served at `/learn/<slug>`.
- `<locale>/glossary/<slug>.md`: one glossary term per file, served at
  `/learn/glossary/<slug>`.
- `<locale>/posts/<slug>.md`: technical posts, served at `/learn/blog/<slug>`.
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

| Key             | Required | Meaning                                                                                                                      |
| --------------- | -------- | ---------------------------------------------------------------------------------------------------------------------------- |
| `type`          | yes      | `article`, `term`, `post` or `layout`; must match the folder.                                                                |
| `slug`          | yes      | The file name without `.md`; lowercase words joined by `-`.                                                                  |
| `locale`        | yes      | The locale folder (`en`, `fr`).                                                                                              |
| `title`         | yes      | The page title, at most 65 characters (an article's or a post's at least 10). An article's title is the question it answers. |
| `summary`       | yes      | The plain answer shown first, at most 320 characters, no Markdown.                                                           |
| `description`   | yes      | The meta description, 50 to 160 characters.                                                                                  |
| `sources`       | yes      | At least one `{title, url, publisher?, accessed}`; `url` is https, `accessed` a date.                                        |
| `last_reviewed` | yes      | `YYYY-MM-DD`, the day a person last checked the page against its sources.                                                    |
| `related_terms` | no       | Glossary slugs; each must exist in the locale.                                                                               |
| `related`       | no       | Article and post slugs as `article:<slug>` or `post:<slug>`; each must exist.                                                |
| `keywords`      | no       | The searches the page answers, for the SEO map; plain phrases.                                                               |
| `pages`         | no       | Product page ids of `pages.json` the page leads to.                                                                          |

A `term` also has:

| Key        | Required | Meaning                                                                                                          |
| ---------- | -------- | ---------------------------------------------------------------------------------------------------------------- |
| `term`     | yes      | The defined term as written in running text (`Same-finger bigram`).                                              |
| `aliases`  | no       | Other names and abbreviations (`SFB`), the JSON-LD `alternateName`.                                              |
| `category` | yes      | One of `metrics`, `ergonomics`, `hardware`, `operating-systems`, `input`, `text-expansion`, `layouts`, `typing`. |
| `demo`     | no       | A hook id of `demos.json` where the browser emulation can show it live.                                          |

A term's `summary` is its one-sentence definition; the body adds the detail.

A `post` also has:

| Key         | Required | Meaning                                                                                                                                                                  |
| ----------- | -------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `history`   | yes      | `{path, text}` entries: a repository file and a phrase of it where the post's topic is told `removed: true` when the file is gone since: the Git history still holds it. |
| `changelog` | no       | Versions of the layout's changelog that introduced the topic (`2.1`).                                                                                                    |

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

No page types a date of publication (`published`, `date` and the like are
refused). At build, the site's history generator
(`tools/codegen/site/codegen-site-history.cjs`) dates each post by the first commit
that added each `history` phrase to its file (`git log --follow -S <text> --
<path>`) and by the release date of each `changelog` version, and takes the
earliest. Like the rest of that generator, it refuses a shallow clone, whose
dates would be the graft's. An article's and a term's `dateModified` is its
`last_reviewed`.

## Body

- Plain language: short sentences, common words, a term defined the first time
  it is used. The summary must be readable on its own.
- An article's second-level headings are questions people search for, each
  ending with `?`. A post may use statements.
- Links: `[text](term:<slug>)`, `[text](article:<slug>)`, `[text](post:<slug>)`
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
- An article or a post is an `Article`: `headline` from `title`,
  `description`, `dateModified` from `last_reviewed`, `inLanguage` from
  `locale`, and `citation` from `sources`.

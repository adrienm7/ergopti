<!-- docs/site-redesign/content-guide.md -->

# Writing pages that search and answer engines cite

Rules for every page of ergopti.fr, from the audit in
[seo-audit.md](seo-audit.md). The post-build gate (`tools/site-seo`) checks the
mechanical ones; the others are for review.

## The page

1. **One query per page.** Write the query the page answers at the top of its
   source (the keyword map names it). The `<title>` (10–65 characters) contains
   it in natural words, then `— Ergopti`. The description (50–165 characters)
   states the answer, not a teaser.
2. **Direct answer first.** The first paragraph under the `<h1>` answers the
   query in 40–60 words, on its own: an answer engine quotes passages, not
   pages. Never open with history or a welcome.
3. **Question headings.** `<h2>` and `<h3>` are the questions people type ("How
   long does it take to learn Ergopti?"), each followed by a self-contained
   answer that names its subject (write "Ergopti puts E on…", not "It puts…").
   One `<h1>`, no skipped level (the gate checks the outline).
4. **Citable facts.** Prefer a number with its unit, its source and its date to
   an adjective: "1.2 % same-finger bigrams on the French corpus (measured
   2026-11, corpus v3)". Take every such number from the code or the
   benchmark data at build time, never typed by hand, so it cannot go stale.
5. **Tables and lists.** Comparisons go in a `<table>` with a header row;
   procedures in an `<ol>`. These are what AI answers lift.
6. **Visible date and author.** Show "Updated on <date>" from the page's real
   last change, and the author; emit the same date as
   `<meta property="article:modified_time">` so the sitemap's `lastmod` is
   true.
7. **Glossary links.** Link a technical term (SFB, roll, dead key, layer,
   tap-hold, hotstring) to its `/glossary#term` anchor on first use.
8. **Images.** Every `<img>` has an `alt` (empty only when decorative) and
   `width` and `height` (CLS 0). Keyboard drawings get a text equivalent.
9. **Structured data only for visible content.** FAQPage lists questions that
   are on the page; HowTo steps are the visible steps. The gate checks that every
   FAQ question appears in the page text.

## "X vs Y" and "alternatives" pages

- Title: "Ergopti vs Bépo: which French keyboard layout to choose" /
  "Espanso alternative for Windows, macOS and Linux".
- First paragraph: the verdict in one sentence, and who should pick the other
  option. Honesty is what makes the page citable and trusted.
- A comparison table with measured rows (from the Lab), each row with its unit
  and corpus, and qualitative rows (license, OS, price, install, maturity).
- A "When to choose X" and a "When to choose Ergopti" section.
- Link to the Lab comparison of the two layouts and to the install page.
- FAQPage for the three or four questions the page answers visibly.

## The glossary

One `/glossary` page; each term is an `<h2 id="term">` with a one-sentence
definition, then detail and an example. It is emitted as a DefinedTermSet,
whose terms take their `url` from the anchor.

## Freshness

- The changelog has one anchor per release and the feeds; the home page shows
  the latest version from the same data.
- A page that states a version, a count or a date takes it from data at build
  time.

## What not to do

- No page written for a query variation only (scaled content abuse).
- No hidden text for engines, no keyword lists, no FAQ markup for questions the
  page does not show.
- No figure without a source and a date.

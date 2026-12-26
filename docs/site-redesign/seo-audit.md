<!-- docs/site-redesign/seo-audit.md -->

# SEO and answer-engine audit for ergopti.fr

Audit of 2026-12-21. It covers search engines and AI answer engines (GEO/AEO),
the state of the domain's best sites, the performance tools and what GitHub
Pages caps, and the resulting keyword map and page list. The tooling it calls
for lives in `tools/site-seo/` (see its README); the writing rules for pages
are in [content-guide.md](content-guide.md) and the maintainer's off-site
actions in [off-site-actions.md](off-site-actions.md).

## 1. Where ergopti.fr stands today

Measured on the live site (curl) and by web search on 2026-12-21.

- A search for "Ergopti" returns nothing about the project; "Ergopti disposition
  clavier" surfaces only the merged keybr.com layout pull request and repository
  mirrors. Answer engines merge Ergopti with Ergo-L (through the
  `adrienm7/ergol` fork) and call them "probably related projects".
- `robots.txt` and `sitemap.xml` answer GitHub Pages' 404. There is no
  `llms.txt`, no canonical on any page, `og:url` is `https://ergopti.fr` and
  `og:title` is "Ergopti" on every page (each page tells crawlers it is the home
  page), there is no `twitter:card`, and only `/ergoptia` has JSON-LD.
- English text is switched in the browser on the same URL: it has no URL of its
  own, so it can never be indexed.
- Three brand names (Ergopti, Ergoptia/Ergopti+, Ergopti Lab) with no
  recognition yet.
- Strengths no competitor has: the accessibility panel and statement, measured
  benchmarks, the release banner, a browser Lab.

## 2. Search engines in 2026

- **Ranking.** Helpful content has been part of core ranking since March 2024;
  2026 core updates landed in March and May. E-E-A-T is a rater concept: what
  moves rankings is first-hand, original material (our corpus statistics and
  benchmarks), a named maintainer and a visible history. Pages made to catch
  query variations count as scaled content abuse (Google, "AI features and your
  website").
- **Core Web Vitals** (75th percentile of field data): LCP ≤ 2.5 s, INP ≤ 200 ms,
  CLS ≤ 0.1. Claims of a 2026 tightening have no primary source.
- **Rich results still rendered**: Software app, Breadcrumb, Organization,
  Article, Video, Dataset (Dataset Search only), Profile page, Review snippet.
  HowTo rich results were removed in 2023 and FAQ rich results for every site on
  2026-05-07. Both schemas stay valid and are still read for understanding by
  Google, Bing and AI engines, so we keep them only where the content is truly a
  FAQ or a procedure, never as decoration.
- **hreflang**: every page lists every language variant including itself,
  reciprocally, plus `x-default`; canonical is self-referencing per language
  (`/fr/x` never canonicalizes to `/x`). We emit it in the `<head>` and repeat it
  in the sitemap (`xhtml:link`) from the same data.
- **Sitemaps**: `priority` and `changefreq` are ignored; `lastmod` is used only
  when consistently true, so it comes from the page's own modification date and
  is otherwise omitted, never the build time. Image sitemaps only read
  `image:loc`.
- **IndexNow** reaches Bing, Yandex, Seznam, Naver, Yep, the Internet Archive and
  Amazon (indexnow.org/searchengines.json); Google does not take part. Bing
  matters twice: it feeds Copilot, DuckDuckGo and much of ChatGPT search.
- **llms.txt** is a proposal (llmstxt.org, 2024). Google says Search does not use
  it; Ahrefs found 97 % of files never requested. Its real readers are coding and
  IDE agents. We ship it because it is generated for free and gives agents a
  clean, current map of the docs; we expect no ranking gain.

## 3. Answer engines: who fetches, who cites

| Token                                                 | Role                                            | Our policy |
| ----------------------------------------------------- | ----------------------------------------------- | ---------- |
| Googlebot                                             | Search, AI Overviews, AI Mode                   | allow      |
| Google-Extended (control token)                       | Gemini training and grounding, not AI Overviews | allow      |
| Bingbot                                               | Bing, Copilot, DuckDuckGo, ChatGPT grounding    | allow      |
| OAI-SearchBot / ChatGPT-User / GPTBot                 | ChatGPT search / user fetch / training          | allow      |
| Claude-SearchBot / Claude-User / ClaudeBot            | Claude search / user fetch / training           | allow      |
| PerplexityBot / Perplexity-User                       | Perplexity index / user fetch                   | allow      |
| Applebot / Applebot-Extended (control token)          | Siri, Spotlight / Apple Intelligence training   | allow      |
| meta-externalagent / meta-webindexer                  | Meta AI training / Meta AI search citations     | allow      |
| Amazonbot / Amzn-SearchBot                            | Amazon AI / Alexa search                        | allow      |
| DuckAssistBot, MistralAI-User, MistralAI-Index, CCBot | DuckAssist, Le Chat, Common Crawl               | allow      |

An open-source project wants to be learned and cited: every token is allowed and
named explicitly, so a later blanket rule elsewhere cannot silently exclude one,
and the purpose of each is written next to it in `robots.txt`.

How sources get picked:

- **Google AI Overviews / AI Mode**: any indexed, snippet-eligible page; answers
  fan out into many sub-queries, so only about 38 % of citations rank in the top
  10 (Ahrefs 2026). A clear passage answering one sub-question can be cited
  without the page ranking for the head query.
- **ChatGPT search** needs OAI-SearchBot and a Bing index entry; **Copilot**
  grounds on Bing; **Perplexity** and **Claude** have their own indexes plus live
  fetches.
- **Source mix**: Wikipedia is about half of ChatGPT's top sources, Reddit about
  half of Perplexity's and a fifth of AI Overviews'; YouTube and GitHub rise for
  software. Our entity must exist there (see off-site actions).
- **GEO research** (Aggarwal et al., KDD 2024): adding statistics, quotations and
  cited sources raised visibility by 30–40 %; keyword stuffing did nothing. The
  pages that get quoted give a direct answer in the first sentence under a
  question heading, numbers with units and dates, comparison tables, numbered
  steps, definitions, a visible "last updated" date and a named author.

## 4. The best sites of our domain

| Site                  | What it does well                                                                                | What it misses                                            |
| --------------------- | ------------------------------------------------------------------------------------------------ | --------------------------------------------------------- |
| colemak.com           | benefit pages (/Ergonomic, /Fast), /FAQ, /Compare, per-OS install pages; 20 years of links       | no description, OG, JSON-LD or sitemap                    |
| colemakmods.github.io | `/analyze.html` is _the_ answer for "keyboard layout analyzer"                                   | no metadata                                               |
| bepo.fr               | AFNOR standard, press, Wikipedia; printable brochure                                             | no description, OG, JSON-LD, robots or sitemap            |
| ergol.org             | closest competitor: "Ergo-L ou Bépo ?" page, alternatives, FAQ, glossary, analyzer, lessons, RSS | no lang, canonical or JSON-LD; one og:title for all pages |
| optimot.fr            | canonical, descriptions, OG/Twitter, release notes, compare page                                 | duplicated titles, no JSON-LD                             |
| monkeytype.com        | brand and links                                                                                  | one title and description for every route (SPA)           |
| keybr.com             | 39 localized URL sets with hreflang and x-default; already supports Ergopti                      | no JSON-LD or canonical                                   |
| karabiner-elements    | task-titled docs ("Change a key to another key")                                                 | relative `<loc>` in its sitemap: the sitemap is invalid   |
| kanata                | the GitHub README ranks, with a comparison with KMonad                                           | 400 KB single-page config guide without description       |
| espanso.org           | canonical, hreflang, task titles; its package hub ranks for long-tail queries                    | home page without description                             |
| Raycast               | "Raycast vs Alfred" pages with FAQPage, llms.txt and llms-full.txt, Markdown twins, RSS + Atom   | —                                                         |
| Stripe docs           | task-first titles and descriptions, Markdown twin per page, hreflang, content signals in robots  | —                                                         |
| Linear                | dated changelog URLs with RSS, every page as Markdown, concept-defining descriptions             | —                                                         |

Lessons we adopt: valid basics everywhere (Optimot, Espanso); real URLs per
language with hreflang (keybr, Stripe); "X vs Y" and "alternatives" pages
(Raycast, Ergo-L); a FAQ and a glossary used as link targets (Ergo-L, Colemak);
indexable static text around browser tools (Mod-DH, Ergo-L `/stats/`); a dated
changelog with feeds (Linear, Raycast); per-OS install pages (Colemak, Optimot);
printables and listings that earn links (bépo, Ergo-L, keybr).

## 5. Performance tools and the GitHub Pages ceiling

| Tool                | What it scores                                                                                                  |
| ------------------- | --------------------------------------------------------------------------------------------------------------- |
| Lighthouse 13 / PSI | Performance = TBT 30 %, LCP 25 %, CLS 25 %, FCP 10 %, Speed Index 10 %; plus Accessibility, Best Practices, SEO |
| GTmetrix            | grade = Lighthouse performance 60 % + "Structure" 40 % (own weighting, keep-alive, CDN, `@import`)              |
| Pingdom             | YSlow-style rules: requests, compression, expires headers, redirects, cookie-free domains                       |
| WebPageTest         | real browsers; grades for TTFB, keep-alive, compression, static caching, CDN                                    |
| Yellow Lab Tools    | weight, requests, domains, DOM size and depth, CSS complexity, fonts (count, WOFF2, unused ranges), caching     |

GitHub Pages (measured with `curl -I`): Fastly over HTTP/2, no HTTP/3, gzip
only (no Brotli: the `.br` files the build writes are never served),
`cache-control: max-age=600` on every file, HSTS without `preload`, and no
custom header at all. What we therefore cannot fix: "cache static content",
"cachingTooShort", "add Expires headers", HSTS preload, `frame-ancestors`,
`X-Frame-Options`, `Permissions-Policy` and CSP reporting. What we control and
the gate enforces: request count, page weight, no third-party bloat, explicit
image dimensions (CLS 0), fingerprinted assets, WOFF2 fonts, a CSP in a
`<meta>` with build-time script hashes (no nonces on a static site).

## 6. Keyword map

Intent groups with the English query (now) and the French query (with `/fr/`).
"Owner" is who answers best today.

| Intent             | English query                                                                                                 | French query                                                    | Owner today                    | Our page                     |
| ------------------ | ------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------- | ------------------------------ | ---------------------------- |
| Brand              | ergopti, ergopti keyboard layout                                                                              | ergopti, disposition ergopti                                    | nobody                         | `/`, `/about`                |
| Layout discovery   | ergonomic keyboard layout for French and English                                                              | disposition clavier ergonomique, meilleure disposition français | bépo, Ergo-L                   | `/layout`                    |
| Layout discovery   | French programmer keyboard layout                                                                             | disposition clavier pour programmer en français                 | Ergo-L                         | `/layout`                    |
| AZERTY replacement | AZERTY alternative                                                                                            | alternative à azerty, azerty ergonomique, azerty amélioré       | press articles on AFNOR        | `/compare/ergopti-vs-azerty` |
| Choice             | which keyboard layout should I choose                                                                         | quelle disposition clavier choisir                              | linuxfr, macg                  | `/compare`                   |
| Comparison         | bepo vs ergo-l, colemak vs ergopti                                                                            | bépo ou ergo-l, ergopti ou bépo, optimot ou ergo-l              | ergol.org, Wikipedia           | `/compare/ergopti-vs-*`      |
| Analysis           | keyboard layout analyzer, compare keyboard layouts                                                            | analyseur disposition clavier, comparer dispositions            | Mod-DH analyzer, Ergo-L /stats | `/lab/compare`               |
| Statistics         | keyboard layout SFB statistics                                                                                | statistiques disposition clavier                                | analyzers                      | `/layout/benchmarks`         |
| Install            | install ergopti windows / mac / linux                                                                         | installer ergopti windows / mac / linux                         | nobody                         | `/layout/install/*`          |
| Learning           | how long to learn a new keyboard layout                                                                       | apprendre une nouvelle disposition clavier, combien de temps    | weak forum threads             | `/layout/learn`              |
| Practice           | typing practice ergopti                                                                                       | entraînement dactylographie ergopti, test de frappe             | keybr (supports Ergopti)       | `/lab/typing`                |
| Text expansion     | free text expander windows mac linux, open source text expander                                               | expansion de texte gratuit, hotstrings                          | Espanso, AlternativeTo         | `/app/hotstrings`            |
| AI typing          | local AI autocomplete, offline AI text completion                                                             | autocomplétion IA locale                                        | macOS-only or cloud tools      | `/app/ai`                    |
| Remapping          | home row mods windows mac linux, tap-hold keys                                                                | home row mods, touches tap-hold, remapper clavier               | Kanata README, QMK docs        | `/app/tap-hold`              |
| Alternatives       | espanso alternative, karabiner alternative windows, autohotkey alternative mac, textexpander free alternative | alternative à espanso, alternative à autohotkey                 | AlternativeTo, listicles       | `/alternatives/*`            |
| Glossary           | what is an SFB, dead key, layer, roll                                                                         | qu'est-ce qu'un SFB, touche morte, couche                       | ergol.org glossary             | `/glossary#…`                |
| Releases           | ergopti changelog, ergopti latest version                                                                     | nouveautés ergopti                                              | GitHub releases                | `/changelog`                 |

## 7. Recommended pages and information architecture

English slugs at the root; the French site mirrors them under `/fr/` with the
same slug (one translation table, reciprocal hreflang). Every page opens with a
40–60-word direct answer to its query.

| Path                                                               | Answers                                                       | JSON-LD                                    |
| ------------------------------------------------------------------ | ------------------------------------------------------------- | ------------------------------------------ |
| `/`                                                                | what Ergopti is, for whom, how the three products relate      | WebSite, Organization, SoftwareApplication |
| `/layout`                                                          | ergonomic layout for French + English + code                  | SoftwareApplication, BreadcrumbList        |
| `/layout/install` + `/windows` `/macos` `/linux`                   | how to install the layout on each OS                          | HowTo (ordered steps), BreadcrumbList      |
| `/layout/learn`                                                    | how long and how to learn a new layout                        | Article, FAQPage                           |
| `/layout/benchmarks`                                               | measured statistics against other layouts                     | Dataset, BreadcrumbList                    |
| `/app`                                                             | free text expander + AI autocomplete on Windows/macOS/Linux   | SoftwareApplication                        |
| `/app/install`                                                     | how to install the app                                        | HowTo                                      |
| `/app/hotstrings`, `/app/tap-hold`, `/app/ai`                      | the three features, one query each                            | TechArticle, BreadcrumbList                |
| `/app/faq`                                                         | real user questions, answered visibly                         | FAQPage                                    |
| `/lab`, `/lab/try`, `/lab/compare`, `/lab/optimise`, `/lab/typing` | try, analyze, optimize, practice; static text above each tool | SoftwareApplication (WebApplication)       |
| `/compare`                                                         | which layout to choose, neutral, numbers from the Lab         | Article, BreadcrumbList                    |
| `/compare/ergopti-vs-{bepo,ergo-l,optimot,azerty,colemak-dh}`      | each "X vs Y" with a table and a verdict                      | FAQPage, BreadcrumbList                    |
| `/alternatives/{espanso,karabiner,autohotkey,textexpander}`        | "X alternative" with an honest table                          | SoftwareApplication, FAQPage               |
| `/glossary`                                                        | SFB, roll, scissor, dead key, layer, tap-hold, hotstring…     | DefinedTermSet                             |
| `/changelog` (+ `/changelog.xml`, `/changelog.atom`)               | what changed and when                                         | —                                          |
| `/about`                                                           | who makes it, license, history, links                         | Organization, Person, ProfilePage          |
| `/accessibility`                                                   | the accessibility statement                                   | WebPage                                    |

Former French URLs stay as `noindex` redirect pages (already the site's
`LegacyRedirect`), never in the sitemap; the gate proves it.

Internal linking: global nav (Layout, App, Lab, Compare, Docs), breadcrumbs on
every inner page, glossary terms linked on first use, each comparison page
linking to its Lab comparison and to the install page, every page reachable
from at least one other page (the gate refuses an orphan).

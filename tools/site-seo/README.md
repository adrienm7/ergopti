<!-- tools/site-seo/README.md -->

# Site SEO tooling

These tools handle SEO and answer-engine optimisation for ergopti.fr, and they work with any
framework. The audit behind them is
[docs/site-redesign/seo-audit.md](../../docs/site-redesign/seo-audit.md), and the writing rules are in
[content-guide.md](../../docs/site-redesign/content-guide.md).

The tooling has three parts:

1. **Builders** that pages call while they render. They are ESM modules with no dependencies:
   `lib/head.js`, `lib/jsonld.js` and `lib/config.js`.
2. **One post-build step**, `cli.js generate`. It reads the prerendered output and writes the
   share images, `sitemap.xml`, `sitemap-images.xml`, `robots.txt`, `llms.txt`, one `llms-full.txt` per
   language (`/llms-full.txt`, `/fr/llms-full.txt`),
   the IndexNow key file and the release feeds. It can also add the meta CSP.
3. **One post-build gate**, `cli.js gate`. It fails the build when a page breaks a rule.

`seo.config.json` is the single source for the origin, the locales, the verification tokens,
the crawler policy, the share-image style, the gate thresholds and the CSP. Change a value
there, never in a page. It names a product as `{product.field}` of `manifest/products.json`,
and `validateConfig` fills it from the two manifests.

## 1. In a page (SvelteKit example)

```svelte
<script>
	import paths from '#manifest/paths.json';
	import products from '#manifest/products.json';
	import seoConfig from '#site-seo/seo.config.json';
	import { validateConfig } from '#site-seo/lib/config.js';
	import { headTags } from '#site-seo/lib/head.js';
	import * as ld from '#site-seo/lib/jsonld.js';

	const config = validateConfig(seoConfig, { products, paths });
	const head = headTags(config, {
		path: '/layout', // the page's own path, without the base
		title: 'Ergonomic keyboard layout for French and English — Ergopti',
		description: 'Ergopti puts the most frequent French and English letters …',
		translations: ['en', 'fr'], // the locales this page exists in, its own included
		modified: '2026-12-01', // the content's real last change: becomes lastmod
		jsonld: [
			ld.softwareApplication(config, {
				name: 'Ergopti',
				description: '…',
				path: '/layout',
				category: 'UtilitiesApplication',
				operatingSystem: 'Windows, macOS, Linux'
			}),
			ld.breadcrumbList(config, [
				{ name: 'Home', path: '/' },
				{ name: 'Layout', path: '/layout' }
			])
		]
	});
</script>

<svelte:head>{@html head}</svelte:head>
```

`headTags` writes these tags:

- the title, the description and a self canonical in the page's own language;
- `robots`;
- the reciprocal hreflang set with `x-default`;
- the Open Graph tags, including `og:url` and `og:locale` with its alternates;
- `twitter:card`;
- the verification metas;
- a link to `llms.txt`;
- one JSON-LD `@graph`.

If a page does not set `image`, `og:image` is `/og/<slug>.png`, and the generate step renders
that image from the page's title and description. `headTagList` returns the same tags as data.

Remove the current `og:*` tags from `app.html`: each page now emits its own.

Builders in `jsonld.js`:

| Builder               | Output                                                                                      |
| --------------------- | ------------------------------------------------------------------------------------------- |
| `organization`        | the Organization node (stable `@id`)                                                        |
| `person`              | the Person node (stable `@id`)                                                              |
| `website`             | the WebSite node (stable `@id`)                                                             |
| `webPage`             | a WebPage node                                                                              |
| `softwareApplication` | a SoftwareApplication node; set `type: 'WebApplication'` for the Lab                        |
| `softwareSourceCode`  | a SoftwareSourceCode node                                                                   |
| `breadcrumbList`      | a BreadcrumbList node                                                                       |
| `faqPage`             | a FAQPage node; its questions must be visible on the page                                   |
| `howTo`               | a HowTo node; its steps are the visible `<ol>`                                              |
| `dataset`             | a Dataset node; the description needs 50 characters or more                                 |
| `definedTermSet`      | the glossary; each term's `url` is `/glossary#<id>`, and its aliases become `alternateName` |
| `graph`               | wraps the nodes in one JSON-LD document                                                     |
| `serializeJsonLd`     | serialises a document for a `<script>` tag                                                  |
| `validateJsonLd`      | the same validator the gate uses                                                            |

## 2. After the build

```sh
npm run build
node tools/site-seo/cli.js generate build            # by hand; `npm run build` already ends with it
node tools/site-seo/cli.js gate build
```

Optional flags of `generate`:

- `--releases=releases.json` takes a snapshot of `GET /repos/adrienm7/ergopti/releases` and
  writes `changelog.xml` (RSS) and `changelog.atom`. Drafts and prereleases are left out.
- `--csp` adds a `<meta http-equiv="Content-Security-Policy">` to every page, with a SHA-256
  hash for each inline script.
  - A meta policy cannot carry `frame-ancestors` or reporting, so the config refuses them.
  - A page with an inline `on…=` handler stops the step.
  - Test the pages in a browser before you turn it on. Use the browser console to find any
    blocked source and add it to `seo.config.json` → `csp`.

`build-site-seo.cjs`, the last step of `npm run build`, runs it on the site itself, before the
build is hashed and tested: the deploy publishes exactly the bytes CI tested. A copy under a
base path (`BASE_PATH=/dev`) gets none of these files, and all its pages say `noindex`. CI
checks both with `build-site-seo.cjs --check <site>`.

The gate reads only the build output, and every finding names the page, the rule and the
fix:

- **Head tags:**
  - title (10–65 characters) and description (50–165), each unique across the site;
  - canonical, which must be the page's own URL, and `og:url`;
  - `og:title`, `og:description` and `twitter:card`;
  - `og:image`, which must be present in the build;
  - `<html lang>`.
- **JSON-LD:** it must parse, have a valid `@context` and the required properties, and every
  FAQ question must be visible on the page.
- **Dates:** a page whose data says it is an article shows no `<time>`, no `article:…_time`
  and no date in that data: the texts of the site have none.
- **Headings:** exactly one `<h1>`, and no skipped level.
- **Images:** every `<img>` has an `alt` (empty when decorative) and either `width` and
  `height` or an `aspect-ratio` (this is what keeps CLS at 0).
- **Links:** no broken internal link or `#anchor`, and no indexable page without an inbound
  link (orphan).
- **hreflang:** the set includes the page itself and `x-default`, and every version links back
  in its own language.
- **Generated files:** `sitemap.xml`, `sitemap-images.xml`, `robots.txt` and `llms.txt` must
  equal what the generators would write now.
- **Budget, per page:** requests, third-party requests, transferred weight (gzip, as GitHub
  Pages serves it) and HTML size. The limits are in `seo.config.json` → `gate.budget`.

A page is indexable unless it sets `noindex`, redirects with `meta refresh` (the
`LegacyRedirect` pages), has a canonical that points elsewhere, or sits on a path listed in
`gate.excluded_paths`. An entry that ends with `/` excludes everything below it.
`gate.excluded_public` lists `{path ids}` of `manifest/paths.json`, whose published URL is excluded
the same way: that is how the app web views are kept out. Only indexable pages go into the
sitemaps and `llms.txt`.

On the current build (2026-12-21) the gate reports 120 findings on 20 indexable pages:

- No canonical, no matching `og:url` and no `twitter:card` on any page.
- JSON-LD on only 2 pages.
- The first heading is an `<h2>` on every page.
- The header logo `<img>` has no dimensions.
- `/ergoptia/presentation` links to `./`, which is `/ergoptia/`, a 404 on GitHub Pages.
- The `/ergoptia` description is 236 characters.

## 3. Browser performance budget

```sh
node tools/site-seo/cli.js budget build            # set CHROMIUM_EXECUTABLE if the pinned Playwright has no browser
```

The command serves the build the way GitHub Pages does (gzip, the same URL mapping) and loads
every indexable page in headless Chromium. It applies the network and CPU profile in
`gate.browser.profile` (Lighthouse desktop: 40 ms RTT, 10 Mbit/s, CPU ×1) and refuses every
third-party request, so the run is offline and repeatable.

It measures FCP, LCP, CLS and TBT (the long-task time beyond 50 ms after FCP), plus requests
and transferred bytes, then compares each page with these limits:

| Metric              | Gate (fails)        | Target (reported only) |
| ------------------- | ------------------- | ---------------------- |
| FCP                 | ≤ 500 ms            | ≤ 500 ms               |
| LCP                 | ≤ 1000 ms           | ≤ 500 ms               |
| CLS                 | 0 (at 3 decimals)   | —                      |
| TBT                 | 0 ms                | —                      |
| Requests and weight | as in `gate.budget` | —                      |

`tools/test/browser/site-seo-budget.playwright.cjs` proves that each of these limits can fail.

On the current build (2026-12-21), FCP and LCP are 230–280 ms. The budget still reports these
failures:

- **Third-party requests:** Google Fonts ×2 on the former pages.
- **CLS:**
  - 0.13 on `/ergopti` and `/ergopti/presentation`;
  - 0.004–0.016 on most other pages.
- **TBT:** up to 161 ms (`/ergopti/benchmarks`, `/ergopti/installation`).
- **Requests:** 60–94 on the Lab and benchmark pages.

To bring these into the budget:

- Self-host the fonts as WOFF2 subsets.
- Give every image and embed its dimensions.
- Split the long tasks.

## 4. In the deploy workflow (production only)

The deploy job already checks out the old `gh-pages` tree before overwriting it. Keep its
sitemap and ping IndexNow once the push has succeeded:

```sh
# before the old tree is cleared (DEPLOY_DIR=.)
if [[ -f "$GHP/sitemap.xml" ]]; then PREVIOUS="$RUNNER_TEMP/previous-sitemap.xml"; cp "$GHP/sitemap.xml" "$PREVIOUS"; else PREVIOUS=none; fi
# after `git push origin gh-pages`, main only
node "$GITHUB_WORKSPACE/tools/site-seo/cli.js" indexnow --current="$SITE/sitemap.xml" --previous="$PREVIOUS"
```

The step submits only new URLs and URLs whose `lastmod` changed. Any answer other than 200 or
202 turns the job red. The key file `/<key>.txt` is published by `generate`; the key is public
by design.

## Verification tokens

Put the Google Search Console, Bing Webmaster Tools and Yandex tokens in `verification`. Until
then they are `null` and no verification meta is written. The DNS method needs no token.

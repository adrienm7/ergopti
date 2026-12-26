<!-- docs/design/website.md -->

# The website: decisions and acceptance criteria

Why ergopti.fr is built the way it is, and what a page must meet before it
ships. The rules themselves are in the skills `website` and `quality-bar`.

## Decisions

### Static pages with no script

SvelteKit prerenders every page; the `(site)` route group sets `csr = false`,
so its pages ship HTML and CSS only. The menu of a narrow screen is a popover,
folded text is a `details`, and the theme choice is a group of radio buttons
the stylesheet reads with `:has()`. A tool that needs a script loads it on its
own page. The cost: the theme choice holds for the open page only, since
nothing can remember it without a script.

### Search in the browser

`npm run build` ends with Pagefind, which indexes the main content of the new
pages. The search page has the only script of the group; it loads the index at
the first search and shows the results as a plain list. No server and no
third-party service sees a query.

### Colors solved from two hues

`lib/design/tokens.json` gives a surface a lightness and a text a contrast
ratio. `palette.js` searches for the lightness that reaches the ratio, so AAA
is an input of the palette and a new hue cannot lower it. The output is
hexadecimal: the browser paints exactly what the gate measured, where
`oklch()` would leave the gamut mapping to each browser.

### Styles inside the page, fonts that may stay away

Each page carries its stylesheets, so no request stands before the first
paint. The two heading fonts are served from the site and declared
`font-display: optional`: a font that arrives late is not used on that visit,
and the text never moves. Body text uses the system font.

### One order for the cascade

`app.html` declares the layers `reset, vendor, tokens, base, components,
page`. A rule outside a layer is refused by the gate. A browser that does not
know layers ignores all of them and shows the plain document.

### Data and words outside the pages

Numbers come from `content/data/_generated/`, competitors from the sourced
catalogue, dates from the Git history, words from one catalogue per locale. A
page names what it wants, and the build stops when the data no longer has it.

## Acceptance criteria

| Criterion                                                  | Checked by                                                                                |
| ---------------------------------------------------------- | ----------------------------------------------------------------------------------------- |
| AAA contrast in both themes, for any hue                   | `test:site-design`                                                                        |
| No px, `!important`, typed color or unlayered rule         | `test:site-design`                                                                        |
| No script on a page of the `(site)` group, search excepted | `test:site-design`                                                                        |
| No typed release status                                    | `test:site-design`                                                                        |
| Every generic element has a reason                         | `test:site-semantic-html`                                                                 |
| Every page is in the accessibility scan                    | `test:site-accessibility-ratchet`                                                         |
| No broken internal link                                    | the build itself                                                                          |
| Posts dated from the full history                          | `test:site-content`, and the build on a shallow clone                                     |
| Titles, descriptions, links, sitemaps, weight of a page    | `tools/site-seo` gate, on both builds in CI                                               |
| LCP 1.0 s at most, CLS 0, TBT 0, INP 50 ms at most         | by hand on three pages; `tools/site-seo` holds the browser gate (`budget`), not run in CI |
| Readable without script, images or styles                  | by hand on five pages; no gate yet                                                        |
| Correct in very old browsers                               | not checked yet                                                                           |

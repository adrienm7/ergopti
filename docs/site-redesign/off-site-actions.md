<!-- docs/site-redesign/off-site-actions.md -->

# Off-site actions for the maintainer

Answer engines cite Wikipedia, GitHub, Reddit, YouTube and directories far more
than small sites (see [seo-audit.md](seo-audit.md), section 3). These actions need
the maintainer's accounts; none can be automated from the repository. Do them
after the new site is live, so every link points at the final URLs.

## Accounts and verification

1. Google Search Console: add the `ergopti.fr` domain property (DNS TXT record),
   submit `https://ergopti.fr/sitemap.xml`. If you prefer the HTML meta method,
   put the token in `tools/site-seo/seo.config.json` → `verification.google`.
2. Bing Webmaster Tools: import from Search Console, or put the token in
   `verification.bing`. Bing feeds Copilot, DuckDuckGo and ChatGPT search; its
   "AI Performance" report shows citations.
3. IndexNow needs nothing more: the key file is published by the build and the
   deploy workflow pings after each production deploy.

## GitHub (the most cited source for software)

4. Repository description: "Ergonomic keyboard layout for French and English,
   with a free Windows/macOS/Linux app (hotstrings, tap-hold, local AI
   autocomplete)". Website field: `https://ergopti.fr`.
5. Topics: `keyboard-layout`, `ergonomic-keyboard`, `french`, `azerty`,
   `bepo`, `colemak`, `text-expander`, `hotstrings`, `autohotkey`,
   `hammerspoon`, `tap-hold`, `home-row-mods`, `typing`, `keyboard-remapping`.
6. README: open with the same two-sentence definition as the home page, a
   "Ergopti vs other layouts" table and a link to each install page. Add a
   social preview image (Settings → General → Social preview): upload
   `tools/social-preview/picture/social-preview.png`
   ([how to change it](../../tools/social-preview/README.md)).
7. Make the `adrienm7/ergol` fork's description say it is a fork of Ergo-L, not
   Ergopti, to stop engines merging the two.
8. Publish every release with notes (they feed `/changelog` and the feeds).
9. npm packages (`@ergopti/*`): fill `description`, `keywords`, `homepage` and
   `repository` in each published `package.json`, with a README that links to
   the site.

## Knowledge graph

10. Wikidata: create an item "Ergopti" (instance of: keyboard layout; developer;
    licence; official website; source code repository; operating systems;
    inception date). Add its id to `organization.same_as` in the SEO config.
11. Wikipedia: add Ergopti to "List of Latin-script keyboard layouts" (French
    section) once an independent source exists (press article, linuxfr
    journal); a standalone article needs secondary sources.

## Directories and communities

12. AlternativeTo: list Ergopti+ as an alternative to Espanso, AutoHotkey,
    Karabiner-Elements and TextExpander, and the layout next to Bépo and
    Colemak.
13. keybr.com already supports Ergopti: link to it from `/lab/typing` and ask
    for a link back. Request a Monkeytype layout entry.
14. linuxfr.org: a journal presenting the layout and the benchmarks (French
    communities cite it; it is also the independent source Wikipedia needs).
15. Reddit: r/KeyboardLayouts, r/ErgoMechKeyboards, r/france: share the benchmark
    methodology and answer layout questions as yourself, linking to pages only
    when they answer the question.
16. Hacker News "Show HN" and Product Hunt for the app (local AI autocomplete on
    three OS is the hook), on a weekday morning (US time), once the English site
    is complete.
17. Forums: forum.colemak.com, the Bépo and Ergo-L Discords, macg.co forums.
18. YouTube: a 60-second demo per feature (hotstrings, tap-hold, AI). AI
    Overviews cite YouTube heavily; embed each on its feature page.
19. Printable cheat sheet (PDF) of the layout: printables earn links (bépo's
    brochure, Ergo-L's cavalier).

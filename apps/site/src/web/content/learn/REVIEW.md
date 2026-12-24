<!-- apps/site/src/web/content/learn/REVIEW.md -->

# Learn content: maintainer review

The claims that had no source in this repository were checked against their
external sources on 2026-12-22. What no source supported was corrected, hedged
or removed. None of them needs the maintainer to confirm it.

## Not checked against a live source

- bepo.fr did not answer: its quotes and `accessed` dates are unchanged. The
  Thomas Tempé share of é rests on `packages/layout/layouts/docs/research/bepo.md`.
- The 1878 Sholes patent scan, the IJHCI Engram article and keysolve's source
  were not opened.
- ISO/IEC 9995 key B00, ANSI-INCITS 154-1988, JIS X 6002-1980, the typewriter
  origin of the row stagger and the origin of AZERTY rest on Wikipedia.
- The import articles' export steps were not tried in the tools themselves.

## Former pages and their new place

The French history page `/ergopti/informations` is split as follows, for
redirects (the version history becomes the generated changelog).

| Old section (component > heading)                                                                                                                                                            | New post slug / destination                                                                                  |
| -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------ |
| `+page.svelte` <title>/meta « Informations sur la Disposition Ergopti »                                                                                                                      | left out: page chrome; the route as a whole best redirects to `how-ergopti-began`                            |
| `introduction_informations.svelte` > h1 « Informations sur la Disposition Ergopti »                                                                                                          | left out: title only, no fact                                                                                |
| `genese_sources.svelte` > « Genèse et inspirations » §1–2 (early 2022, Optimot, BÉPO user, decision to build own layout, what it takes)                                                      | `how-ergopti-began`                                                                                          |
| `genese_sources.svelte` > « Genèse et inspirations » §3 (Optim7, Optimot derivatives, digits wish)                                                                                           | `how-ergopti-began`                                                                                          |
| `genese_sources.svelte` > « Genèse et inspirations » §4–5 (rolls priority, SNTR vs TSRN, NT/NTR, ST/TS, same alternation as BÉPO/Optimot)                                                    | `how-ergopti-began` (the E post now links to it instead of repeating SNTR)                                   |
| `genese_sources.svelte` > « Genèse et inspirations » §6–7 (left-index key Q→P→W→★, É to ring finger, ~90% unchanged)                                                                         | `how-ergopti-began`                                                                                          |
| `genese_sources.svelte` > « Genèse et inspirations » §8–9 (Optim7 → HyperTexte via Zigmund → Ergopti, name meaning, 7 letters, ergopti.fr domain)                                            | `how-ergopti-began`                                                                                          |
| `genese_sources.svelte` > h3 « Comment la disposition a été développée » (steps 1–3, vowels left, shortcuts on accented vowels, C vs R reach, step 3 difficulty)                             | `how-the-ergopti-layout-was-built` (the E post's former copy is reduced to a link)                           |
| `genese_sources.svelte` > h3 « Simplification et utilisation de la couche AltGr » (AltGr layer, dead keys dropped, symbols on main rows, digits without Shift, Dvorak/Colemak/Neo/US QWERTY) | `ergopti-altgr-symbols-and-direct-numbers`                                                                   |
| `genese_sources.svelte` > h3 « Atouts d'Ergopti+ » (scores, ★ repeat key, comma key, idea from English layouts, AHK from Boo, CH/WH/OW/WO rolls)                                             | `what-ergopti-plus-adds`                                                                                     |
| `autocritiques.svelte` > « L’importance des compromis » §1 (cannot maximise everything) and §4 (least bad spot)                                                                              | `ergopti-known-compromises-in-key-placement`                                                                 |
| `autocritiques.svelte` > « L’importance des compromis » §2–3 (E not on index, La Disparition, log scale of the frequency keyboard, six index keys, U, load)                                  | `why-ergopti-puts-e-where-it-is` (La Disparition added there)                                                |
| `autocritiques.svelte` > « Distances non optimales » bullet E                                                                                                                                | `why-ergopti-puts-e-where-it-is`                                                                             |
| `autocritiques.svelte` > « Distances non optimales » bullets K, Q/Z, J/★                                                                                                                     | `ergopti-known-compromises-in-key-placement`                                                                 |
| `autocritiques.svelte` > « Non compatible avec les claviers très compacts » (6/5 columns, 6+7 columns, ◌̂ ◌̈ on 7th column and Shift+AltGr, not 1DFH, Ergo-L)                                  | `what-ergopti-is-not-built-for`                                                                              |
| `autocritiques.svelte` > HTML comment « Note : Une version 1DFH… »                                                                                                                           | left out: commented out in the source, never shown on the site (describes a 1DFH variant the maintainer hid) |
| `autocritiques.svelte` > « Quelques SFBs restants » (CT, NC>CR>CT>SC, PT, EO/OE, note: solved by Ergopti+)                                                                                   | `ergopti-known-compromises-in-key-placement`                                                                 |
| `autocritiques.svelte` > « Alternance des mains non maximale » (W on left index)                                                                                                             | `ergopti-known-compromises-in-key-placement`                                                                 |
| `autocritiques.svelte` > « Manque de logique pour certains placements de touches » (À/È swap, AltGr \ and `)                                                                                 | `ergopti-known-compromises-in-key-placement`                                                                 |
| `autocritiques.svelte` > « Manque de caractères et non optimisation pour les autres langues »                                                                                                | `what-ergopti-is-not-built-for`                                                                              |
| `changelog.svelte` > « Changelog » (#changelog), all versions 1.1 to 2.2.1                                                                                                                   | generated changelog (C's generator); posts only mention v1.1 = first public release, Oct 2024, as context    |
| `licence.svelte` > « Licence » (#licence), Permissions / Limitations / Conditions                                                                                                            | `ergopti-license-and-contact`                                                                                |
| `contact.svelte` > « Contact » (creator, GitHub issues, Discord BÉPO / Ergodis)                                                                                                              | `ergopti-license-and-contact`                                                                                |

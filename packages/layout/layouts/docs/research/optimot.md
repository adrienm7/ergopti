<!-- packages/layout/layouts/docs/research/optimot.md -->

# Optimot

## Summary

Optimot is a French and English keyboard layout by Patrick Jamet, presented
as an evolution of bépo that answers bépo's criticisms, with drivers for
Windows, macOS and Linux and about 2,500 characters reachable through dead
keys [1][2][3]. Its site was officially launched with version 1.6 on
16 June 2023, and the current version is 1.8 (January 2024, with a macOS
1.8.1 in March 2024) [4]. It targets ISO and ANSI staggered boards as well as
ortholinear and split boards [2]. It is published under CC BY-NC-SA, so the
Ergo-L authors classify it as non-free [1][5]. The brief's guess of "Pierre
Cuvillier" as author is not supported: every page carries "Copyright ©
2022-2026 Patrick Jamet" and the licence asks to credit "Patrick Jamet" [1]
[6].

## Genesis

- **Lineage.** The presentation page describes Optimot as building on "the
  experience of bépo" and as a response to criticisms of bépo [2]. A forum
  page also describes it as designed to fix bépo's weak points [7]. The bépo
  community lists it on its wiki among French layouts [8].
- **Dates.** The copyright range starts in 2022 [1]. The release notes begin
  at v1.6 (16 June 2023, official launch of optimot.fr) and do not document
  earlier versions [4]; the history of versions before 1.6 (the brief's "v1")
  could not be verified (tried optimot.fr, its release notes, the bépo wiki
  page and web search).
- **Releases documented** [4]:
  - 16 June 2023, v1.6: site launch, drivers on all platforms;
  - 19 June 2023: AutoHotkey driver option for AZERTY or QWERTY shortcuts;
  - 2 October 2023, Windows v1.6.1: fixes to Ctrl shortcuts on Z and Ç;
  - 1 December 2023, macOS v1.7: ISO and Ergo/ANSI variants merged, ANSI
    "variant A" added;
  - 23 January 2024, v1.8 (macOS, Windows): diaeresis on `^ ^`, circumflex and
    diaeresis tables revised for European languages and IT, `ç` on `^ m` and
    `Ç` on `^ ^ m` for boards without a Ç key;
  - 24 February 2024, Linux v1.8: new driver generation;
  - 24 March 2024, macOS v1.8.1: numeric keypad support.
- **Influence on Ergopti.** Ergopti's author discovered Optimot in early 2022
  as a long-time bépo user, and Ergopti's first versions (named Optim7) were
  direct derivatives of Optimot [9].

## Goals and design principles

Stated goals relative to bépo, from the presentation page [2]:

- **French**: reduce pinky strain, relieve the left index, reduce same-finger
  bigrams, increase rolls;
- **English**: move `w` to improve English typing;
- **other European languages**: group their characters behind the `^` key
  used as a modifier;
- **ergonomics**: the "variante A" hand placement on staggered boards, for
  wrist comfort;
- **adaptability**: keep efficiency on ortholinear (TypeMatrix, Planck) and
  split (Glove80, Moonlander) boards;
- **specialist users**: easier programming symbols, a reorganised science
  set, an arrows dead key, the full IPA, Greek and Cyrillic, bullets and
  typographic spaces [2].

The home page summarises these as comfort, flexibility and diversity [1].
The bépo wiki entry adds that all programming and European characters are
reachable directly, with Shift, or through the multifunction `^` dead key,
"so AltGr is not needed" for them [8].

## Key decisions and their rationale

Base layer as recorded in the KLAnext ISO file shipped in the Ergopti
repository (`packages/layout/layouts/catalog/platforms/web/kla_iso/others/optimot.fr.iso.json`,
author field "Patrick Jamet"; the file states no Optimot version) [10]. `⌫`
marks the extra Backspace the presentation page places between W and G on ISO
[2]; `^` is the circumflex dead key:

```text
$ « » " - + * / = ( ) @ #
  à j o é b f d l ' q x z
  a i e u , p t s r n ^ ç
k y è . w ⌫ g c m h v
```

- **Vowels left (`a i e u`), consonants right (`t s r n`)** → keeps bépo's
  alternation scheme; the left home row differs from bépo (`a u i e`) [2]
  [10]. The exact reason for the vowel order is not stated on the pages
  fetched; unverified.
- **`w` moved to the left bottom row** → stated English goal [2].
- **Symbols, not digits, in direct access on the number row** → the
  presentation page says many symbols are directly reachable and places `"`
  and `=` under the middle fingers; digits are not discussed there [2].
  Ergopti's author records that Optimot's designer prefers symbols in direct
  access, which Ergopti rejected [9]. Release 1.8.1 put digits in direct
  access on the top row only for numeric-keypad support on macOS [4].
- **Straight apostrophe `'` in direct access** [2].
- **`^` as a central dead key**: one press gives the circumflex table
  (circumflex letters, Spanish `ñ ¿ ¡`, programming symbols, superscript
  digits); a double press gives the diaeresis table (umlauts, `å æ œ ø ß`,
  subscript digits) [3]. Rationale: European characters without AltGr [2]
  [8].
- **Dead keys on Alt/AltGr for everything else** (Science `Alt·s`, Greek
  `Alt·g`, arrows `Alt·z`, currencies `Alt·$`, superscripts `Alt·e`, many
  diacritics, double press for heavier variants) [3]. Pressing Space after a
  dead key gives a default symbol or applies the diacritic, a wrong dead key
  can often be replaced, and pressing the same dead key again cancels it [3].
- **Accented letters**: `é`, `è`, `à` stay in direct access [10], while a
  forum user notes that other accented characters move to an accent layer,
  unlike bépo [11].
- **ANSI**: `k` sits between `w` and `g`, and `ç` comes from `^ m` [2].
- **Ortholinear boards**: `#`, `Z` and `Ç` move; swapping `$` with `@` and
  `#` is suggested so that Ctrl+`+`/Ctrl+`-` sit on the left [2].

## Tools, corpus and metrics used to design it

The Optimot pages fetched give no corpus, analyser or numeric metric [1][2]
[3][8]. A "Performances" page is referenced, but `optimot.fr/performances.html`
returned 404 [2]. The author communicates through a Discord server [1]. The
tool and corpus behind the author's own figures (for example the 10.3%
right-pinky load reported by the Ergo-L team, below) are not documented on the
pages fetched; unverified.

## Published metrics claims

| Metric                                     | Value                                     | Tool            | Corpus             | Source |
| ------------------------------------------ | ----------------------------------------- | --------------- | ------------------ | ------ |
| Characters available                       | about 2,500                               | n/a             | n/a                | [1][8] |
| Scientific signs / arrows                  | more than 180 / 100                       | n/a             | n/a                | [2]    |
| Right-pinky load, literary French          | 11.2%                                     | Ergo-L analyser | Ergo-L `fr` corpus | [5]    |
| Right-pinky load, French (author's figure) | 10.3%                                     | unstated        | unstated           | [5]    |
| SFB vs bépo, English                       | about half                                | Ergo-L analyser | Ergo-L `en` corpus | [5]    |
| SFB vs bépo, French                        | about one third (cut by about two thirds) | Ergo-L analyser | Ergo-L `fr` corpus | [5]    |
| Right-pinky load, French                   | over 11%                                  | Ergo-L analyser | unstated           | [12]   |

Notes: the Ergo-L corpora are downloadable from the Ergo-L repository [13].
No exact Optimot SFB percentage was found in a primary source. Ergopti's own
analyser records Optimot (ISO KLA file) at SFB 1.088% on the
`fr_don_quichotte` corpus and 1.262% on `corpus_nemolivier`
(`apps/ergoptia/src/_shared/tests/corpus/layout_analysis/library_golden.json`);
these are in-repository values, not the author's claims.

## Known weaknesses and criticisms

- **Right pinky** remains high (11.2% measured by the Ergo-L team for literary
  French, disputed by the author at 10.3%) [5].
- **English is secondary** for the author, according to the Ergo-L team [14].
- **Licence**: the non-commercial clause makes it non-free in the Ergo-L
  team's classification [14][15].
- **Digits not in direct access** (Ergopti's criticism) [9].
- **Adoption**: a LinuxFr poll of 2,264 votes counted 4 Optimot users (0.2%)
  [16]; this is a self-selected poll.
- **Windows limits**: some characters are unavailable with the native Windows
  driver; the AutoHotkey driver removes those limits [3].

## Relevance to Ergopti

Optimot is Ergopti's direct ancestor: it showed that bépo's SFBs and English
could be improved substantially while keeping its alternation [9]. Its `^`
multi-table dead key and the double-press convention are reusable ideas for
reaching rare characters without AltGr, and its symbol-first number row is the
decision Ergopti reversed in favour of direct digits [9].

## Sources

1. Optimot home page — https://optimot.fr/ (accessed 2026-12-21)
2. Optimot, présentation — https://optimot.fr/presentation.html (accessed
   2026-12-21)
3. Optimot, caractères et touches mortes — https://optimot.fr/touches-mortes.html
   (accessed 2026-12-21)
4. Optimot, release notes — https://optimot.fr/release-notes.html (accessed
   2026-12-21)
5. Bépo (Ergo-L site) — https://ergol.org/bepo/ (accessed 2026-12-21)
6. Ergopti repository,
   `packages/analysis/analyzer/catalog/common/layout_credits.json`, entry
   `optimot` (quotes the optimot.fr licence; local file, read 2026-12-21)
7. Panorama des dispositions et claviers ergonomiques — MacGeneration forums —
   https://forums.macg.co/threads/panorama-des-dispositions-et-claviers-ergonomiques.1394021/
   (seen in search results 2026-12-21; summary from search snippet)
8. Optimot — bépo wiki — https://bepo.fr/wiki/Optimot (accessed 2026-12-21)
9. Ergopti repository,
   `apps/site/src/web/routes/ergopti/informations/genese_sources.svelte`
   (local file, read 2026-12-21)
10. Ergopti repository,
    `packages/layout/layouts/catalog/platforms/web/kla_iso/others/optimot.fr.iso.json`
    (local file, read 2026-12-21)
11. Coming up with a new layout is HARD — Lemmy comment —
    https://next.lemm.ee/comment/1990586 (seen in search results 2026-12-21;
    summary from search snippet)
12. Analyse et optimisation — Ergo-L — https://ergol.org/articles/analyse_et_optimisation/
    (accessed 2026-12-21)
13. Ergo-L corpus directory — https://github.com/Nuclear-Squid/ergol/tree/main/corpus
    (accessed 2026-12-21)
14. Alternatives — Ergo-L — https://ergol.org/alternatives/ (accessed
    2026-12-21)
15. Ergo-L stats page (Optimot listed under `fr.nonfree`) —
    https://ergol.org/stats/ (accessed 2026-12-21)
16. Sondage « Votre disposition de clavier » — LinuxFr —
    https://linuxfr.org/sondages/votre-disposition-de-clavier (seen in search
    results 2026-12-21; summary from search snippet)

<!-- packages/layout/layouts/docs/research/ergopti.md -->

# Ergopti

## Summary

Ergopti is a French and English layout by Adrien Moyaux, designed for full ISO
keyboards (six columns on the left, seven on the right), with direct digits,
direct French accented letters, an AltGr symbol layer and an MIT licence
[1][2][3]. Work began in early 2022 as "Optim7", a derivative of Optimot; the
first public version was v1.1 in October 2024, and the changelog runs to
v2.2.1 (January 2026), while the layout source in the repository is v2.2.2
[1][4][5]. An extended version adds a ★ repeat/magic key and AutoHotkey,
Hammerspoon and Linux scripts on top of the base layout [1][4]. The public
site https://ergopti.fr serves the same informations page [6]. The informations
components are written directly in French and reference no i18n keys; only
the shared `Ergopti`, `SFB` and extended-version name components are imported
[1][2][4][7].

## Genesis

- **Starting point (early 2022).** The author, a bépo user "for many years",
  discovered Optimot and judged its improvements over bépo significant (far
  fewer SFBs, better English letter placement), but did not want to keep
  learning ever better layouts, so decided to build their own [1].
- **Optim7.** The first versions, named Optim7, were direct derivatives of
  Optimot, aiming to improve analyser scores and to fix choices the author
  disliked, chiefly digits in direct access, which Optimot does not offer [1].
  The repository keeps 37 numbered Optim7 snapshots whose file names record
  each change; v1 is titled "TSRN en SNTR + W interverti avec X", and later
  steps include "Enfin le CHW" (v22), "Retour à AIEU" (v30) and "Interversion
  du Z et du Ê" (v36) [8]. The v1 file's home row reads `a i e u , p s n t r`
  where Optimot's reads `a i e u , p t s r n` [8][9].
- **Divergence.** Ergopti soon departed from Optimot to optimise rolls, with
  many trials of the right home row; the left-index key changed from `Q` to
  `P` to `W`, then became the ★ key while `É` moved to the left ring finger
  [1]. About 90% of the layout stayed constant over the years [1].
- **Naming.** A Discord user, Zigmund, suggested "HyperTexte"; it proved hard
  to find in search engines because of "lien hypertexte", so about a month
  after the public release it was renamed Ergopti, from "ergo[nomie]" and
  "opti[misation]" joined by the `O`, seven letters, rarely used online; the
  domain ergopti.fr was registered then [1].

## Goals and design principles

The site describes a three-step method [1]:

1. split keys between hands to maximise alternation, putting all vowels on
   one side, as Dvorak, bépo and Optimot do;
2. put the most used keys on the home row and the rest by accessibility (for
   example, AZERTY `C` is easier than `R` because the left index moves down
   more easily than up);
3. move letters to reduce SFBs and scissors while maximising rolls, "the
   priority from the start".

Other stated principles: roll-maximising "without sacrificing hand
alternation", the same alternation as bépo or Optimot [1]; a heavily used
AltGr layer holding all symbols on the three letter rows, after dropping most
of bépo's and Optimot's exotic characters and dead keys [1]; digits in direct
access, which the author calls a large comfort gain that neither bépo nor
Optimot offer [1]; optimisation for French, English and code [1][10].

## Key decisions and their rationale

Base layer of Ergopti v2.2.2 (ISO, level 1), from the repository's layout
source; `^` and `¨` are dead keys [5]:

```text
$ 1 2 3 4 5 6 7 8 9 0 % =
  è y o w b f g h c x z ^
  a i e u . v s n t r q ¨
ê é à j , k m d l p '
```

- **Vowels on the left** → the left side has fewer keys on standard boards
  (one pinky column against three on the right), and consonants outnumber
  vowels even counting French accented vowels [1]. Cost: Ctrl-C/V-style
  shortcuts lose their consonants; the site says the shortcuts are duplicated
  on accented vowels [1].
- **`SNTR` right home row instead of bépo/Optimot `TSRN`** → `NT` is the most
  frequent consonant-consonant bigram and becomes an adjacent-finger roll, as
  does `NTR`; only `ST`/`TS` miss out [1].
- **`E` on the middle finger, not the index** → an index carries six keys,
  any of which could form an SFB with `E`; `U` combines with few letters and
  is safer there, and the load is shared with the middle finger [2].
- **`J` on a prime left-index key** → reserved for the extended version's
  features; the ★ key sits on the `U` column because doubled consonants are
  rarely followed by `U`, avoiding SFBs when ★ repeats a key [2].
- **`W` on the left index** despite alternation → no extra SFB on that finger
  and comfortable English rolls `WO`/`OW` [2].
- **Two dead keys in a seventh right column** (`^`, `¨`), also on
  Shift+AltGr for compact use [2].
- **v2.0 (January 2025): right-hand bottom and top rows swapped** → `TH` and
  `SH` much more comfortable on ISO (middle and ring fingers reach up more
  easily than down; the shorter index reaches down), `ND` more comfortable,
  `M` nearer `P`; no SFB change because finger assignment is unchanged [4].
- **v2.1 (January 2025): `C` and `G` swapped** → `C` more accessible, `CH`
  becomes an inward roll, `cd` loses its SFB; analysers score it slightly
  worse (`CT` replaces `SC` as SFB, on the ring finger), but the author finds
  `CT` less annoying in use [4].
- **v2.2 (October 2025)**: `€`, `%` and `=` permuted on the digit row, `$`
  direct and `€` on AltGr, `º ° ª` moved to `=` to free the `0` key for
  superscript and subscript digits; dead keys made more complete [4].
- **v2.2.1 (January 2026)**: `-`/`_` inversion fixed on the `¨` key, `í`/`Í`
  added, `/` easier through `^` then `¨`; the Windows driver uses Kana instead
  of AltGr to free Ctrl+Alt [4].
- **`À` and `È` swapped** (date not stated): the extended version uses `À`
  heavily, so it moved under a strong finger, leaving AltGr+`È` → `\` and
  AltGr+`À` → `` ` `` less mnemonic [2].
- **Rejected alternatives**: a 1DFH variant (impossible with direct accents;
  Ergo-L reaches it with a dead key) [2]; non-ordered digits or capitals not
  on Shift, rejected as harder to learn for little score gain [11].
- **Borrowed ideas**: the repeat key from English-language layouts, and
  AutoHotkey remapping of adjacent combinations from the Boo layout, used to
  get `CH`, `WH` and `OW/WO` rolls [1].

### Abandoned: the Ergopti++ variant

Ergopti++ put the rolls of Ergopti+ into the layout itself, with dead keys, so
that they worked with no app running. S was a dead key, for example: S then X
gave SK. It shipped in v2.2.0 and v2.2.1 for macOS and Linux, was paused from
v2.2.2, and the maintainer abandoned it on 2026-12-24.

The reason is that dead keys made typing fragile. With S as a dead key, S alone
types nothing until a second letter follows. That broke single letters, and above
all password fields, the login screen of the computer included. Ergoptia does the
same rolls better, with Ergopti+.

The lesson: a letter must never be a dead key in a published layout.
`tools/test/test-layout-letters-type-alone.cjs` checks it for the three systems.

The last commit that holds the generator's code and its rolls mapping
(`rolls_mappings`) is `fe3b39d56f`. The released files of v2.2.0 and v2.2.1 stay as
published, so the app still recognises the variant on a computer that has it.

## Tools, corpus and metrics used to design it

- **Analysers**: the benchmarks page offers files for KLAnext
  (https://klanext.keyboard-design.com/) in ISO, ISO+ and Ergodox versions,
  and Kalamine files for the Ergo-L analyser; it notes that the Ergo-L
  analyser's finger assignment differs (for example `À` on the ring finger),
  requiring a moved `K` [10].
- **Corpus caveats**: results depend strongly on the corpus (dialogue raises
  "je", formal text raises `z`, a corpus about trains raises `w`), so the
  site asks readers to treat benchmarks as general trends [11].
- **In-repository analyser**: the repository ships its own analysis engine
  and corpora (for example
  `packages/analysis/corpus/catalog/languages/french/original/don_quichotte.txt`)
  with recorded golden values [12].

## Published metrics claims

The informations pages publish no numeric score [1][2][4]. The values below
come from the repository's own analyser golden file
(`apps/ergoptia/src/_shared/tests/corpus/layout_analysis/library_golden.json`),
recorded by `tools/test/test-layout-analysis-engine.cjs`; both corpora are in
the repository [12].

| Metric                            | Value                  | Tool             | Corpus              | Source |
| --------------------------------- | ---------------------- | ---------------- | ------------------- | ------ |
| SFB, Ergopti (ISO)                | 0.996%                 | Ergopti analyser | `fr_don_quichotte`  | [12]   |
| SFB, Ergopti (ISO)                | 1.091%                 | Ergopti analyser | `corpus_nemolivier` | [12]   |
| SFB, extended version             | 0.510%                 | Ergopti analyser | `fr_don_quichotte`  | [12]   |
| SFB, Ergopti 2.1.2 1dk (Kalamine) | 0.474%                 | Ergopti analyser | `fr_don_quichotte`  | [12]   |
| Home-row share, Ergopti           | 66.315%                | Ergopti analyser | `fr_don_quichotte`  | [12]   |
| SFB, bépo / Optimot / Ergo-L      | 2.553 / 1.088 / 0.978% | Ergopti analyser | `fr_don_quichotte`  | [12]   |

Values are rounded to three decimals from the golden file. The bépo value
matches the 2.55% the Ergo-L site publishes for French [13].

## Known weaknesses and criticisms

The author's own "Autocritiques" section lists [2]:

- `E` on the middle finger instead of the index (accepted to avoid SFBs and
  overload);
- `K` far away in the middle of an ISO board, used in English `SK`, `CK`;
- `Q` and `Z` need right-pinky extension;
- `J` arguably too well placed for its frequency (reserved for the extended
  version);
- not suited to very compact boards and not 1DFH;
- remaining SFBs `CT`, `PT` ("sad" for an optimised layout) and, in English,
  `EO`/`OE` (`people`, `does`), all removed by the extended version;
- `W` on the left breaks maximal alternation;
- `À`/`È` AltGr symbols no longer mnemonic;
- few dead keys and symbol layers; not optimised for languages other than
  French and English.

The site also states that creating a layout is a matter of compromise and
that "sometimes every position is bad for a key" [2].

## Relevance to Ergopti

This file records Ergopti's own rationale for future comparison: its defining
choices (vowels left, `SNTR`, `E` off the index, direct digits and accents,
rolls first) can be checked against the regression values above, and the
changelog shows the author accepting worse analyser SFBs (v2.1) for comfort
the analysers miss [4].

## Sources

1. Ergopti repository,
   `apps/site/src/web/routes/ergopti/informations/genese_sources.svelte`
   (local file, read 2026-12-21)
2. Ergopti repository,
   `apps/site/src/web/routes/ergopti/informations/autocritiques.svelte`
   (local file, read 2026-12-21)
3. Ergopti repository,
   `packages/layout/layouts/catalog/common/ergopti/meta.toml` (local file,
   read 2026-12-21)
4. Ergopti repository,
   `apps/site/src/web/routes/ergopti/informations/changelog.svelte` (local
   file, read 2026-12-21)
5. Ergopti repository,
   `packages/layout/layouts/catalog/common/ergopti/sources/ergopti.toml`
   (local file, read 2026-12-21)
6. Informations sur la disposition Ergopti — https://ergopti.fr/ergopti/informations
   (accessed 2026-12-21)
7. Ergopti repository,
   `apps/site/src/web/routes/ergopti/informations/introduction_informations.svelte`
   (local file, read 2026-12-21)
8. Ergopti repository, `packages/layout/layouts/docs/history/0_old/ergodox/` (Optim7 v1 to
   v37 KLA files; local, read 2026-12-21)
9. Ergopti repository,
   `packages/layout/layouts/catalog/platforms/web/kla_iso/others/optimot.fr.iso.json`
   (local file, read 2026-12-21)
10. Ergopti repository,
    `apps/site/src/web/routes/ergopti/benchmarks/comparateurs_dispositions.svelte`
    (local file, read 2026-12-21)
11. Ergopti repository,
    `apps/site/src/web/routes/ergopti/benchmarks/corpus.svelte` (local file,
    read 2026-12-21)
12. Ergopti repository,
    `apps/ergoptia/src/_shared/tests/corpus/layout_analysis/library_golden.json`
    (local file, read 2026-12-21)
13. Présentation — Ergo-L — https://ergol.org/presentation/ (accessed
    2026-12-21)

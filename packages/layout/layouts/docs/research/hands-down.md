<!-- packages/layout/layouts/docs/research/hands-down.md -->

# Hands Down

## Summary

Hands Down is a family of layouts by R. Alan Reiser, documented on their
website `alanreiser.com/handsdown`. Their QMK and ZMK implementations are on
GitHub under `moutis` [1][7]. The project started in autumn 2020. The first
"Reference" layout was followed by Neu in early summer 2021. In summer 2021
came the "precious metals" variants (Gold, Silver, Bronze), each with a
letter on a thumb key. The "hard metals" variants (Titanium, Rhodium,
Vibranium) followed in summer and autumn 2022 [1][2][5]. The layouts are
designed mainly for English, with Japanese romaji and other European languages
also in mind [2][5][8]. The reference hardware is a 34-key split ergonomic
keyboard with home-row modifiers [1][5]. Native OS bundles are also offered
for ordinary row-stagger keyboards [1]. As of the pages we read, the author
recommends only the Neu family. Reference and Alt are kept as references only
[1][3].

## Genesis

- **The trigger.** In the author's account, they first tried Workman around
  Labor Day 2020 on a new Redox split keyboard, just after their literature PhD
  qualifying exams [5]. Workman "wasn't working" for them. A few weeks later they
  designed a layout called Notarise. After feedback on it, they posted a first
  request for comments on Hands Down and built the website to make wider peer
  review possible [5].
- **Earlier RSI.** The author says that holding modifiers such as
  Ctrl/Cmd+Z/X/C/V with the pinky or thumb was what first caused their
  repetitive strain injury, more than 20 years before [5]. This is the reason
  the project focuses on home-row modifiers and on pinky load.
- **A lineage of variants** [1][2][5]:
  - **Reference**, the original. Its statistics were sampled on 24 October
    2020 [4].
  - **Alt and Alt-x**, which trade slightly higher SFBs for less finger
    movement, and **Élan**, with punctuation on a thumb.
  - **Neu.** Design started "shortly after Élan in late 2020", while the specs
    for the multilingual Polyglot project were being drafted. Neu was released
    in early summer 2021 and became the base of the later family [1][2].
  - **Gold, Silver and Bronze** put `T`, `N` and `H` on a thumb key. They were
    designed alongside Neu and released during the 2021 Tokyo Olympics [1][2].
  - **Titanium, Rhodium and Vibranium** put `R` on a thumb key. They were
    released in summer and autumn 2022. By June 2022 the author typed
    exclusively on Rhodium [1][5].
- **Japanese and other languages.** The author teaches and writes in English
  and Japanese. Several variants note a `K` swap for Japanese romaji, because
  `K` is very frequent there [2][3][5]. They also planned work on Polyglot during
  a research year in France [5].
- **Later developments.** The Enthium layout's page says Enthium was derived
  from Hands Down Promethium by mirroring it horizontally and rearranging the
  punctuation. Enthium itself was released on 2 November 2024 [9]. A
  third-party blog snippet dates Promethium to 2024 [11]. We found no
  description of Promethium on Reiser's own site or in their GitHub README
  [1][7]. The Layouts Wiki files Promethium under 2024 [14], so its layout and
  date are **unverified** from a primary source here.
- **Documentation status.** The author warns that parts of the site have
  known discrepancies between pages and that "a full redesign of the
  documentation is pending" [3][5].

## Goals and design principles

- **No single metric.** Hands Down layouts "do not try to optimize for any
  single statistical measure". The author describes their method as a set of
  heuristics for trading off many statistics [2].
- **A "fingers-first" philosophy** [5]:
  - index fingers are dextrous but should not get the highest load, because
    the inner column moves the whole hand;
  - middle fingers are strong and take high-frequency work;
  - ring fingers are the least able to move independently, and row jumps are
    worst on them;
  - pinkies are weak and the most exposed to lateral stress;
  - thumbs are strong but neither fast nor dextrous. Reiser finds that more than
    three thumb keys causes "thumb confusion".
- **Phonotactics.** Letters are grouped by how they combine in syllables. For
  example, consonants that rarely occur next to each other share a column
  [1][4]. This is the stated reason for putting a consonant rather than `E` on
  the thumb. Consonants mark syllable boundaries, while a vowel is the core of a
  syllable and would break the mental "chunking" [2].
- **Very low SFBs, especially on pinky and ring,** with load graduated from
  pinky to index [2].
- **High alternation and high rolls,** with an in:out roll ratio approaching
  3:1 on Neu [2].
- **Home Row Modifiers as a design input.** Shift sits on the index, Ctrl/Cmd
  on the middle finger and Alt always on the ring finger. The index is kept
  lighter partly to leave room for Shift [5]. All published statistics,
  however, assume Shift on the thumbs, because no analyzer models
  multi-function keys [5].
- **"Smart keyboard" features as optional add-ons**: combos, Adaptive Keys,
  Linger Keys and Semantic Keys. The stats exclude them all [1][2].
- **"Built by hands for hands".** The author says they rejected swaps that won
  on analyzers but felt worse, and that every variant was used for at least a
  week [2][5].

## Key decisions and their rationale

Base layers as published, with letters only. Hands Down uses non-standard
Shift pairs for punctuation (for example Shift `-` gives `+` and Shift `,`
gives `|` [2]), which are left out here.

Hands Down Neu (any keyboard; ortho view) [2]:

```text
w f m p v  / . q " ' z
r s n t b  , a e i h j
x c l d g  - u o y k
```

Hands Down Reference (original, no longer recommended) [3]:

```text
q c h p v  k y o j /
r s n t g  w u e i a
x m l d b  z f ' , .
```

Hands Down Gold (Neu-tx; `T` on the non-space thumb) [2]:

```text
j g m p v  ; . / " '
r s n d b  , a e i h
x f l c w  - u o y k
        t  space
```

Hands Down Titanium (Neu-rx; `R` on the non-space thumb) [2]:

```text
j g m p v  # . / " '
c s n t k  , a e i h
x f l d w  - u o y b
        r  space
```

In these thumb variants, `Z` and `Q` are shown as the Shift glyphs of `J` and
`G` (shown as "jz gq") and are meant to be reached by combos [2]. The
listings above show only the unshifted letters.

Decisions and rationale:

- **Vowels `a e i` plus `u o` on the right hand, with an `AU`/`EO` column
  pairing.** The five most frequent vowel bigrams (OU, IO, EA, IE, OA) are all
  inward rolls [2]. The cost is that the `AU`/`EO` pairs cause "around 33%" of
  all Neu-family SFBs. The author rejected swapping them to `AO`/`EU`, because
  `EU` is usually more frequent than `EO`, so the net gain is small, and the
  swap would lose inward rolls [2].
- **`H` on the right pinky (Neu).** The author calls `HE`/`HI` and `THE` the
  "Achilles heel". Their answer is H-digraph combos. `TH`, `SH`, `CH`, `WH`,
  `GH` and `PH` are each typed as a two-key chord, which they say removes about
  80 % of right-pinky `H` use [2].
- **Most frequent consonant bigrams as inward rolls.** `ND`, `SN`, `RS`,
  `SL`, `LD` are inward rolls, and `GL` becomes one through an Adaptive Key
  [2].
- **A letter on the thumb.** This spreads the load over more fingers and cuts
  SFBs [1]. `T` (Gold) keeps the syllable rhythm. `E` (Dash) has the lowest
  total movement but interrupts chunking, and `EE` is a frequent double letter
  that "poses a speed trap for the slow thumbs" [2]. `N` (Silver) is the least
  frequent double letter among the candidates [2]. `R` (Titanium, Rhodium,
  Vibranium) reduces left-pinky use and the inner-column load [1][2].
- **`B` between `M` and `L` in the centre column.** `B` often pairs with both,
  so this is a compromise position. Adaptive Keys (`BD` gives `BL`) remove the
  stretch [2].
- **Adaptive Keys to fix the remaining SFBs and scissors.** `AH` gives `AU`,
  `UH` gives `UA`, `EH` gives `EO`, `GM` gives `GL`, `FM` gives `FL` and `Q.`
  gives `Qu`. The author's reasoning is that the replaced bigram is much rarer
  than the produced one [2].
- **Curling preferred over stretching.** The author argues that flexor muscles
  are stronger than extensors, and accepts more bottom-row use. They offer an
  "Inverted Neu" for those who disagree [2].
- **Punctuation optimized together with letters,** since Élan. The default
  keyboard bindings are ignored where frequency justifies it [2].
- **Undo/Cut/Copy/Paste as combos,** so that Z/X/C/V positions do not
  constrain the layout [3][5].

## Tools, corpus and metrics used to design it

- **Analyzers named by the author** [4]: SteveP99's Colemak-DH analyzer,
  Patrick Gillespie's KLA and SteveP's fork of it, Ian Douglas's KLA fork at
  `kla.keyboard-design.com`, the Den forks, Semi's genkey, ClemenPine's A200,
  Oxey's Layout Playground and Oxeylyzer, and Dario Goetz's Layout Optimizer.
- **Where the published stats come from.** Finger usage and distance come from
  `klanext.keyboard-design.com`. SFBs are "approximated from the Colemak-DH
  Layout Analysis Tool, with default settings" [2]. Because that tool cannot
  handle non-standard Shift pairs or letters on thumbs, the author estimated
  per-finger SFBs from the sum of differences between several runs [2]. Roll
  figures come from Oxey's Layout Playground [2].
- **Corpora** [1][2][4]:
  - Peter Norvig's Google-books analysis inspired by Mayzner;
  - the author's private corpus, "hundreds of pages" from a year of typing;
  - a 1.3 MB corpus of 50 % English, 30 % code and 20 % Japanese, used for
    the Titanium family's KLANext stats;
  - a 60 kB test corpus (40k English, 10k code, 10k "Proglish") and Alice in
    Wonderland chapter 1, both offered as downloads on the statistics page;
  - a 22k-word corpus (half English prose, a quarter academic prose, a quarter
    JavaScript), used for the ANSI tests on `kla.keyboard-design.com`.
- **The author's caveats on analyzers.** They say no analyzer is best. They find
  layouts within about ±3 % effort comparable. They warn that KLAs derived from
  Gillespie's tool inflate the scores of layouts that lack glyphs present in
  the corpus [4].

## Published metrics claims

| Metric                        | Value           | Tool                      | Corpus              | Source |
| ----------------------------- | --------------- | ------------------------- | ------------------- | ------ |
| Neu SFB total                 | 0.949%          | Colemak-DH tool (approx.) | default             | [2]    |
| Neu hand use L/R              | 45.3 / 54.7 %   | KLANext                   | not stated          | [2]    |
| Gold SFB total                | 0.784%          | Colemak-DH tool (approx.) | default             | [2]    |
| Gold hand use L/R             | 43.1 / 56.9 %   | KLANext                   | not stated          | [2]    |
| Silver SFB total              | 0.827%          | Colemak-DH tool (approx.) | default             | [2]    |
| Bronze SFB total              | 0.905%          | Colemak-DH tool (approx.) | default             | [2]    |
| Titanium SFB total            | ~0.725%         | Colemak-DH tool (approx.) | default             | [2]    |
| Titanium, all AU/EO adaptives | 0.482% (theory) | derived                   | n/a                 | [2]    |
| Reference SFB total           | 0.880%          | Colemak-DH tool           | default             | [3]    |
| Reference hand use L/R        | 44.5 / 55.5 %   | KLA (k-d.com)             | not stated          | [3]    |
| Early HD SFB total            | 1.309%          | Colemak-DH tool           | default             | [4]    |
| Neu Rolls                     | 43%             | genkey (final)            | genkey default      | [6]    |
| Neu Alternates                | 43.9%           | genkey (final)            | genkey default      | [6]    |
| Neu Redirects                 | 2.8%            | genkey (final)            | genkey default      | [6]    |
| Neu SFB (punct./none)         | 1.049% / 1.062% | CDH tool                  | default/Norvig      | [6]    |
| Neu SFS                       | 7.741%          | genkey                    | genkey default      | [6]    |
| Neu In-roll ratio             | 3.36            | genkey                    | genkey default      | [6]    |
| Reference Rolls               | 44.1%           | genkey (final)            | genkey default      | [6]    |
| Reference Redirects           | 4.1%            | genkey (final)            | genkey default      | [6]    |
| Ref. SFB (punct./none)        | 0.880% / 0.969% | CDH tool                  | default/Norvig      | [6]    |
| Reference SFS                 | 7.957%          | genkey                    | genkey default      | [6]    |
| Neu same finger               | 1.0%            | typingcat model           | 116,654 chars       | [10]   |
| Neu\* SFB, different key      | 0.66%           | Layouts Wiki              | Monkeyracer English | [12]   |
| Neu\* SFS, different key      | 5.67%           | Layouts Wiki              | Monkeyracer English | [12]   |
| Neu\* Roll (incl. space)      | 47.63%          | Layouts Wiki              | Monkeyracer English | [12]   |
| Neu\* In / Out roll           | 28.10% / 19.53% | Layouts Wiki              | Monkeyracer English | [12]   |
| Neu\* Redirect                | 6.48%           | Layouts Wiki              | Monkeyracer English | [12]   |
| Ref.\* SFB, different key     | 0.75%           | Layouts Wiki              | Monkeyracer English | [13]   |
| Ref.\* SFS, different key     | 6.02%           | Layouts Wiki              | Monkeyracer English | [13]   |
| Ref.\* Roll (incl. space)     | 53.34%          | Layouts Wiki              | Monkeyracer English | [13]   |
| Ref.\* Redirect               | 9.17%           | Layouts Wiki              | Monkeyracer English | [13]   |

In the table, "CDH tool" is the Colemak-DH (Colemak-mods) Layout Analysis
Tool and "KLA (k-d.com)" is `kla.keyboard-design.com`.

Reproducibility notes:

- The rows marked `*` come from the Layouts Wiki, a secondary site that
  computes every layout the same way on the "Monkeyracer English" corpus
  (letters, apostrophe, comma, period). Its trigram figures include space
  [12][13]. Its letter arrangements do **not** match the author's pages. The
  wiki's first Neu variant has `g` on the home row and `b` on the bottom row
  (`r s n t g` / `x c l d b`) [12]. Its Reference is
  `q c h m z k y o j '` / `r s n t g w u e i a ;` / `x b l d p v f , . /`
  [13]. Both differ from the layouts above [2][3], probably because the wiki
  follows a different revision. Check the letters before using these numbers.
- Neu's per-finger SFBs, left pinky to right pinky, are 0.047, 0.120, 0.142,
  0.152 and 0.298, 0.109, 0.037, 0.045 (%) [2]. Like the total, they are the
  author's estimates from the Colemak-DH tool.
- Each SFB figure on the author's pages is printed next to the comparison
  "cf. QWERTY 6.6%, Halmak 2.8%, Dvorak 2.6%, Colemak 1.5%, MTGAP 1.2%" [2].
  The Reference page prints slightly different Colemak and MTGAP numbers
  (1.7 % and 1.3 %) [3]. This suggests the Colemak-DH tool's corpus or version
  changed between measurements.
- The 1.309 % "Hands Down" figure and its per-finger breakdown come from an
  older section of the statistics page. Its layout version is not stated,
  probably an early Reference [4].
- The thumb-letter SFB totals are approximations computed by the author, not
  direct tool output [2]. Treat them as claims, not as fixtures.
- The AKL doc measured Neu and Reference as 30-key layouts with standard Shift
  pairs. These figures can be reproduced in the public Colemak-mods
  analyzer [6].
- The author's JSON layout files and their 60 kB and 1.3 MB corpora are linked
  for download from the statistics and download pages. We did not download
  them [4].

## Known weaknesses and criticisms

- **SFS from the `YU` column.** The AKL layouts doc says Hands Down was
  "designed without accounting for SFSs". `Y` and `U` in the same column make
  `you` a same-finger skipgram. This is very costly on corpora such as
  MonkeyType quotes or Typeracer [6]. Neu's SFS (7.741 %) and Reference's
  (7.957 %) are among the higher values in that doc [6].
- **The author's own list** [2][4]:
  - `HE`/`HI`/`THE` on the right pinky in Neu, solved only with combos;
  - the `AU` SFB on the right index;
  - `ICEY` on Silver;
  - `C`-vowel-`M` trigrams on Reference;
  - scissors on `WI`, `GL`/`LG`, `BL`/`LB` on Rhodium.
- **Full benefit needs a smart keyboard.** Many fixes depend on combos and
  Adaptive Keys. These need programmable firmware (QMK, ZMK) and cannot be
  reproduced in an OS-level layout or measured by analyzers [1][2][4].
- **Non-standard Shift pairs** (for example `'` with `!` and `"` with `?`) do
  not suit standard OS keymaps, and analyzers mis-score them [2].
- **Hand balance.** The right hand carries more than half the load in Neu
  (54.7 %) and in Gold (56.9 %) [2].
- **The numbers are hard to check.** The SFB figures are estimates combined
  from several tools, and the documentation has known inconsistencies, which
  the author admits [2][3][5].

## Relevance to Ergopti

Hands Down tackles several problems Ergopti shares. One is a single home block
that serves English and another language: Japanese for Reiser, French for
Ergopti. Another is reducing pinky load caused by modifiers. A third is using
keyboard logic (combos and Adaptive Keys) to remove the SFBs that remain after
the letter layout is fixed. Hands Down's Adaptive Keys resemble Ergopti's
hotstring-style corrections: a rare typed bigram is rewritten into a frequent
one (`AH` to `AU`). The author's proposed French combos (`IE` for `é`, `EO` for
`è`, `IO` for `ê`, `OA` for `à`, `SN` for `ç`) show one way to reach accented
letters [8]. The project also shows the cost: statistics that leave out these
features, or estimate around them, are hard to reproduce. An Ergopti analyzer
should therefore model its own adaptive behaviour explicitly.

## Sources

1. Alan Reiser, Hands Down (home) —
   https://sites.google.com/alanreiser.com/handsdown/home
   (accessed 2026-12-21)
2. Alan Reiser, Hands Down Neu —
   https://sites.google.com/alanreiser.com/handsdown/home/hands-down-neu
   (accessed 2026-12-21)
3. Alan Reiser, Hands Down Reference —
   https://sites.google.com/alanreiser.com/handsdown/home/hands-down-reference
   (accessed 2026-12-21)
4. Alan Reiser, Statistics —
   https://sites.google.com/alanreiser.com/handsdown/home/statistics
   (accessed 2026-12-21)
5. Alan Reiser, Design Notes —
   https://sites.google.com/alanreiser.com/handsdown/home/design-notes
   (accessed 2026-12-21)
6. ec0vid, Keyboard layouts doc (2nd edition, secondary source) —
   https://docs.google.com/document/d/1_a5Nzbkwyk1o0bvTctZrtgsee9jSP-6I0q3A0_9Mzm0/edit
   (accessed 2026-12-21)
7. moutis/HandsDown (QMK user folder) README —
   https://github.com/moutis/HandsDown (accessed 2026-12-21)
8. Alan Reiser, More Variations (Polyglot) —
   https://sites.google.com/alanreiser.com/handsdown/home/more-variations
   (accessed 2026-12-21)
9. Enthium keyboard layout page (secondary) —
   https://sunaku.github.io/enthium-keyboard-layout.html (accessed 2026-12-21)
10. The Typing Cat, keyboard layouts comparison (secondary source) —
    https://thetypingcat.com/keyboard-layouts (accessed 2026-12-21)
11. "what have you done to your keyboard" (secondary; seen only as a search
    result snippet mentioning "the inverted Hands Down Promethium layout
    (2024)") —
    https://blastedbio.blogspot.com/2025/05/what-have-you-done-to-your-keyboard.html
    (accessed 2026-12-21)
12. Hands Down Neu, Layouts Wiki (secondary) —
    https://layouts.wiki/layouts/english/2022/hands-down-neu/
    (accessed 2026-12-21)
13. Hands Down Reference, Layouts Wiki (secondary) —
    https://layouts.wiki/layouts/english/2010s/hands-down-reference/
    (accessed 2026-12-21)
14. Hands Down Promethium, Layouts Wiki (secondary) —
    https://layouts.wiki/layouts/english/2024/hands-down-promethium/
    (accessed 2026-12-21)

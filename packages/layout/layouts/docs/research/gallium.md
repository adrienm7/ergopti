<!-- packages/layout/layouts/docs/research/gallium.md -->

# Gallium

## Summary

Gallium is an English layout for the 30 main keys. It was made by GalileoBlues,
whom the Layouts Wiki names as Bryson James, and is published at
`GalileoBlues/Gallium` [1][3]. The Layouts Wiki dates it to 2023 [3]. In the
history of their later layout Recurva, the designer says they "completed Gallium" by
January 2023 [5]. There are two official forms. "Gallium Colstag" is the
original, aimed at column-staggered and row-staggered boards. "Gallium Rowstag",
previously "Gallium v2", was made later for ordinary row-staggered keyboards
after user feedback [1]. The README says Gallium is on Monkeytype. It ships
Kanata, Linux XKB and macOS files, and the Windows package is described as out
of date [1]. A 2020 multi-language evaluation that had stopped updating
nonetheless points readers to Gallium as a newer layout worth a look [6].

## Genesis

- Gallium's stated starting point is Nerps, a layout by Smudge. Gallium "takes
  inspiration from nerps and tries to improve on it in comfort and speed" [1].
  The README says the main changes from Nerps are a different vowel block and no
  longer needing to alt-finger `SP`/`PS` [1]. Alt-fingering here means pressing
  a key with a finger other than its strict home-row finger [1].
- It belongs to a wave of layouts heavily inspired by Oxey's Sturdy. The README
  says the finished layout is "extremely similar" to Graphite, whose predecessor
  came out a few weeks before Gallium [1].
- The designer names their layouts after chemical elements. Gallium (Ga, atomic
  number 31) is one of these, and the letter G also hints at how the inner index
  column was optimized [1]. Recurva's README lists other element-named
  experiments from 2023 (Ruthenium, Tungsten, Argon, Sulfur, Cobalt) by the same
  author [5].

## Goals and design principles

From the README [1]:

- Break up repetitive patterns, balance fatigue between the hands, and suit most
  people.
- Lower the share of rolls and bring the alternation-to-roll ratio closer
  together. The main tool is to put `H` as the index-finger letter of the vowel
  hand. The author says this changes many interactions on the vowel hand and
  also brings hand balance much closer.
- Some extra pinky and ring work compared with QWERTY is accepted as a
  "necessary evil". People with chronic pinky or ring-finger problems are
  advised to be careful and pointed to Colemak.

## Key decisions and their rationale

- **`H` on the vowel-hand index.** The aim is to lower rolls, raise alternation
  and improve hand balance (see above) [1].
- **New vowel block compared with Nerps,** and removing the `SP`/`PS`
  alt-fingering that Nerps needed [1].
- **Two stagger variants.** Rowstag was made for typical row-staggered users
  after feedback. The README calls the choice a preference, and either variant
  works on either kind of keyboard [1]. The two variants differ only in where
  `F`, `Y` and `P` go on the right inner and index keys [2].
- **Post-release swaps:** `X` and `Q` were swapped because "QX never occurs and
  XQ occurs rarely". `J` and `Z` were swapped because it slightly lowers SFBs
  and SFS [1].
- **Base layers** (from the designer's Kanata file, current swaps applied) [2]:

  ```text
  Gallium Rowstag            Gallium Colstag
  b l d c v  j f o u ,       b l d c v  j y o u ,
  n r t s g  y h a e i       n r t s g  p h a e i
  x q m w z  k p ' ; .       x q m w z  k f ' ; .
  ```

  The same file also has "angle modded" versions for row-staggered ANSI boards,
  which change the left bottom row (`q m w g x` with `v`/`z` moved), plus
  variants that undo the QX swap [2]. The Layouts Wiki's generated Kanata files
  match the two main variants [4].

- **Consonant hand.** The left home row is `n r t s g` [2]. The README gives no
  reason for this order. Recurva's history shows the same author comparing the
  column groupings `RL`, `HNB`, `RN` and `LHM` by SFB and SFS [5]. On Gallium,
  `R` and `L` share the left ring-finger column [2].

## Tools, corpus and metrics used to design it

- The README names no analyzer and no corpus for Gallium [1].
- The metrics the README discusses are rolls, alternation, hand balance, SFBs,
  SFS and alt-fingering. Its "Weaknesses" section judges performance against
  Monkeytype word lists (10k and 450k) [1].
- From the same author's Recurva README: their statistics use the "Shai corpus"
  unless stated otherwise. They explored compositions in Oxey's Layout Playground,
  an interactive website for swapping keys with live statistics [5]. Treat this
  as the likely toolset rather than a stated fact about Gallium (unverified for
  Gallium).

## Published metrics claims

The designer's README publishes no numbers [1]. The figures below are from the
Layouts Wiki, a secondary source that computes all layouts the same way. They
are for the first variant the page shows (Gallium Rowstag), on the "Monkeyracer
English" corpus, alphabet "letters, apostrophe, comma, and period" [3].

| Metric                               | Value  | Tool         | Corpus              | Source |
| ------------------------------------ | ------ | ------------ | ------------------- | ------ |
| Same-finger bigram (incl. repeats)   | 2.19%  | Layouts Wiki | Monkeyracer English | [3]    |
| Same-finger bigram, different key    | 0.49%  | Layouts Wiki | Monkeyracer English | [3]    |
| Same-finger skipgram (incl. repeats) | 6.32%  | Layouts Wiki | Monkeyracer English | [3]    |
| Same-finger skipgram, different key  | 3.96%  | Layouts Wiki | Monkeyracer English | [3]    |
| Fspeed (Oxeylyzer)                   | 1.42   | Layouts Wiki | Monkeyracer English | [3]    |
| Fspeed (Genkey)                      | 32.01  | Layouts Wiki | Monkeyracer English | [3]    |
| Row change (bigram)                  | 7.47%  | Layouts Wiki | Monkeyracer English | [3]    |
| Lateral stretch (bigram)             | 2.75%  | Layouts Wiki | Monkeyracer English | [3]    |
| Trigram alternation                  | 30.75% | Layouts Wiki | Monkeyracer English | [3]    |
| Trigram roll                         | 55.55% | Layouts Wiki | Monkeyracer English | [3]    |
| Inward roll                          | 22.59% | Layouts Wiki | Monkeyracer English | [3]    |
| Outward roll                         | 32.96% | Layouts Wiki | Monkeyracer English | [3]    |
| Redirect                             | 7.35%  | Layouts Wiki | Monkeyracer English | [3]    |

Whether the Monkeyracer English corpus can be downloaded was not checked
(unverified).

## Known weaknesses and criticisms

- The designer's own caveat: on rare-word lists such as Monkeytype's 450k
  setting, Gallium does "particularly poorly". This is because SFBs such as
  `HY`, `PY`, `PH` and `PF` become more frequent. It does fine at 10k and below.
  The suggested fix is alt-fingering [1].
- More pinky and ring work than Colemak. The README advises people with chronic
  finger problems to be careful [1].
- On the Layouts Wiki numbers, out-rolls (32.96%) are higher than in-rolls
  (22.59%), even though the design aimed to lower rolls overall [3].
- The Windows install was out of date when this was checked [1].

## Relevance to Ergopti

Gallium shows how the AKL community builds a layout mostly by hand around column
groupings, rather than through one global score. It also shows that corpus
choice matters: SFBs on common words can hide SFBs on rarer words. Its explicit
choice to put `H` on the vowel-hand index to change the roll and alternation
balance is a useful example of fixing one key to steer a trigram property. Its
row-stagger and column-stagger variants are a pattern worth copying for a layout
that must work on laptop keyboards and split keyboards.

## Sources

1. GalileoBlues/Gallium README — https://github.com/GalileoBlues/Gallium
   (accessed 2026-12-21)
2. Gallium Kanata configuration —
   https://raw.githubusercontent.com/GalileoBlues/Gallium/main/Kanata/Gallium.cfg
   (accessed 2026-12-21)
3. Gallium, Layouts Wiki (secondary) —
   https://layouts.wiki/layouts/english/2023/gallium/ (accessed 2026-12-21)
4. Layouts Wiki generated Kanata files for Gallium —
   https://layouts.wiki/layouts/gen/kanata/gallium.0.kbd and
   https://layouts.wiki/layouts/gen/kanata/gallium.1.kbd (accessed 2026-12-21)
5. GalileoBlues/Recurva README — https://github.com/GalileoBlues/Recurva
   (accessed 2026-12-21)
6. bclnr/kb-layout-evaluation README —
   https://github.com/bclnr/kb-layout-evaluation (accessed 2026-12-21)

<!-- packages/layout/layouts/docs/research/colemak-dh.md -->

# Colemak Mod-DH

## Summary

Colemak Mod-DH, now usually called Colemak-DH, is a modification of Colemak
for English. Forum user SteveP (stevep99), named Steven Pugh by the
Deskthority wiki [10], proposed it on the Colemak forum on 5 November 2014.
The project site dates its launch to October 2014 [1][8]. It moves D and H out
of Colemak's centre columns to positions the index fingers reach by curling
down. No key changes finger compared with Colemak [1][9]. On row-staggered
boards it is used together with the Angle mod. DreymaR's Big Bag calls the
combination ("CurlAngle") the Colemak-DH standard for row-staggered keyboards
[9]. The variant with M in the middle row (formerly "DHm") has been the
recommended version on all keyboard types since October 2020 [1][9]. It ships
in xkeyboard-config (at least 2.34) as `colemak_dh`, and the repository also
has Windows, macOS, kbd, Kanata and KMonad files [5].

## Genesis

- **The problem.** Colemak puts D and H, the 8th and 10th most common
  English letters, in the centre columns, which need lateral hand motion.
  The project names the H-E bigram as the usual complaint [1]. OJ Bucao made
  the same criticism in 2010 when they designed Workman [12]. Wikipedia
  presents Mod-DH as the community's answer to this critique [11].
- **First proposal (5 November 2014).** SteveP opened "Mod-DH for Colemak".
  They said the index-finger keys were the most irritating positions in
  Colemak and that D "feels especially good" in its new place. They named the
  mod after the two main keys moved [8].
- **Early debate.** Forum user bph argued that reaching down is harder than
  stretching up. DreymaR ranked key positions and questioned moving B and
  other extra keys. SteveP defended the bottom-row D with a key-effort
  scoring tool that favoured their mod [8].
- **Revisions [1][9]:**
  - October 2014: the original mapping, with M in the middle row. It was
    later called DHm.
  - May 2017: a minor revision after user feedback swapped M and K for
    standard staggered boards. This put K in the middle row (DHk). DreymaR
    says most typists found DHk slightly better on row-staggered boards but
    much worse on matrix boards [9].
  - October 2020: the M/K swap was reverted. DHm is now recommended on all
    keyboard types and is simply called Colemak-DH [1][9].
- **DreymaR's own variant.** DreymaR earlier had "DvH" (DbgHk), which kept
  the ZXCV keys together [9]. The repository still lists a "Colemak-DpgH"
  ANSI variant that leaves ZXCVB unchanged. Its stated drawback is that it
  leaves B in a poor position [4].

## Goals and design principles

- Halve the use of the centre columns without moving any key to another
  finger. This keeps Colemak's low same-finger rate [1].
- Use the fact that the index finger curls down more easily than it
  stretches sideways or up. The project's effort model places the index home
  about 0.32u below the F/J centre, so C and M rank as the best non-home
  keys [3].
- Penalise lateral hand movement more than finger curl. The model's lateral
  multiplier is 2.0, against finger factors of 1.0 to 1.6 [3].
- Make the HE and THE bigrams comfortable [1][9].
- Keep a symmetrical, straight-wrist posture on standard staggered boards,
  hence the Angle mod [1][9].

## Key decisions and their rationale

Base layer on a matrix (ortholinear) board, from the project's Kanata file
[7]:

```text
Q W F P B   J L U Y ;
A R S T G   M N E I O
Z X C D V   K H , . /
```

On an ANSI row-staggered board with the Angle mod, the physical bottom-row
keys from QWERTY Z to M produce `X C D V Z K H`. Z moves to QWERTY B's key
because ANSI has no extra key next to left Shift [4][6]. The DHk layer of the
same file swaps M and K (K on the home row, M on the bottom) [6].

- **D to the bottom-row index position (QWERTY V's key, or C with Angle).**
  D is frequent, and the index curls down easily, so it takes the bottom
  inner position [1][8]. The rejected alternative is to keep D in QWERTY G's
  centre column (Colemak).
- **H to QWERTY M's position (bottom row, right index).** HE becomes a short
  curl and a home-row press instead of a lateral wrist shift [1].
- **G back to its QWERTY home-row key, B to the top row (QWERTY T).** These
  rarer letters take the centre-column slots freed by D and H [1].
- **M to the right centre home key (QWERTY H).** M is rarer than H [1].
  SteveP reportedly considered the K-in-the-middle placement first but
  chose fewer swaps. I saw this only in a search-result snippet of the forum
  thread, so it is unverified.
- **The Angle mod.** It shifts the left bottom row one key left (ZXCVB
  becomes XCVBZ on ANSI) while keeping the usual finger assignment. This
  keeps the left wrist straight and avoids ulnar deviation [9]. Mod-DH puts
  D on the newly comfortable key that the standard Angle mod would give to
  V. It applies the shift only to Z, X and C [1]. DreymaR says Shai gave the
  Angle mod their blessing [9].
- **ANSI variants.** Z goes to the centre (Angle(Z)), or the "Fat-Z" option
  leaves Z on left Shift and remaps left Alt to Shift [4][9]. "Wide" variants
  move the right hand one key outward for more separation [4][9].

## Tools, corpus and metrics used to design it

- **Typing Effort Model.** This is the author's own model on Atreus-style
  geometry. It uses a Fitts-like log distance F = log2(1 + P_d·D) to the
  nearest point of a 0.3u activation box. Finger factors are index 1.0,
  middle 1.1, ring 1.3 and pinky 1.6, the lateral multiplier P_x is 2.0, and
  a 10° approach angle is used. Each key's finger is chosen automatically to
  minimise effort [3]. The P_d value and the numeric grids are not published
  as text. The grids appear only as images [3].
- **Keyboard Layout Analysis Tool.** This is the project's web analyzer
  (analyze.html). It adds bigram penalties: same finger 2.5, 3.0 or 4.0;
  pinky-ring 0.5, 1.0 or 1.5; ring-middle 0.1, 0.2 or 0.3. The three values
  are for same row, adjacent rows and top-to-bottom [2].
- **Corpus.** The page says "a variety of books from Project Guttenberg" and
  calls it the same corpus that carpalx uses. It gives no exact file list
  [2].

## Published metrics claims

| Metric                                         | Value                  | Tool                 | Corpus          | Source |
| ---------------------------------------------- | ---------------------- | -------------------- | --------------- | ------ |
| Centre-column usage, Colemak (L / R / total)   | 7.76% / 7.02% / 14.78% | not stated           | not stated      | [1]    |
| Centre-column usage, Mod-DH (L / R / total)    | 4.49% / 3.31% / 7.80%  | not stated           | not stated      | [1]    |
| Base effort per key, matrix / ergonomic        | 1.661 / 1.670          | Mod-DH analysis tool | Gutenberg books | [2]    |
| Same-finger bigrams                            | 1.67%                  | Mod-DH analysis tool | Gutenberg books | [2]    |
| Bigram penalties                               | 0.065                  | Mod-DH analysis tool | Gutenberg books | [2]    |
| Overall score, matrix / ergonomic              | 1.726 / 1.735          | Mod-DH analysis tool | Gutenberg books | [2]    |
| Colemak overall score, ergonomic / traditional | 1.802 / 1.836          | Mod-DH analysis tool | Gutenberg books | [2]    |
| QWERTY overall score (traditional)             | 2.400                  | Mod-DH analysis tool | Gutenberg books | [2]    |
| Workman / Dvorak overall score                 | 1.817 / 1.923          | Mod-DH analysis tool | Gutenberg books | [2]    |

The comparison table also lists Soul 1.767, MTGAP 1.787, Halmak 1.884,
Asset 1.911, Norman 1.926, qgmlwb 1.936, Qwpr 1.987 and Minimak-8key 2.005
[2]. These numbers can only be reproduced with the project's own tool and
corpus, and the corpus file list is not published. The author warns that the
effort values and penalties are their estimates and that the scoring favours
the positions Mod-DH optimises [2]. A forum user (ghaz) reported "nearly
identical" Keyboard Analyser scores for Mod-DH and Colemak in 2014 [8].

## Known weaknesses and criticisms

- **Circular evaluation.** The model that justifies the mod was written by
  its author, who acknowledges the bias [2].
- **Reaching down versus up.** bph disputed the claim that curling down is
  easier, then partly came round to it [8]. In Bucao's account, the
  preference depends on the finger. They say longer fingers reach and shorter
  ones fold [12].
- **Instability of the standard.** The DHm, then DHk, then DHm history meant
  that users trained on the 2017–2020 recommendation had to choose between
  variants [1][9].
- **Shortcuts on ANSI.** The Angle mod and the D move break QWERTY ZXCV
  positions. The repository offers "Colemak-DpgH" for users who want ZXCVB
  intact, at the cost of a poor B [4].
- **Bike-shedding.** DreymaR called the early debate something of a
  bike-shed discussion, since the differences between variants are small
  [8].
- **Phones.** The repository says Colemak-DH may not be optimal on phone
  software keyboards [5].

## Relevance to Ergopti

Mod-DH shows how a well-chosen effort model changes which keys count as
"good". In its model, the index finger's bottom-row inner key ranks above
the top row and well above the centre column. This affects where a
French/English layout should put frequent consonants. Separating the
physical geometry (staggered, Angle-modded or matrix) from the letter
assignment is also good practice for Ergopti's analyzer: the same layout
scores differently on each. The 7.80% against 14.78% centre-column figure is
a useful target metric, but it should be recomputed on a pinned corpus before
being used as a reference value.

## Sources

1. Colemak Mod-DH project home page —
   https://colemakmods.github.io/mod-dh/ (accessed 2026-12-21)
2. Colemak Mod-DH, "Comparison of layouts" —
   https://colemakmods.github.io/mod-dh/compare.html (accessed 2026-12-21)
3. Colemak Mod-DH, "Typing Effort Model" —
   https://colemakmods.github.io/mod-dh/model.html (accessed 2026-12-21)
4. Colemak Mod-DH, "Keyboards" —
   https://colemakmods.github.io/mod-dh/keyboards.html
   (accessed 2026-12-21)
5. ColemakMods/mod-dh GitHub repository README —
   https://github.com/ColemakMods/mod-dh (accessed 2026-12-21)
6. Kanata configuration, ANSI —
   https://raw.githubusercontent.com/ColemakMods/mod-dh/master/kanata/colemak-dh-ansi.kbd
   (accessed 2026-12-21)
7. Kanata configuration, matrix —
   https://raw.githubusercontent.com/ColemakMods/mod-dh/master/kanata/colemak-dh-matrix.kbd
   (accessed 2026-12-21)
8. Colemak forum, "Mod-DH for Colemak" thread, page 1 (from
   5 November 2014) — https://forum.colemak.com/post/15897
   (accessed 2026-12-21)
9. DreymaR's Big Bag of Keyboard Tricks, "Ergo mods" —
   https://dreymar.colemak.org/ergo-mods.html (accessed 2026-12-21)
10. Alternative keyboard layouts (Deskthority wiki, secondary) —
    https://deskthority.net/wiki/Alternative_keyboard_layouts
    (accessed 2026-12-21)
11. Colemak (Wikipedia, secondary) — https://en.wikipedia.org/wiki/Colemak
    (accessed 2026-12-21)
12. OJ Bucao, "A different philosophy in designing keyboard layouts",
    6 September 2010 —
    https://viralintrospection.wordpress.com/2010/09/06/a-different-philosophy-in-designing-keyboard-layouts/
    (accessed 2026-12-21)

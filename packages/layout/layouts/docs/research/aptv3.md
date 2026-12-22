<!-- packages/layout/layouts/docs/research/aptv3.md -->

# APT (APTv3)

## Summary

APT is an English 30-key layout published by Apsu in the GitHub repository
`Apsu/APT` [1]. The README is titled "APTv3 Layout" and describes "an alternate
keyboard layout initially based on" MTGAP and CTGAP [1]. The visible commit
history runs from 27 June 2021 to 13 January 2022. "v3 update" is dated 9
October 2021 and "Update to V3" 16 December 2021. A rowstag and angle-mod
section was added on 20 December 2021 [2]. The Layouts Wiki lists versions v1 to
v5, all dated 2021 [4]. What "APT" stands for could not be verified. The
repository, the commit messages and the pages consulted never expand it. The
reading "A Placeholder Title" appears in none of the sources fetched
(unverified). A search-result excerpt from a third-party site says Apsu (Eve)
later made Aptmak in 2022, which evolved from APT and borrows Colemak features
for split ortholinear boards (page not fetched; unverified) [7]. The status is
archival: no releases, and no commits after January 2022 were visible [2].

## Genesis

- **MTGAP.** The README cites Michael Dickens's Keyboard Layout Project as the
  first base [1][6]. MTGAP's 30-key result has the vowels on one hand and strong
  inward rolls [6].
- **CTGAP 2.0.** CTGAP describes their 2.0 as the experimental layout that "APT"
  refers to. Its goal was to reduce MTGAP's pinky-ring "NFBs" while keeping
  MTGAP's low DSFB rate and distance. Its punctuation came from Alan Reiser's
  Hands Down reference [3]. CTGAP 2.0:

  ```text
  w c l d k  j y o u /
  r s t h m  p n e i a
  q v g f b  z x ' , .
  ```

  [3]

- **Divergence.** CTGAP later wrote that an improved 2.0 "once existed in the
  form of Apsu's APT", but that APT had since "morphed into something that no
  longer remotely resembles" their layouts [3]. The CTGAP repository was deleted
  in mid-June 2021 and restored later. APT's history has commits titled "Remove
  old refs, add CTGAP note" (4 July 2021) and "CTGAP repo is back" (25 October 2021) [2][3].
- **Iteration.** Commits in 2021 show a long run of single swaps: `k`-`q`,
  `q`-`w`, `b`-`g`, `c`-`g`, "Rotate punctuation out of center", and a split
  into "symmetric vs traditional" forms [2]. Layouts Wiki's APT v1 has the same
  right-hand vowel block as CTGAP 2.0 and puts `'` and `/` in the left centre
  column [4].

## Goals and design principles

The README gives no list of goals. Its sections show its priorities [1]:

- Keep the MTGAP/CTGAP structure: consonants on the left with `r s t h` on the
  home row, and vowels `e a i` on the right home row.
- Make the layout usable on ordinary row-staggered keyboards through an Angle
  Mod.
- Judge the result on rolls (inward over outward), alternation, redirects,
  same-finger bigrams and skipgrams, lateral stretch and index balance. The
  README reports these from semilin's genkey [1].

## Key decisions and their rationale

- **APTv3 base layer** (README) [1]:

  ```text
  w g d f b  q l u o y
  r s t h k  j n e a i ;
  x c m p v  z , . ' /
  ```

- **Angle Mod for row-stagger.** On row-staggered keyboards, the left bottom
  keys are hard to press with the fingers used for the keys above them. The mod
  rotates the first five letters of the bottom row one place to the left, and
  the leftmost letter wraps to the fifth place (QWERTY `b`). Fingers change with
  the keys, so same-finger and column relations are kept [1]:

  ```text
  w g d f b q l u o y
   r s t h k j n e a i ;
    c m p v x z , . ' /
  ```

  `c` is typed with the ring finger, `m` with the middle finger, and `p`, `v`,
  `x` with the index finger [1]. The README credits Colemak users with
  popularizing the idea [1].

- **Punctuation out of the centre.** A July 2021 commit moved punctuation out of
  the centre columns. In v3, `,` `.` `'` `/` sit on the right bottom row [1][2].
- **Version history** (Layouts Wiki transcriptions; secondary) [4]:

  ```text
  APT v1                 APT v4                 APT v5
  w c d l '  / y o u q   w g d l v  j y o u '   w c d l k  j y o u /
  r s t h m  p n e i a   r s t h k  p n e i a   r s t h v  p n e i a
  v b g k ,  . f j x z   x c b m q  z f , . /   q b g m x  z f ' , .
  ```

  The Layouts Wiki's v2 entry is identical to its v5 entry, which looks like a
  data error on that site. It also flags keys "absent from the original source"
  [4]. Only v3 could be checked against the designer's README [1].

## Tools, corpus and metrics used to design it

- **Genkey** (semilin). The README shows a heatmap and statistics computed on
  the top 500 trigrams [1].
- **a200** (ClemenPine's "200 analyzer"). The README shows a heatmap and
  statistics on the "MonkeyType quotes corpus". The a200 numbers are only in an
  image, which was not read [1]. A January 2022 commit updated the a200 stats
  [2].
- **KLA** (Keyboard Layout Analyzer) results were in the repository in July 2021
  and removed in December 2021 [2].

## Published metrics claims

From the README's genkey block for APTv3 ("top 500 trigrams"; the corpus is the
genkey default of the time, not named in the README) [1]:

| Metric                        | Value           | Tool         | Corpus                          | Source |
| ----------------------------- | --------------- | ------------ | ------------------------------- | ------ |
| Rolls, left                   | 20.61%          | genkey       | not named                       | [1]    |
| Rolls, right                  | 29.81%          | genkey       | not named                       | [1]    |
| Inward rolls                  | ~38.99%         | genkey       | not named                       | [1]    |
| Outward rolls                 | ~11.43%         | genkey       | not named                       | [1]    |
| Total rolls                   | ~50.42%         | genkey       | not named                       | [1]    |
| Alternates                    | ~34.07%         | genkey       | not named                       | [1]    |
| Onehands                      | ~3.53%          | genkey       | not named                       | [1]    |
| Redirects                     | ~5.69%          | genkey       | not named                       | [1]    |
| SFBs                          | 0.949%          | genkey       | not named                       | [1]    |
| DSFBs                         | 6.043%          | genkey       | not named                       | [1]    |
| LSBs                          | 0.40%           | genkey       | not named                       | [1]    |
| Index usage L / R             | 12.2% / 12.3%   | genkey       | not named                       | [1]    |
| Highest weighted finger speed | 1.62 (RM)       | genkey       | not named                       | [1]    |
| APT English                   | 64.81           | bclnr script | Practical Cryptography + Norvig | [5]    |
| APT French                    | 70.29           | bclnr script | Practical Cryptography          | [5]    |
| APT v5 SFB, different key     | 0.64%           | Layouts Wiki | Monkeyracer English             | [4]    |
| APT v5 SFS, different key     | 5.53%           | Layouts Wiki | Monkeyracer English             | [4]    |
| APT v5 inward / outward roll  | 30.63% / 16.94% | Layouts Wiki | Monkeyracer English             | [4]    |

Notes:

- The README also gives weighted and unweighted finger speed per finger: `[1.15
1.59 1.52 1.20 1.58 1.62 1.57 0.90 0.00 0.00]` and `[1.73 5.74 7.30 6.58 8.70
7.76 5.65 1.36 0.00 0.00]` [1].
- bclnr links "APT" to the repository without a version. Its numbers are
  relative to QWERTY = 100, lower is better [5].
- The Layouts Wiki numbers are for the first variant shown, v5 [4].

## Known weaknesses and criticisms

- The main published criticism is CTGAP's: APT drifted away from the layouts it
  came from, into something CTGAP "would personally" not use [3].
- CTGAP's notes on the shared ancestor (2.0) point to index imbalance. The right
  index was used much less than the left, by 3.8 points. APTv3's genkey output
  shows balanced index use, 12.2% and 12.3% [1][3].
- The README's genkey figures put APTv3 at 0.949% SFB and 6.043% DSFB [1]. Later
  AKL layouts published SFB figures under 0.8% (see the Recurva and Semimak
  notes in this folder), so APT is no longer near the low-SFB frontier. This is
  a comparison across different corpora (unverified).
- The name is never explained, there are no releases, and the version numbering
  in the repository and on the Layouts Wiki do not line up [2][4].

## Relevance to Ergopti

APT shows how a layout is refined in public through small swaps logged in Git,
each one justified by analyzer output. It also shows that a mod can keep
same-finger relations while fixing row-stagger ergonomics. For a design meant
for laptops and split boards, the Angle Mod is the relevant lesson: move the
fingers with the keys rather than moving the letters. Shipping analyzer output
next to the layout also makes the claims checkable later.

## Sources

1. Apsu/APT README (APTv3) — https://github.com/Apsu/APT (accessed 2026-12-21)
2. Apsu/APT commit history — https://github.com/Apsu/APT/commits/main (accessed
   2026-12-21)
3. CTGAP keyboard layouts README —
   https://github.com/CTGAP/ctgap-keyboard-layout (accessed 2026-12-21)
4. APT, Layouts Wiki (secondary) —
   https://layouts.wiki/layouts/english/2021/apt/ (accessed 2026-12-21)
5. bclnr/kb-layout-evaluation README —
   https://github.com/bclnr/kb-layout-evaluation (accessed 2026-12-21)
6. The Keyboard Layout Project (Michael Dickens) —
   https://mathematicalmulticore.wordpress.com/the-keyboard-layout-project/
   (accessed 2026-12-21)
7. Aptmak page, "Ergonomic Harmony in the Bilingual Realm" (seen in search
   results only) — https://sites.google.com/view/keyboards/layout/aptmak-blue
   (accessed 2026-12-21)

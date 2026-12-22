<!-- packages/layout/layouts/docs/research/beakl.md -->

# BEAKL

## Summary

BEAKL stands for "Balanced Effortless Advanced Keyboard Layout". It is a series
of English layouts and a design theory begun in 2016 by Xay Voong [1]. The
Deskthority wiki credits Voong with the theory. It credits Ian Douglas, a
keyboard enthusiast who joined Voong's forum, with the long discussions that
pushed it forward [1][2]. The two are often confused. BEAKL is Voong's layout
line, and Douglas worked on the analyzer side (their fork of Keyboard Layout
Analyzer, their corpus) and on their own Ergolinear concept [2][10][11]. The layouts
target programmable or split keyboards with thumb modifiers and extra layers for
numbers and symbols [1]. Versions run from the hand-made "Balanced" and
"Amuseum" through BEAKL 4, 9, 10, 15, 19, 27 and 36 to 43 and the "T-" series
[1][5]. Different sources name different versions as recommended: BEAKL 15
(Deskthority, 2020), BEAKL 27 (The Typing Cat), and 43 plus T-t 04, T-s 01 and
T-r 01 (Layouts Wiki, citing the official site) [1][5][12]. The official site,
ieants.cc, returned HTTP 503 during this research, so the current recommendation
could not be checked at the source [14].

## Genesis

- Voong had typed Dvorak for about 15 years. They knew its flaws and had tried to
  make layouts by hand, without being satisfied [1].
- Three things came together in 2016, according to the wiki's history. First, a
  speed-typing site showed the speed of each finger, and the pinky, even on its
  home key, was slow. Second, Voong found AdNW/Opt, an optimizer that could quickly
  turn their ideas into layouts. Third, Ian Douglas joined Voong's forum, and their
  constant exchange of ideas moved BEAKL forward [1].
- Douglas's side: in 2016 they worked with Voong on the best English layout. Voong
  used AdNW's "opt", and both checked results in Patrick Gillespie's Keyboard
  Layout Analyzer (KLA) [2]. They found that KLA scores improved with an AltGr
  layer, ortholinear geometry, no wide keys, one thumb Shift in place of two
  pinky Shifts, and less pinky load and distance [2].
- Before the optimized series, Voong made "Balanced V" by hand, with all vowels
  on one hand Dvorak-style. Voong also made "Amuseum", which splits the vowels
  between the hands and reduces pinky use [1].
- The first Opt result, "BEAKL Opted1", fixed a vowel cluster that kept
  reappearing in later runs. It put Q and X outside the 30-key block to make
  room for common punctuation [1]. "Opted4" moved punctuation and digits to an
  AltGr layer, an idea the wiki credits to Arensito [1].
- BEAKL fed later community layouts. CTGAP 3.0 started from Ian Douglas's X1
  layout and a "BEAKL mod Ian", and then took the vowel hand of BEAKL 4 [13].

## Goals and design principles

From the BEAKL theory section on Deskthority [1]:

- Balance work between the hands and fingers according to each finger's strength
  and agility, and each key's potential for rolls and speed.
- "Effortless": good alternation and roll rhythm, and good scores on every
  metric (distance, finger use, same-finger, same-hand).
- Reject the classic home row. Avoid the home pinky and the inner index column.
  The wiki calls the home pinky "extremely slow, weak, and uncomfortable".
- Use a 9-key "home block": ring, middle and index fingers on the top, home and
  bottom rows. The common letters go there.
- Each pinky column and each inner index column should get at most 5% of key
  presses. Both pinkies together get at most 10%, and both inner index columns
  together at most 10%.
- The bottom ring and index keys are "extremely fast" and should not be avoided.
  They can be twice as fast as the home pinky or more.
- Vertical finger movement beats lateral movement.
- Use the thumbs for common characters and modifiers. Put numbers and symbols on
  thumb-accessed layers, including a numpad layer.

## Key decisions and their rationale

- **Effort grid that punishes the pinky, even at home.** The aim is to push
  common letters to the stronger fingers [1]. The Deskthority file history keeps
  three versions of the grid, author `den@shenafu.com`, source the shenafu forum
  topic 89 [3]. Transcribed from the images (left hand, pinky to inner index;
  the right hand mirrors it):

  ```text
  Mar 2016 (first upload)   Oct 2016                 Oct 2017 (current)
  0.9 0.1 0.1 0.1 0.3       9   1   1   1   5        12  1   1   1   5
  0.5 0   0   0   0.2       5   0.5 0.5 0.5 2        5   0.5 0.5 0.5 1.5
  0.7 0.2 0.4 0.2 0.5       9   2   3   1   5        7   2   5   1.5 7
  ```

  Over time the grid widened the gap between the home block and the pinky and
  inner columns. The bottom middle key rose from 0.4 to 5, as costly as the home
  pinky in the current grid. The bottom index key stayed cheap (0.2, 1, 1.5)
  [3].

- **Vowels in one hand's home block, H with them.** From BEAKL 7 onward, H and
  the vowels stay in the home block on the home and top rows, and left-pinky
  effort is at its lowest [1]. BEAKL 9 put I back on the left home ring key and
  moved H to the top row. BEAKL 10 moved R to the right home middle key "for
  great rolls" [1].
- **BEAKL 15 joins two halves.** The Typing Cat says it combines the consonant
  half of BEAKL 9 with the vowel half of BEAKL 10. This is a secondary source
  [12]. Its main layer, from the Deskthority image (2020) and the Layouts Wiki
  string [4][5]:

  ```text
  q h o u x  g c r f z
  y i e a .  d s t n b
  j " , k '  w m l p v
  ```

  The Layouts Wiki gives `"` as the left bottom ring key. The Deskthority image
  labels that key with `?` and `/`. The right half and the other letters agree
  in both [4][5].

- **BEAKL 27** (Layouts Wiki transcription) [5]:

  ```text
  q y o u x  g c m n z
  h i e a .  d s t r p
  j " , k '  w f l b v
  ```

- **BEAKL 19bis** is not an official name. bclnr, who coined it, used "bis" to
  mean a variant of BEAKL 19. The only source is a Reddit comment, and the
  author is unknown [7]. Transcribed in that issue (the `è` and `é` keys are
  bclnr's own fillers for French):

  ```text
  q y o u z  w d n c k
  h i e a ,  g t r s p
  j ' é . x  v m l f b
  ```

  [7]

- **Punctuation and numbers on layers.** Symbols sit on the same keys as
  letters, on an AltGr layer, so fingers stay in the home area. A numpad layer
  uses Num-Lock [1]. BEAKL 15's numpad layer is given on the wiki as a text
  block [1].
- **Odd/even digits split** (BEAKL Opted3) and digit order built around 0 and 1
  [1].
- **P_RN** puts three letters on thumb keys. The wiki says this improves every
  score, but few keyboards allow it [1].

## Tools, corpus and metrics used to design it

- **Generator:** the optimizer the wiki calls "AdNW/Opt". The wiki says all the
  recommended layouts came from it, while the pre-BEAKL layouts were made by
  hand [1]. Its settings for each run are not published on the pages reached
  (unverified) [1].
- **Analyzer:** Patrick Gillespie's KLA, and later Den's "revised scoring" fork.
  That fork adds vertical distance and an effort measure where lower is better
  [2]. Ian Douglas mirrors Den's KLATest at klatest.keyboard-design.com and runs
  KLAnext, their own KLA fork [7][10]. Douglas's site reports KLAnext scores as
  percentages of the best layout [8].
- **Corpus:** in the Ergolinear comparisons, chapter one of "Alice in
  Wonderland" in KLA [2]. Later, Ian Douglas published a paper (Zenodo, 29 March
  2021, CC BY 4.0) on building an English and code corpus and synthetic texts
  from bigram chains. The record holds data and code but not the source texts,
  which were left out for copyright reasons [11].
- **Metrics the theory names:** distance, finger usage favouring strong fingers,
  same-finger and same-hand rates, alternation, and the per-column limits above
  [1].

## Published metrics claims

| Metric                       | Value  | Tool         | Corpus                          | Source |
| ---------------------------- | ------ | ------------ | ------------------------------- | ------ |
| BEAKL 15 English             | 67.43  | bclnr script | Practical Cryptography + Norvig | [6]    |
| BEAKL 15 French              | 71.86  | bclnr script | Practical Cryptography          | [6]    |
| BEAKL 15 German              | 69.37  | bclnr script | Practical Cryptography          | [6]    |
| BEAKL 19 English             | 65.98  | bclnr script | Practical Cryptography + Norvig | [6]    |
| BEAKL 19bis English          | 64.51  | bclnr script | Practical Cryptography + Norvig | [6]    |
| BEAKL 19bis French           | 66.87  | bclnr script | Practical Cryptography          | [6]    |
| BEAKL 19 Overall             | 83.46  | KLAnext      | "the English corpus" (unnamed)  | [8]    |
| BEAKL 19 English             | 79.86  | KLAnext      | unnamed                         | [8]    |
| BEAKL 19 Code                | 63.25  | KLAnext      | unnamed                         | [8]    |
| BEAKL 15 travel / 1000 words | 87.4 m | not named    | 23,331 English words            | [12]   |
| BEAKL 15 same-finger pairs   | 3.4%   | not named    | 23,331 English words            | [12]   |
| BEAKL 15 hand alternation    | 68%    | not named    | 23,331 English words            | [12]   |
| BEAKL 43 SFB (diff. key)     | 2.49%  | Layouts Wiki | Monkeyracer English             | [5]    |
| BEAKL 43 alternation         | 41.39% | Layouts Wiki | Monkeyracer English             | [5]    |
| BEAKL 43 out-roll            | 12.57% | Layouts Wiki | Monkeyracer English             | [5]    |
| BEAKL 43 pinky trigram share | 0.36%  | Layouts Wiki | Monkeyracer English             | [5]    |

Notes:

- bclnr's scores are relative to QWERTY = 100, lower is better. The frequency
  tables and the script are in the repository, so they can be reproduced [6].
- KLAnext percentages are relative to the best layout for each metric. The BEAKL
  15 page on that site says "This layout has not been analysed" [8][9].
- The Typing Cat is a secondary commercial site that names no tool [12].
- The Layouts Wiki numbers are for the first variant it shows, BEAKL 43 [5].
- No primary BEAKL claim with an exact number was reachable. The wiki only says
  that Opt layouts got "top-notch efficiency scores" [1].

## Known weaknesses and criticisms

- **Same-finger use is not a priority.** The Layouts Wiki says BEAKL is unusual
  among modern layouts for deprioritizing same-finger optimization. Its BEAKL 43
  figure (2.49% different-key SFB) is several times that of Gallium or Semimak
  on the same page [5].
- **Effort grids are subjective.** In 2021, Colemak Mod-DH's author stevep99
  wrote that they had already criticized the "carpalx, workman and beakl" effort
  models, and offered their own grid in their place [15].
- **Unstable recommendation and unreachable sources.** Sources disagree on the
  current version, and the official site and forum are often down. The forum
  needs an account [1][7][12][14].
- **Needs layers and thumb keys.** The scoring benefits come partly from thumb
  Shift and AltGr layers, which a plain row-staggered board lacks [1][2][12].

## Relevance to Ergopti

BEAKL is the clearest example of an effort grid that moves load off the pinky,
even on the home row, and onto a 9-key home block. It also treats the bottom
index and ring keys as cheap. Its grid history (three revisions) shows how
sensitive a layout is to a few cost numbers, which argues for keeping the cost
model versioned and testable. Its punctuation-on-AltGr layer and odd/even digit
split are relevant to a French design that needs many accented characters and
symbols. The weak point to avoid is the high same-finger rate that came from
putting little weight on same-finger bigrams.

## Sources

1. BEAKL, Deskthority wiki (wikitext) — https://deskthority.net/wiki/BEAKL
   (accessed 2026-12-21)
2. Ergolinear, Deskthority wiki — https://deskthority.net/wiki/Ergolinear
   (accessed 2026-12-21)
3. File:Keyboard_effort_grid.png and its history, Deskthority —
   https://deskthority.net/wiki/File:Keyboard_effort_grid.png (accessed
   2026-12-21)
4. File:Kb-beakl-15-ergodox.png, Deskthority —
   https://deskthority.net/wiki/File:Kb-beakl-15-ergodox.png (accessed
   2026-12-21)
5. BEAKL, Layouts Wiki (secondary) —
   https://layouts.wiki/layouts/english/2010s/beakl/ (accessed 2026-12-21)
6. bclnr/kb-layout-evaluation README —
   https://github.com/bclnr/kb-layout-evaluation (accessed 2026-12-21)
7. BEAKL 19bis, issue #4, bclnr/kb-layout-evaluation —
   https://github.com/bclnr/kb-layout-evaluation/issues/4 (accessed 2026-12-21)
8. Keyboard-Design.com, beakl-19.en.matrix —
   https://www.keyboard-design.com/letterlayout.html?layout=beakl-19.en.matrix
   (accessed 2026-12-21)
9. Keyboard-Design.com, beakl-15.en.matrix —
   https://www.keyboard-design.com/letterlayout.html?layout=beakl-15.en.matrix
   (accessed 2026-12-21)
10. Keyboard-Design.com home (KLAnext, KLATest mirror) —
    https://www.keyboard-design.com/ (accessed 2026-12-21)
11. Ian Douglas, "Keyboard Layout Analysis: Creating the Corpus, Bigram Chains,
    and Shakespeare's Monkeys", Zenodo — https://zenodo.org/record/4644104
    (accessed 2026-12-21)
12. BEAKL, The Typing Cat (secondary) —
    https://thetypingcat.com/keyboard-layouts/beakl (accessed 2026-12-21)
13. CTGAP keyboard layouts README (BEAKL mod Ian, BEAKL 4 vowels) —
    https://github.com/CTGAP/ctgap-keyboard-layout (accessed 2026-12-21)
14. BEAKL official site (HTTP 503 and self-signed TLS during this research) —
    http://ieants.cc/beakl/ (accessed 2026-12-21)
15. Colemak forum, Keyboard Effort Grids thread, post by stevep99 —
    https://forum.colemak.com/post/23833/ (accessed 2026-12-21)

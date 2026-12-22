<!-- packages/layout/layouts/docs/research/halmak.md -->

# Halmak

## Summary

Halmak is an English layout for standard keyboards, generated in 2016 by a
genetic (evolutionary) algorithm in the author's `keyboard-genetics`
project [1][2]. The author is **Nikolay Nemshilov** (GitHub `MadRabbit`, now
`kaievns`), as stated in the copyright lines of both repositories and the
package metadata [1][2][5]. The brief for this survey named a "Nikolay
Mamaev"; no source we read uses that name. The process was documented on the
author's blog, _Nikolay Rocks_. That blog is no longer reachable, and the
archived copy could not be fetched from this environment [1]. The current
version is Halmak 2.2, which `keyboard-genetics` compares with three earlier
Halmak versions [6]. The README promotes the layout as "AI designed" and
claims a 134 % efficiency gain over QWERTY. It ships a macOS bundle plus
Karabiner, Kinesis Advantage 2, Type Fu and Android integrations [1]. The
`keyboard-genetics` README says that project "is officially finished" [2].

## Genesis

- **The aim.** `keyboard-genetics` is "an attempt to discover and design the
  most efficient keyboard layout by using an evolution algorithm based AI" [2].
- **Measured hand movements.** A companion experiment, `keyboard-analytics`
  (README title "Type RTC"), used WebRTC video to track hand movements over a
  keyboard. From it the author derived a per-key "hand movement" map in units
  normalized to a key cap [10]. The same map, with small differences, is the
  `EFFORTS` table in `keyboard-genetics` [3][10]. For example, the
  home-row end positions read `00` in the analytics README but `01` in the
  config.
- **Versions.** The comparison script defines four Halmak layouts: Halmak1,
  Halmak2, Halmak21 and Halmak22 [6]. Halmak1 has `h s n t m y a e o i` on the
  home row, with `'` on the right pinky. From Halmak2 onwards, the home row is
  the familiar `s n t` plus `,` `.` in the centre and `a e o i`, with only
  `H`/`S` order changing [6]. The README links an article titled
  "Halmak Reborn", dated 20 December 2016, for a detailed breakdown [1]. Its
  content is **unverified** here: nikolay.rocks did not resolve, and
  web.archive.org could not be reached.
- **The name.** The README says it combines "HAL-9000", for the AI, and
  "Dvorak", as thanks to Dvorak's work, with an `m` added for sound [1]. A
  third-party blog says instead that the name blends Colemak and HAL 9000 [18].
  The README is the primary source.
- **Reception.** A 2019 user report describes Halmak as found "by an AI"
  using a genetic algorithm "over nine months". That figure is not in the
  primary sources we read, so it is **unverified** [18]. Engram's author later
  included Halmak 2.2 among the layouts they compared Engram against [16].

## Goals and design principles

The README lists the following "Features" [1]:

- built on "real world hand movements analysis";
- "nearly maximal possible typing efficiency";
- very low total finger movement distance;
- very low same-finger and same-hand "overheads";
- very low horizontal hand movement;
- a "highly symmetrical design" that accounts for finger strength;
- designed "with the modern, web based English in mind".

The code shows what "efficiency" means in practice [3][4][5][8]:

- **The fitness is how much text fits in a fixed effort budget.** The runner
  types the corpus character by character, adding each key's `EFFORTS`
  value, until the total reaches `EFFORT_LIMIT`. This is 3,000,000 in the
  config and 40,000,000 in the comparison script [3][4][6]. The score is the
  number of characters typed before the budget runs out (`position`) [4].
  Selection ranks genomes by `Stats.total`, which returns `position`
  alone [5][8].
- **Same-finger and same-hand penalties.** When a different key follows on
  the same finger, the penalty is (previous key's effort + 1) × 10. On the same
  hand but a different finger, it is (previous key's effort + 1) × 1. A
  further overhead applies when the hand that held Shift must type next. Key
  repeats and spaces are exempt [3][4].
- **Distance is tracked but not scored.** Finger distance is added up and
  reported, but it does not enter `total` [4][5].
- **Symmetry and evenness are computed but unused.** `Stats` computes
  left/right symmetry and a per-finger "evenness" with strength weights
  (0.75, 0.9, 1.0, 0.95 for pinky to index). These feed a `score` getter that
  selection does not use. The bonus in `total` is commented out [5].

## Key decisions and their rationale

Base layer of Halmak 2.2, from the README's Karabiner mapping (QWERTY key to
Halmak letter) [1]:

```text
w l r b z  ; q u d j
s h n t ,  . a e o i
f m v c /  g p x k y
```

The comparison script gives Halmak22 with its Shift layer. It shows `(` and
`)` on Shift `,` and `.`, `<` and `>` on Shift `9` and `0`, and the
bottom-centre key as `?` unshifted with `/` shifted [6]. The README's
Karabiner mapping instead sends `/` from that key [1].

- **`a e o i` on the right home row, `s h n t` on the left.** This splits
  vowels and frequent consonants between the hands [1][6]. The project gives
  no written rationale. The fitness function rewards it indirectly, because
  hand changes avoid the same-hand penalty [3][4].
- **`T` and `H` on the same hand.** `genome.js` has a hard-coded constraint
  that `t` and `h` "must be under the same hand" [7]. This makes `th` a
  same-hand bigram, which costs only the small ×1 overhead, rather than an
  alternation.
- **Punctuation in the centre columns.** `,` and `.` sit on the QWERTY `G` and
  `H` keys and `/` on QWERTY `B`. A user credits this with removing sideways
  finger motion [1][18].
- **`C` and `V` swapped compared with QWERTY.** This follows from the
  optimization. It breaks Copy and Paste muscle memory. A user reports
  shortcut mismatches between applications as a result [1][18].
- **Locked positions in the final code.** The current `genome.js` fixes 18
  letter and punctuation symbols to their Halmak 2.2 keys before random
  mutation: `l r ; u d`, `s h n t , . a e o i`, `c / y`. The number row and
  edge keys stay on their QWERTY positions [7]. Our reading is
  that late runs refined only the remaining keys. The repository does not
  say so explicitly.
- **Search parameters** [8][9]:
  - population of 12 genomes;
  - tournament selection with 3 entrants;
  - elitism on;
  - three quarters of each new generation mutated lightly, the rest more
    strongly;
  - runs stop after 80 generations without change or after 1000
    generations.

## Tools, corpus and metrics used to design it

- **Tool:** `keyboard-genetics`, a Node.js program that runs the typing
  simulation on all CPU cores [2][9].
- **Corpus:** "a series of articles from various online media". The author
  could not redistribute them because of copyright, and anyone reproducing the
  run must supply their own `text/*.txt` files [2]. The data loader also
  builds a "code" corpus from the project's own JavaScript files. It defines a
  table of popular English trigrams taken from a Notre Dame letter-frequency
  handout [11]. The main runs use only the `text` corpus [9][6].
- **Comparison:** `npm test` runs `compare.js`, which types the same text with
  QWERTY, Workman, Colemak, Dvorak and the four Halmak versions. It reports
  the characters reached, effort per symbol, distance per symbol, finger and
  hand usage, symmetry, evenness and overhead shares [6].

## Published metrics claims

| Metric                        | Value                 | Tool              | Corpus              | Source |
| ----------------------------- | --------------------- | ----------------- | ------------------- | ------ |
| Efficiency vs QWERTY, Dvorak  | +77%                  | keyboard-genetics | private articles    | [1]    |
| Efficiency vs QWERTY, Colemak | +84%                  | keyboard-genetics | private articles    | [1]    |
| Efficiency vs QWERTY, Workman | +101%                 | keyboard-genetics | private articles    | [1]    |
| Efficiency vs QWERTY, Halmak  | +134%                 | keyboard-genetics | private articles    | [1]    |
| Same-finger bigrams           | 2.96%                 | Mod-DH tool       | Gutenberg (carpalx) | [12]   |
| Base effort per key           | 1.760                 | Mod-DH tool       | Gutenberg (carpalx) | [12]   |
| Bigram penalties              | 0.124                 | Mod-DH tool       | Gutenberg (carpalx) | [12]   |
| Overall score (lower better)  | 1.884                 | Mod-DH tool       | Gutenberg (carpalx) | [12]   |
| SFB (comparison line)         | 2.8%                  | Colemak-DH tool   | default             | [13]   |
| Rolls                         | 38.2%                 | genkey (final)    | genkey default      | [14]   |
| Alternates                    | 43.5%                 | genkey (final)    | genkey default      | [14]   |
| Redirects                     | 4.2%                  | genkey (final)    | genkey default      | [14]   |
| SFB punct./none               | 2.937% / 2.738%       | CDH tool          | default/Norvig      | [14]   |
| SFS                           | 6.402%                | genkey            | genkey default      | [14]   |
| In-roll ratio                 | 1.02                  | genkey            | genkey default      | [14]   |
| SFB, different key            | 1.59%                 | Layouts Wiki      | Monkeyracer English | [15]   |
| SFS, different key            | 4.61%                 | Layouts Wiki      | Monkeyracer English | [15]   |
| Fspeed (Oxeylyzer)            | 3.05                  | Layouts Wiki      | Monkeyracer English | [15]   |
| Roll incl. space (In/Out)     | 44.65% (24.97/19.68)  | Layouts Wiki      | Monkeyracer         | [15]   |
| Redirect                      | 7.43%                 | Layouts Wiki      | Monkeyracer English | [15]   |
| Engram score x100             | 62.40                 | Engram model      | Google bigrams      | [16]   |
| KLA score                     | 66.25                 | Gillespie KLA     | Alice ch. 1         | [16]   |
| Same-finger presses           | 498                   | Gillespie KLA     | Alice ch. 1         | [16]   |
| Same finger                   | 3.3%                  | typingcat model   | 116,654 chars       | [19]   |
| Finger travel                 | 69.2 m (lowest of 36) | typingcat         | 116,654 chars       | [19]   |

Reproducibility notes:

- "CDH tool" is the Colemak-DH (Colemak-mods) Layout Analysis Tool, and
  "Mod-DH tool" is its comparison page [12][14].
- The efficiency percentages are not explained in the README. The comparison
  script ranks layouts by characters typed within a fixed effort
  budget [6]. On that reading, "+134 %" means Halmak types 2.34 times as much
  text as QWERTY for the same simulated effort. This interpretation is ours.
  The original corpus is private, so the figures cannot be reproduced
  exactly [2].
- The Mod-DH tool's corpus is "a variety of books from Project Guttenberg, the
  same as used by carpalx" [12]. The tool is public, but the page does not
  offer the corpus as a separate file.
- The Layouts Wiki and the typingcat figures are secondary, uniform
  computations [15][19]. The Layouts Wiki layout matches the README
  mapping [1][15]. Its trigram figures include space.
- Oxey's site stores Halmak with the same letters and the year 2016, credited
  to Nikolay Nemshilov [20].

## Known weaknesses and criticisms

- **High SFBs by modern standards.** Every independent analyzer we found
  gives Halmak roughly 2.7 % to 3.3 % same-finger bigrams with repeats. The
  figures are 2.96 % in the Mod-DH tool, 2.8 % on the Hands Down site, 2.937 %
  and 2.738 % in the AKL doc's Colemak-mods runs, and 3.3 % at typingcat. This
  compares with 0.9 % to 1.1 % for layouts like Graphite or Sturdy
  [12][13][14][19]. The penalty in the fitness function (×10 on effort) did
  not drive SFBs as low as later trigram-based analyzers do [3][4].
- **The metric rewards distance and effort, not flow.** The fitness
  ignores rolls, redirects and skipgrams. In the AKL doc's genkey run, Halmak
  has the lowest roll share of the layouts in this survey: 38.2 % against
  42 % to 49 % [14]. Typingcat shows the opposite strength: Halmak has the
  lowest finger travel of 36 layouts, 69.2 m [19]. That is exactly what its
  fitness optimizes.
- **An effort model from one person's hands.** The `EFFORTS` table comes from
  the author's own WebRTC tracking experiment [10]. It is not documented
  beyond its README, and the config copy differs slightly from it [3][10].
- **"AI designed" is a marketing label.** The method is a small genetic
  algorithm with 12 genomes per generation [8]. Its result depends entirely on
  the hand-set effort table and penalty multipliers [3]. The README's
  "nearly maximal possible typing efficiency" holds only for that model [1].
- **Called flawed by layout authors.** In the Colemak forum's Engram thread,
  stevep99 calls Halmak "somewhat flawed", without giving details [17].
- **No independent analysis on keyboard-design.com.** A search snippet for
  its Halmak 2.2 page says the layout "has not been analysed" [21]. We did not
  fetch the page itself.
- **Shortcuts.** The `C`/`V` swap and the moved `X` and `Z` break the
  Ctrl/Cmd shortcuts. One user had to fork the layout for consistent
  shortcut behaviour across applications [18].
- **Unreproducible corpus.** The text used for evolution was never
  published [2].

## Relevance to Ergopti

Halmak shows that a headline number such as "+134 % efficiency" can come
from a fitness function that measures one thing well (effort-weighted travel)
and ignores others (rolls, skipgrams, punctuation flow). The result has the
least finger travel of 36 layouts in one comparison, but about three times the
SFBs of current layouts. For Ergopti this argues for publishing the exact
fitness or score definition next to any claim, together with a
redistributable corpus. It also argues for measuring a candidate on several
independent metrics before trusting any single score. Halmak's design is also
a cautionary example for shortcuts: because the optimizer moved `C`, `V` and
`X` freely, the layout pays a usability cost that its metric never saw.

## Sources

1. MadRabbit/halmak README (repository now at github.com/kaievns/halmak) —
   https://github.com/MadRabbit/halmak (accessed 2026-12-21)
2. MadRabbit/keyboard-genetics README —
   https://github.com/MadRabbit/keyboard-genetics (accessed 2026-12-21)
3. keyboard-genetics `src/config.js` —
   https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/src/config.js
   (accessed 2026-12-21)
4. keyboard-genetics `src/runner.js` —
   https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/src/runner.js
   (accessed 2026-12-21)
5. keyboard-genetics `src/stats.js` and `package.json` —
   https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/src/stats.js
   (accessed 2026-12-21)
6. keyboard-genetics `src/compare.js` —
   https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/src/compare.js
   (accessed 2026-12-21)
7. keyboard-genetics `src/genome.js` —
   https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/src/genome.js
   (accessed 2026-12-21)
8. keyboard-genetics `src/population.js` —
   https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/src/population.js
   (accessed 2026-12-21)
9. keyboard-genetics `src/index.js` —
   https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/src/index.js
   (accessed 2026-12-21)
10. kaievns/keyboard-analytics README ("Type RTC") —
    https://raw.githubusercontent.com/kaievns/keyboard-analytics/master/README.md
    (accessed 2026-12-21)
11. keyboard-genetics `src/data.js` —
    https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/src/data.js
    (accessed 2026-12-21)
12. Colemak Mod-DH, compare layouts —
    https://colemakmods.github.io/mod-dh/compare.html (accessed 2026-12-21)
13. Alan Reiser, Hands Down Neu (SFB comparison line) —
    https://sites.google.com/alanreiser.com/handsdown/home/hands-down-neu
    (accessed 2026-12-21)
14. ec0vid, Keyboard layouts doc (2nd edition, secondary source) —
    https://docs.google.com/document/d/1_a5Nzbkwyk1o0bvTctZrtgsee9jSP-6I0q3A0_9Mzm0/edit
    (accessed 2026-12-21)
15. Halmak, Layouts Wiki (secondary) —
    https://layouts.wiki/layouts/english/2010s/halmak/ (accessed 2026-12-21)
16. binarybottle/engram-2021 README —
    https://github.com/binarybottle/engram-2021 (accessed 2026-12-21)
17. Colemak forum, "Engram layout" thread —
    https://forum.colemak.com/topic/2724-engram-layout/ (accessed 2026-12-21)
18. Josh Wulf, "In Search of the Ultimate Keyboard Layout" (2019) —
    https://jwulf.github.io/blog/2019/11/ultimate-keyboard
    (accessed 2026-12-21)
19. The Typing Cat, keyboard layouts comparison (secondary source) —
    https://thetypingcat.com/keyboard-layouts (accessed 2026-12-21)
20. Oxey's layouts, stored Halmak definition —
    https://oxey.dev/stored_layouts/halmak.dof (accessed 2026-12-21)
21. Keyboard-Design.com, halmak-2-2.en.ansi (search result snippet only) —
    https://www.keyboard-design.com/letterlayout.html?layout=halmak-2-2.en.ansi
    (accessed 2026-12-21)

<!-- packages/layout/layouts/docs/research/workman.md -->

# Workman

## Summary

Workman is an English layout by OJ Bucao, a programmer with RSI and wrist
tendonitis. They published it in a blog post dated 6 September 2010, Labor
Day, and named it in honour of people who type for a living [1][2]. It was
designed for row-staggered keyboards, and the author also graded keys for
matrix (grid) boards [1][2]. Its main idea is to optimise keys inside the
hand's natural range of motion, not just the home row. It avoids the two
centre columns, rejecting Colemak's placement of D and H there [1]. A
programmer variant, Workman-P, followed in November 2010 [1]. The text now
lives at workmanlayout.org [2]. The blogspot address workmanlayout.blogspot.com
shows no posts [7].

## Genesis

- Bucao tried Dvorak and found it uncomfortable for the weak fingers of the
  right hand. They then chose Colemak for its metrics and familiarity, but
  lateral wrist movement bothered them after a few days [1].
- Their central complaint was H placed to the right of N and E on Colemak.
  This forces a sideways wrist twist on HE. They cite HE as the second most
  common English bigram after TH, found in about 8,188 words and occurring
  about once every 26 keystrokes. At 40 wpm, they say, that is 8 twists per
  minute [1]. They add that "The", with a shifted T, is particularly awkward
  [1].
- They also criticised Colemak's G, L and O for horizontal and diagonal
  stretches and for loading the right pinky [1].
- Their broader claim is that home-row-first optimisation is misguided. Keys
  should instead be ranked by how comfortably the fingers reach them [1][2].

## Goals and design principles

The designer's principles [1][2]:

- Prioritise the "home keys", which they distinguish from the home row.
- Vertical reaching and folding are less strenuous than sideways movement.
  Diagonal reaches to the top and bottom centre keys are the worst.
- Finger profiles: index strong and short, middle strong and very long, ring
  weak and long, pinky weak and short.
- Where vertical movement is unavoidable, long fingers reach up and short
  fingers fold down.
- Put frequent keys under strong fingers and make common bigrams easy.
- Balance the hands and lighten the right pinky.
- Prefer a high same-hand utilisation (SHU), that is rolls, over Dvorak-style
  alternation. Bucao considers this better suited to modern keyboards [1].

## Key decisions and their rationale

Base layer as posted in comments under the original article and as a
Klavaro configuration there. It matches the Deskthority wiki (secondary)
[1][6]:

```text
Q D R W B   J F U P ;
A S H T G   Y N E O I
Z X M C V   K L , . /
```

- **H on the left home row under the middle finger.** HE becomes a
  cross-hand bigram, since E is on the right home row. This removes the
  lateral twist criticised in Colemak [1].
- **Centre columns (B, G, Y, J, V, K) take rarer letters.** The author
  reports 6% centre-column use (5% in their _Don Quixote_ section), against
  12% for Colemak, 14% for Dvorak and 22% for QWERTY [1].
- **D and R on the top row under the ring and middle fingers.** This applies
  the rule that long fingers reach up. M and C sit on the bottom row under
  the middle and index fingers, where the index folds down [1][2]. The exact
  finger-by-finger reasoning is inferred from their principles and the layout.
  The 1-to-5 key grades that drive it are published only as images [2].
- **Z, X, C and V stay on the left bottom row,** and C and V move one key
  right. One-handed shortcuts stay possible, at the cost of relearning C and
  V [1].
- **21 characters differ from QWERTY,** against 31 for Dvorak and 17 for
  Colemak. The author accepts more change than Colemak in exchange for
  comfort [1].
- **Workman-P** swaps the number row with its shifted symbols and swaps
  braces with brackets, for programmers [1][2].

## Tools, corpus and metrics used to design it

- **Analyzers:** Patrick Gillespie's Keyboard Layout Analyzer; the Keyboard
  Compare applet by John A. Maxwell with Michael Capewell's modifications;
  and an online Dvorak analyzer at andong.co.uk [1].
- **Corpus:** public-domain Project Gutenberg books. These include _Don
  Quixote_, _Adventures of Huckleberry Finn_, _The Adventures of Tom
  Sawyer_, _The War of the Worlds_, _Moby Dick_, _The Republic_ and _The
  Adventures of Sherlock Holmes_, plus a combined set [1][2]. The books are
  downloadable, but the exact editions are not pinned.
- **Effort grading:** each key is graded from 1 (easiest) to 5 (hardest) on
  staggered and matrix keyboards. The grids are given only as images [2].

## Published metrics claims

| Metric                                  | Value                                         | Tool                        | Corpus                    | Source |
| --------------------------------------- | --------------------------------------------- | --------------------------- | ------------------------- | ------ |
| Finger travel, Workman / Colemak        | 29,656 m / 30,352 m                           | Gillespie analyzer          | _Don Quixote_ (Gutenberg) | [1][2] |
| Same-finger utilisation                 | 2.185% (1 per 46 keys)                        | Gillespie analyzer          | Gutenberg books           | [1][2] |
| Same-finger frequency, QWERTY / Colemak | 1 per 20 / 1 per 58 keys                      | Gillespie analyzer          | Gutenberg books           | [1][2] |
| Right pinky load, Workman               | 9% (207,696 keys)                             | Gillespie analyzer          | _Don Quixote_             | [1][2] |
| Right pinky load, Colemak and Dvorak    | 11% (253,850 keys)                            | Gillespie analyzer          | _Don Quixote_             | [1][2] |
| Hand balance L / R, Workman             | 50/50 and 49/48                               | Gillespie / Maxwell applets | Gutenberg books           | [2]    |
| Centre-column use                       | 6% (summary), 5% (125,875 keys)               | Gillespie analyzer          | _Don Quixote_             | [1][2] |
| Index stretch reduction vs Colemak      | horizontal −63%, diagonal −27%, vertical −30% | not stated                  | Gutenberg books           | [1]    |
| carpalx effort (b / p / s / total)      | 0.336 / 0.848 / 0.809 / 1.993                 | carpalx                     | carpalx corpus (unnamed)  | [3]    |
| Row use, top / home / bottom            | 21.3% / 67.5% / 11.2%                         | carpalx                     | carpalx corpus            | [3]    |
| Hand balance L / R                      | 52.3% / 47.7%                                 | carpalx                     | carpalx corpus            | [3]    |
| Successive strokes on different fingers | 92.8%                                         | carpalx                     | carpalx corpus            | [3]    |
| Finger shares LP LR LM LI / RI RM RR RP | 8.4 10.7 14.8 18.5 / 16.1 15.1 9.5 7.0 %      | carpalx                     | carpalx corpus            | [3]    |
| Base effort per key                     | 1.710                                         | Mod-DH analysis tool        | Gutenberg books           | [5]    |
| Same-finger bigrams                     | 3.15%                                         | Mod-DH analysis tool        | Gutenberg books           | [5]    |
| Overall score (effort per key)          | 1.817                                         | Mod-DH analysis tool        | Gutenberg books           | [5]    |

For comparison, the carpalx author's own QGMLWB scored 1.668 total on the
same corpus (b 0.382, p 0.570, s 0.716). The carpalx row figures are
millions of keystrokes, so they come from a large but unnamed corpus [3].
Workman's own figures mix two analyzers. The centre-column value is
inconsistent between 5% and 6% within the article [1].

## Known weaknesses and criticisms

- **Same-finger bigrams.** The author concedes that Workman's same-finger
  rate is about 1% higher than Colemak's. They name LY, OP/PO, CT and UE as
  the main contributors, and argues that LY is rare (about 0.24%) and
  usually word-final [1][2]. DreymaR called same-finger the worst of the bad
  statistics and said Workman's was consistently higher [4]. Shai, the
  Colemak author, said the PO/OP digraph is "an order of magnitude more
  common" than the Colemak same-finger pairs people complained about [4].
  The Mod-DH comparison gives Workman 3.15% same-finger bigrams against
  1.67% for Colemak [5].
- **Penalties in carpalx.** The carpalx author found Workman's base effort
  lower than QGMLWB's but its row and finger penalties much higher (0.848
  against 0.570). They partly attribute this to their model not separating
  curl from extension [3].
- **Shai's 11-point critique (26 October 2010) [4]:**
  - Moving ZXCV breaks copy and paste across windows with different
    layouts.
  - More keys move and change hands, which ignores ease of learning.
  - Long same-hand runs are favoured over alternation, with more row
    jumping.
  - The statistics come from a small corpus of six books.
  - Shift+Caps Lock as Escape is awkward.
  - Shai doubted the promise of no changes after 3 October 2010.
  - Shai disputed the wrist-twist argument itself.
- **The author's own cons:** LY is a diagonal; the left ring finger load is
  slightly higher than on QWERTY, Dvorak and Colemak; C and V are shifted
  [1]. They also call the layout "only a partial solution" to injury without
  good posture and breaks [2].
- **Positive reports.** A forum user (bsdhacker) said Workman relieved
  index-finger strain that Colemak had caused them [4]. In e-mail to carpalx,
  Stephen O'Connor credited Workman's idea that some fingers prefer to
  extend and others to curl [3].

## Relevance to Ergopti

Workman's lasting contribution is a hand-centred effort model. Its rules are
per-finger reach and fold preferences, a strong penalty on lateral
index stretches, and centre columns reserved for rare letters. This
reasoning carries over directly to a French/English layout. Workman also
shows the trade-off: lowering lateral movement while keeping a familiar
bottom row raised same-finger bigrams. Any Ergopti metric suite should
therefore report same-finger rate and centre-column use together. The
_Don Quixote_ figures can be reproduced in principle, but only if the
Gutenberg edition is pinned.

## Sources

1. OJ Bucao, "A different philosophy in designing keyboard layouts",
   6 September 2010, with comments —
   https://viralintrospection.wordpress.com/2010/09/06/a-different-philosophy-in-designing-keyboard-layouts/
   (accessed 2026-12-21)
2. The Workman Keyboard Layout Philosophy — https://workmanlayout.org/
   (accessed 2026-12-21)
3. carpalx, Workman/QGMLWB e-mail thread —
   https://mk.bcgsc.ca/carpalx/docs/workman-thread.txt
   (accessed 2026-12-21)
4. Colemak forum, "Workman Keyboard Layout????", from 30 September 2010 —
   https://forum.colemak.com/post/6772 (accessed 2026-12-21)
5. Colemak Mod-DH, "Comparison of layouts" —
   https://colemakmods.github.io/mod-dh/compare.html (accessed 2026-12-21)
6. Alternative keyboard layouts (Deskthority wiki, secondary) —
   https://deskthority.net/wiki/Alternative_keyboard_layouts
   (accessed 2026-12-21)
7. The Workman Keyboard Layout (Blogspot, empty) —
   https://workmanlayout.blogspot.com/ (accessed 2026-12-21)

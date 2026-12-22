<!-- packages/layout/layouts/docs/research/engram.md -->

# Engram

## Summary

Engram is a family of layouts by Arno Klein (GitHub `binarybottle`). The
original English Engram was released in 2021, with v2.0 dated 18 December
2021 [1][2]. In 2025 it was replaced by Engram-en, version 2025.10.31, built
with a new method based on crowdsourced typing-preference data and
multi-objective optimization [1]. A Spanish Engram-es exists in both
generations [1]. The new method is described in a peer-reviewed article in
the International Journal of Human-Computer Interaction (IJHCI), "Optimizing
comfortable keyboard layouts using human typing preferences and
language-dependent n-grams: the Engram Study", DOI
10.1080/10447318.2026.2665409 [1][3]. The author announced its publication on
24 May 2026 [4]. Both generations were designed first for ortholinear
"ergonomic" boards and also come in a row-stagger version. They use 8 letter
columns plus two middle punctuation columns [1][2]. Layouts are distributed
through Keyman [1]. The code and data are published under open licences on
GitHub and archived on Zenodo [1][5][6].

## Genesis

- **Personal motivation.** Klein reports repetitive strain injury dating from
  a DEC workstation at the MIT Media Lab in the 1990s. They have tried voice
  dictation, one-handed and keyless keyboards, a foot mouse, a Kinesis
  Advantage and an Ergodox [1][2]. They used QWERTY, Dvorak and Colemak, relying
  "primarily" on Colemak for about 10 years before Engram [2].
- **Why existing layouts did not satisfy Klein.** They say most layouts put too
  much strain on tendons through lateral stretches of the index and little
  fingers. Klein also says they ignore finger strength, finger length and the
  roundness of the hand, and over-value hand alternation compared with
  comfortable same-hand rolls [2]. Klein also found none of them "firmly grounded
  in scientific research with data from real typists" [1].
- **The 2021 generation.** Versions v1.2 (8 February 2021) and v1.3
  (20 March 2021) were early prototypes [1]. A preprint, "Engram: A Systematic
  Approach to Optimize Keyboard Layouts for Touch Typing, With Example for the
  English Language", was posted on Preprints.org as 202103.0287 [7]. On
  19 March 2021 the author introduced Engram on the Colemak forum, saying it
  had been submitted for peer review [8]. Feedback in that thread led them to add
  comparisons with other layouts [8].
- **Responses to criticism.** In the forum thread the author questioned
  whether typing speed is a good proxy for comfort. They pointed to confounds in
  the İşeri and Ekşioğlu (2015) timing data, and said they were developing a
  modified flow model [8]. This argument became the basis of the 2025 method.
- **The 2025 generation.** The author built a web app to collect typing
  timing and preference choices (the Typing Preference Study) [9]. They fitted a
  Bayesian preference model to turn the choices into bigram comfort scores
  [10]. They then wrote a multi-objective optimizer (`optimize_layouts`) to
  search for Pareto-optimal layouts [11]. In the announcement they report
  preference data from more than 500 people, and that speed explains only
  about 5.7 % of preference variance [4].
- **The name.** "Engram" is a pun on "n-gram" and on the neuroscience term for
  a memory trace. The second meaning reflects the aim of making the layout
  easy to remember [1].

## Goals and design principles

**The 2021 Engram** listed 11 guiding criteria [2]:

1. letters on keys that need no lateral finger movement;
2. prefer alternating hands over uncomfortable same-hand transitions;
3. most common letters on the most comfortable keys;
4. frequent bigrams easier to type;
5. prefer little-to-index "roll-ins" over roll-outs;
6. balance finger loads according to strength;
7. avoid stretching short fingers up and long fingers down;
8. avoid using the same finger;
9. avoid skipping over the home row;
10. most common punctuation in the middle columns;
11. easy-to-remember symbols on the Shift-number keys.

**Engram-en (2025)** keeps the 8-column shape and the middle punctuation
columns. It replaces the hand-set factors with criteria derived from the
preference data [1][4]. The announcement names row separation, finger
sequence, lateral stretch and key preferences as the empirically supported
criteria. It also says four of Dvorak's seven 1936 principles correlate with
typing speed [4]. The scorer's README marks distance-based and speed-based
metrics as "experimental". The reasons given: distance oversimplifies
biomechanics and ignores finger strength, and timing data contain a QWERTY
practice bias [12].

## Key decisions and their rationale

Engram-en, v2025.10.31, with default and Shift characters [1]:

```text
[{ 1| 2= 3~ 4+  5<  6>  7^ 8& 9% 0* ]} /\
   bB yY oO uU  '(  ")  dD nN gG vV qQ #$ @`
   hH iI aA eE  ,;  .:  tT rR sS cC zZ
   kK jJ xX wW  -_  ?!  mM lL fF pP
```

Engram v2.0 (2021), superseded [2]:

```text
[{ 1| 2= 3~ 4+  5<  6>  7^ 8& 9% 0* ]} /\
   bB yY oO uU  '(  ")  lL dD wW vV zZ #$ @`
   cC iI eE aA  ,;  .:  hH tT sS nN qQ
   gG xX jJ kK  -_  ?!  rR mM fF pP
```

Rationale given for the 2021 layout [2]:

- **Step 1: shape.** 24 letters go in 8 columns, one per finger, so no letter
  key needs a lateral move. The two middle columns are reserved for
  punctuation. `Z` and `Q`, the least frequent letters, go on the two
  hardest-to-reach keys outside the block, in the upper right [2]. The "most
  comfortable" keys are the home row, the top keys of the ring and middle
  fingers, and the bottom corner keys of the index and little fingers [2].
- **Step 2: vowels on one side.** In earlier runs the vowels "consistently
  automatically clustered together", so they were placed on one hand on
  purpose [2]. `E` goes on a strong-finger home key. The other vowels are
  placed so that bigrams above 10 billion occurrences in Norvig's Google data
  (`OU`, `IO`, `EA`, `IE`) avoid the same finger and read as inward
  rolls [2]. Three vowel arrangements met these rules [2].
- **Step 2: consonants on the other side.** Four of the five consonants with
  more than 150 billion occurrences (`T`, `N`, `S`, `R`, `H`) go on the right
  home row, with `T` on index or middle. Top bigrams (`TH`, `ND`, `ST`, `NT`,
  `CH`, ...) are arranged to roll inward. This gave five arrangements and,
  combined with the vowels, 20 starting layouts [2].
- **Step 3: exhaustive fill.** The next 7 most frequent letters (`LDCUMFP`)
  were tried in every arrangement (7! each) on the comfortable keys, and the
  remaining 8 letters in every arrangement (8!) on the rest. Then 8-key
  exchanges were run in 14 patterns, twice over [2]. The README gives
  105,840 and 846,720 layouts for the first two stages and 23,708,160 for the
  exchanges [2].
- **Step 4: robustness checks.** The winner was re-scored with an inter-key
  speed matrix and stayed first. When each of the 11 scoring parameters was
  removed in turn, it ranked first in 8 cases and second in 2 [2].
- **Step 5: punctuation by frequency and meaning.** The most frequent marks
  according to Sun and Wang (2018) fill the six middle keys. Shift pairs group
  "separating" and "joining" marks on the left (`,;`, `'(`, `-_`) and
  "closing" marks on the right (`.:`, `")`, `?!`) [2]. Number keys pair each
  digit with a symbol that looks like it or has a related meaning (`2=` looks
  like the Chinese character for two, `8&` resembles 8, `4+` has four
  quadrants) [2].

For Engram-en (2025), the README describes the optimization only in general
terms. Letters are placed according to ergonomic factors that reduce lateral
movement and make frequent letter pairs efficient, and the punctuation logic
stays the same [1]. Compared with v2.0, `H` moves to the left home row with
the vowels (`h i a e`), and the right home row becomes `t r s c` [1][2]. The
per-decision rationale is in the IJHCI article [3]. We could not open the
article (tandfonline returned 403), so these details are **unverified** here.

## Tools, corpus and metrics used to design it

**2021 Engram** [2]:

- **Scoring model.** A layout's score is the average over all bigrams of the
  product of bigram frequency, the frequencies of the two letters, and flow
  and strength factors (optionally speed). The penalty factors are powers of
  0.9 [2]:
  - outward roll: 0.9;
  - same finger: 0.9^5 = 0.59049;
  - skipping the home row on the same finger: 0.9^4;
  - row skips on other fingers: from 0.9 down to 0.9^5;
  - "side above" factors: 0.9 down to 0.729;
  - lateral movement: 0.9;
  - strength: a matrix with a minimum of 0.9 for the little finger.
- **Frequencies.** Letter and bigram frequencies come from Peter Norvig's
  analysis of Google Books data ("Mayzner revisited") [2].
- **Evaluation texts.** Published in the author's `text_data` repository:
  Alice in Wonderland chapter 1, the Memento screenplay, 100K tweets
  (Sentiment140), 20K tweets (Kaggle gender classifier), MASC tweets and
  spoken transcripts, COCA blogs, the first 150,000 lines of Shai Coleman's
  `iweb-corpus-samples-cleaned.txt`, Ian Douglas's Monkey and Coder corpora
  (Zenodo 4642460), and Rosetta Code "Towers of Hanoi" programs [2].
- **Punctuation frequencies.** From Sun and Wang (2018), Malik and Findlater
  (2013), Cook, Ruhlen and Pressey (1924) and Xah Lee [2].
- **External analyzer.** Patrick Gillespie's Keyboard Layout Analyzer (KLA),
  whose score weights distance at 33 %, finger use at 33 % and
  finger/hand switching at 34 % [2].

**2025 Engram-en** [1][9][10][11][12]:

- **Typing Preference Study.** A JavaScript web app records bigram typing
  and preference choices. A Python pipeline filters participants and analyses
  speed, preference and frequency [9].
- **Comfort scores.** `typing_preferences_to_comfort_scores` turns the
  preferences into per-bigram comfort scores with a Bayesian model that
  includes participant effects [10].
- **Optimizer.** `optimize_layouts` scores key pairs with objectives named
  `engram_keys`, `engram_rows`, `engram_columns` and `engram_order`, plus a
  trigram order objective. It searches with exhaustive or branch-and-bound
  methods for Pareto-optimal layouts. Its inputs include English letter-pair
  and letter-triple counts from Google n-grams [11].
- **Scorers.** `keyboard_layout_scorers` provides the scorers "Engram"
  (composite), "Comfort", "Comfort-key" and "Dvorak-7", plus experimental
  distance and time scorers. Its inputs include English letter and
  letter-pair frequencies from Google n-grams [12].
- **Separate timing data.** The repository `process_136M_keystrokes` analyses
  bigram speed in the public 136M Keystrokes dataset [13].

## Published metrics claims

The 2021 values are copied from the engram-2021 README [2], which uses
Engram v2.0. Higher is better for the scoring model and KLA; lower is better
for same-finger counts. "CDH tool" is the Colemak-DH (Colemak-mods)
Layout Analysis Tool, and "en\*" marks Engram-en figures from the Layouts Wiki.

| Metric                         | Value           | Tool             | Corpus              | Source |
| ------------------------------ | --------------- | ---------------- | ------------------- | ------ |
| Score x100, Engram             | 62.48           | Engram model     | Google bigrams      | [2]    |
| Score x100, Halmak             | 62.40           | Engram model     | Google bigrams      | [2]    |
| Score x100, Colemak            | 62.36           | Engram model     | Google bigrams      | [2]    |
| Score x100, QWERTY             | 62.19           | Engram model     | Google bigrams      | [2]    |
| KLA score, Engram              | 70.13           | Gillespie KLA    | Alice ch. 1         | [2]    |
| KLA score, Engram              | 67.66           | Gillespie KLA    | Monkey (Douglas)    | [2]    |
| KLA score, Engram              | 46.81           | Gillespie KLA    | Coder (Douglas)     | [2]    |
| KLA score, Colemak Mod-DH      | 65.74           | Gillespie KLA    | Alice ch. 1         | [2]    |
| KLA score, QWERTY              | 53.06           | Gillespie KLA    | Alice ch. 1         | [2]    |
| Same-finger presses, Engram    | 216             | Gillespie KLA    | Alice ch. 1         | [2]    |
| Same-finger presses, Engram    | 1064640         | Gillespie KLA    | iweb (150k lines)   | [2]    |
| Same-finger presses, Mod-DH    | 362             | Gillespie KLA    | Alice ch. 1         | [2]    |
| Same-finger presses, Dvorak    | 516             | Gillespie KLA    | Alice ch. 1         | [2]    |
| Inward rolls, 32/24 keys (bn)  | 4.64 / 4.51     | author           | Norvig bigrams      | [2]    |
| Rolls (v2.0)                   | 42.3%           | genkey (final)   | genkey default      | [14]   |
| Alternates (v2.0)              | 41.3%           | genkey (final)   | genkey default      | [14]   |
| Redirects (v2.0)               | 4.5%            | genkey (final)   | genkey default      | [14]   |
| SFB punct./none (v2.0)         | 1.693% / 1.126% | CDH tool         | default/Norvig      | [14]   |
| SFS (v2.0)                     | 6.549%          | genkey           | genkey default      | [14]   |
| In-roll ratio (v2.0)           | 2.37            | genkey           | genkey default      | [14]   |
| SFB, different key (en\*)      | 1.45%           | Layouts Wiki     | Monkeyracer English | [15]   |
| SFS, different key (en\*)      | 4.09%           | Layouts Wiki     | Monkeyracer English | [15]   |
| Roll incl. space (en\*)        | 45.43%          | Layouts Wiki     | Monkeyracer English | [15]   |
| In / Out roll (en\*)           | 27.01% / 18.42% | Layouts Wiki     | Monkeyracer English | [15]   |
| Redirect (en\*)                | 8.62%           | Layouts Wiki     | Monkeyracer English | [15]   |
| Fspeed (Oxeylyzer) (en\*)      | 2.09            | Layouts Wiki     | Monkeyracer English | [15]   |
| Same finger (version unstated) | 2.9%            | typingcat model  | 116,654 chars       | [16]   |
| Speed share of pref. variance  | ~5.7%           | preference study | >500 people         | [4]    |

Reproducibility notes:

- Most of the 2021 evaluation texts are downloadable from the author's
  `text_data` repository, which the README links [2]. The Google bigram counts
  are Norvig's published tables [2]. These make the 2021 KLA and scoring-model
  figures some of the most reproducible in this survey. The Gillespie KLA,
  however, is a web tool with its own keyboard model, and its version is not
  recorded [2].
- The engram-2021 README contains two drafts of the sentence introducing the
  same-finger table ("6 of the 11 texts" and "6 of the 9") [2]. The table
  itself is complete.
- The rows marked `*` come from the Layouts Wiki, whose first variant on the
  Engram page is Engram-en (`byou'" dngvq` / `hiae,. trscz` /
  `kjxw-! mlfp`) [15]. The wiki's second variant, labelled as the older
  Engram, does not match v2.0 exactly (its right home row reads `htns`, not
  `htsn`) [15]. Its trigram figures include space.
- Oxey's site stores Engram v2.0's letters with the year 2020 [17]. The
  author's version history starts in February 2021 [1].
- The IJHCI article reportedly compares Engram-en with 31 other layouts. This
  comes only from a search snippet of a draft hosted on Google Docs, which
  returned HTTP 410 when fetched, so it is **unverified**.

## Known weaknesses and criticisms

From the Colemak forum thread of March 2021, about the 2021 Engram [8]:

- **Shai Coleman** (Colemak's author, forum administrator) criticized the SFBs
  on weak fingers. They noted that `GH` alone on Engram is twice as common as the
  `LS`/`SL` combination that originally motivated Colemak. They also objected to
  moving the apostrophe and punctuation, called the `text_data` corpus poor in
  quality and quantity, and suggested much less weight on rolls [8].
- **stevep99** (Colemak Mod-DH author) called the pinky `GH` SFB a major flaw
  and the `L` position a dealbreaker. They objected to moving `Q` and `Z` out of
  the main block and to changing the number-row symbols. They said the
  row-stagger version ignores the Angle Mod. They compared Engram to Halmak,
  which they consider flawed [8].
- **necdetaliozdur** argued that the model's artificial constraints distort
  the empirical data [8]. **iandoug** warned that ignoring capitals, space and
  most punctuation makes layouts look optimal only on the metrics [8].
- The author's replies are also recorded: weighting by finger strength had
  increased SFBs, and they were cautious about Angle Mod penalties because
  keyboards vary [8].

Other criticisms:

- **Pinky corners.** The AKL layouts doc notes that minimizing centre-column
  use pushes relevant letters to the pinky corners, citing Engram [14].
- **Punctuation hurts SFBs.** The AKL doc's SFB for v2.0 rises from 1.126 %
  without punctuation to 1.693 % with it [14]. The doc treats a gap like this
  as a sign that punctuation placement is a problem [14].
- **The scoring model barely separates layouts.** In the 2021 table,
  Engram (62.48) and QWERTY (62.19) differ by 0.29 points on Google
  bigrams [2]. The README does not discuss whether such small differences are
  meaningful.
- **Self-evaluation.** In 2021 the layout was ranked mainly with the
  author's own scoring model [2]. The 2025 study adds a data-driven basis [4],
  but independent replication was not found.

## Relevance to Ergopti

Engram is one of the few layouts with an open, documented pipeline from raw
data to layout. It moves from frequency data and hand-set penalties (2021) to
measured human preferences and multi-objective search (2025). It shows that a
layout family can be regenerated for another language from the same
preference data, as Engram-es shows [1]. A French and English layout could
reuse that preference data, since the author describes it as
language-independent [1]. Engram also gives a reasoned way to place
punctuation in the middle columns and to choose Shift pairs. The criticisms
are a warning: an internal score with a 0.3-point spread between Engram and
QWERTY needs outside checks, and punctuation must be part of the SFB
measurement.

## Sources

1. binarybottle/engram README (current family, version history) —
   https://github.com/binarybottle/engram (accessed 2026-12-21)
2. binarybottle/engram-2021 README (original Engram v2.0) —
   https://github.com/binarybottle/engram-2021 (accessed 2026-12-21)
3. Engram-en page —
   https://engram-layouts.xyz/engram-en (accessed 2026-12-21); article DOI
   http://dx.doi.org/10.1080/10447318.2026.2665409 (not retrievable, HTTP 403)
4. Engram publication announcement, discussion #86 —
   https://github.com/binarybottle/engram-2021/discussions/86
   (accessed 2026-12-21)
5. Zenodo record "Engram: optimizing keyboard layouts for comfort" —
   https://zenodo.org/records/22074579 (accessed 2026-12-21)
6. binarybottle/engram, engram-en README —
   https://github.com/binarybottle/engram/tree/main/engram-en
   (accessed 2026-12-21)
7. Preprints.org 202103.0287 (title seen in search results; page returned no
   content) — https://www.preprints.org/manuscript/202103.0287/v1
   (accessed 2026-12-21)
8. Colemak forum, "Engram layout" thread —
   https://forum.colemak.com/topic/2724-engram-layout/ (accessed 2026-12-21)
9. binarybottle/typing_preference_study README —
   https://github.com/binarybottle/typing_preference_study
   (accessed 2026-12-21)
10. binarybottle/typing_preferences_to_comfort_scores README —
    https://github.com/binarybottle/typing_preferences_to_comfort_scores
    (accessed 2026-12-21)
11. binarybottle/optimize_layouts README —
    https://github.com/binarybottle/optimize_layouts (accessed 2026-12-21)
12. binarybottle/keyboard_layout_scorers README —
    https://github.com/binarybottle/keyboard_layout_scorers
    (accessed 2026-12-21)
13. binarybottle/process_136M_keystrokes (seen in search results) —
    https://github.com/binarybottle/process_136M_keystrokes
    (accessed 2026-12-21)
14. ec0vid, Keyboard layouts doc (2nd edition, secondary source) —
    https://docs.google.com/document/d/1_a5Nzbkwyk1o0bvTctZrtgsee9jSP-6I0q3A0_9Mzm0/edit
    (accessed 2026-12-21)
15. Engram, Layouts Wiki (secondary) —
    https://layouts.wiki/layouts/english/2021/engram/ (accessed 2026-12-21)
16. The Typing Cat, keyboard layouts comparison (secondary source) —
    https://thetypingcat.com/keyboard-layouts (accessed 2026-12-21)
17. Oxey's layouts, stored Engram definition —
    https://oxey.dev/stored_layouts/engram.dof (accessed 2026-12-21)

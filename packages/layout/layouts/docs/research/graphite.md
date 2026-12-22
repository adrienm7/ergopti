<!-- packages/layout/layouts/docs/research/graphite.md -->

# Graphite

## Summary

Graphite is a general-purpose English layout by the GitHub user `rdavison`,
known in the AKL community as "stronglytyped" [1][4][5]. The author's full name
does not appear in the sources we read. It is published in the GitHub
repository `rdavison/graphite-layout`, whose initial commit and macOS bundle are
dated 9 April 2023 [2]. The README says the layout was generated with Oxey's
analyzer, Oxeylyzer. The author then spent months testing it in real use and
tuning the punctuation by hand [1]. The layout is meant for standard
row-stagger keyboards. It keeps every symbol on the same Shift layer as in
QWERTY, so that keyboard shortcuts do not break [1]. Later commits only touch
the README, so the layout itself has been stable since its release [2].

## Genesis

- **The author's background.** The author used Dvorak from 2005 for 15
  years [1].
  During the COVID-19 lockdowns they developed repetitive strain injury in the
  ring and pinky fingers of their right hand. They first suspected Dvorak's `L` and
  `S` placement and began trying other layouts [1]. They later concluded that the
  real cause was desk height, not the layout [1]. They learned "one or two dozen"
  layouts and gave up on most of them in favour of MTGAP [1].
- **Starting from Sturdy.** In its default configuration, Oxeylyzer generates
  Oxey's Sturdy layout [1][3]. The author had "a few nitpicks" with Sturdy. They
  forked Oxeylyzer and changed its source code to filter out some bigrams they
  found problematic. After several attempts, this produced the precursor of
  Graphite [1].
- **A working name.** The AKL layouts doc (2nd edition) added a layout called
  "Moyaimak" on 15 and 16 February 2023 and updated it twice. Its changelog for
  3 March 2023 says "Moyaimak was renamed to Graphite and updated" [5]. This
  places the prototype phase in February 2023, a few weeks before the GitHub
  release. The doc is secondary, and we found no primary source for the
  rename.
- **Testing on themself.** The author learned the layout first, to find
  problems before promoting it. They spent "the next few months" trying swaps,
  and reverted almost all the letter swaps, concluding that they were "not smarter
  than Oxeylyzer" [1]. The punctuation was the exception (see below).
- **Help from the community.** A suggestion from ec0vid on Discord led to
  separating `'` and `"`, which solved the `."` problem [1].

## Goals and design principles

The README lists the properties the author was looking for [1]:

- high alternation and high rolls at the same time;
- a balanced heatmap;
- low finger speed;
- few scissors and few lateral stretches;
- few redirects. Graphite is described as belonging to the class of
  "ultralow redirect" layouts [1].

Other stated principles [1]:

- **A good experience out of the box.** No change of Shift layer for any
  symbol, so application shortcuts keep working without remapping [1].
- **A more natural posture.** The letter placement pushes the hands into a
  slight angle. This reduces ulnar deviation, makes Backspace easier to reach
  with the right hand, and makes `jk` easier for vim users [1].
- **Serve both writers and programmers** through the punctuation layer [1].

## Key decisions and their rationale

Base and Shift layers as published, row-stagger board [1]:

```text
~ ! @ # $ %  ^ & * ( ) { }
  B L D W Z  _ F O U J : + |
  N R T S G  Y H A E I ?
  Q X M C V  K P > " <

` 1 2 3 4 5  6 7 8 9 0 [ ]
  b l d w z  ' f o u j ; = \
  n r t s g  y h a e i ,
  q x m c v  k p . - /
```

- **`N` on the left pinky, `H` on the right index.** The author observes that
  in English `H` tends to come after consonants and before vowels, while `N`
  tends to come after vowels and before consonants [1]. With `N` on the
  consonant-hand pinky, many sequences become inward rolls. With `H` on the
  vowel-hand index, many become outward rolls. The overall flow therefore runs
  mostly left to right [1].
- **Accepting a left-to-right tendency.** The author expected this asymmetry
  to cause problems, but found it did not, because English letter patterns
  vary so much [1]. They add that at high speed, "interleaved" rolls become more
  noticeable. These are rolls one hand sets up during an alternation, as in
  `with`, where each hand rolls from right to left. They have no metric for
  them [1]. The left-to-right tendency also helps keep redirects low [1].
- **`S` on the left index.** `S` often ends words, so many words finish with an
  inward roll on a strong finger. The README cites Norvig's "Mayzner Revisited"
  letter-position data for this [1]. `Y`, which also often ends words, is on
  the right index [1].
- **`.` on the middle finger, not the pinky.** The precursor had `'` and `"`
  on the same index key and `.` on the middle finger. At about 70 WPM on
  prose, the author found `."` to be a frequent bad bigram, because Oxeylyzer
  ignores the Shift layer [1]. Moving `.` to the pinky caused a different
  problem in code: `.` is often followed directly by a capital letter, as in
  `Belt.List.Set`, and the `.` to right-Shift transition hurt their injured right
  pinky [1]. They moved `.` back to the middle finger, then swapped `"` and `_`
  to put `"` closer to `.` [1].
- **`>` on the middle finger.** This makes `->`, `=>`, `|>`, `./`, `:=` and
  `):` comfortable to type. `<` and `>` are flipped compared with
  QWERTY [1].
- **Each symbol keeps its QWERTY Shift layer.** The author had tried a fully
  optimized MTGAP. Its `{` sat on the `3` key, so the Firefox shortcut
  `Cmd+{` became `Cmd+Shift+3`, which takes a screenshot on macOS. Many such
  conflicts followed [1]. To avoid this, Graphite keeps every symbol on the same
  layer as in QWERTY [1].
- **`P` and `B` not swapped.** Putting `B` on the right hand would remove the
  `PH` SFB. But putting `P` on the pinky would be worse, because `PR`/`RP` and
  `MP` are more frequent than `BR`/`RB` and `MB` [1].

## Tools, corpus and metrics used to design it

- **Generator:** Oxeylyzer, forked, with code changes to filter certain
  bigrams [1]. The README does not publish the fork or the changed weights.
  Searches for a public fork were unsuccessful, so this is **unverified**.
- **Corpus:** "an English corpus". The README does not name it [1].
  Oxeylyzer's own documentation describes language data files built from raw
  text with corpus rules, for example simulating Shift for capitals. It does not
  say which English text the author used [6].
- **Oxeylyzer limits named by the author:** it ignores punctuation layers
  and the effect of modifiers such as Shift [1]. This is the stated reason for
  tuning the punctuation by hand.
- **Terminology:** the README sends readers to the AKL "layout doc" for
  definitions [1][5].
- **Evaluation:** the README gives results from six analyzers (Amini,
  Oxeylyzer, A200, Genkey, plus screenshots of Keysolve, Oxey's Layout
  Playground and the Colemak-DH analyzer) [1].

## Published metrics claims

All values are copied from the README [1] unless marked otherwise. Note that
the README uses slightly different punctuation in each analyzer's layout
string. The Oxeylyzer string ends in `- ,` while the others end in `- /`. This
changes the numbers.

| Metric             | Value                | Tool                  | Corpus                 | Source |
| ------------------ | -------------------- | --------------------- | ---------------------- | ------ |
| Sfb                | 0.996%               | Oxeylyzer             | not stated             | [1]    |
| Dsfb               | 6.260%               | Oxeylyzer             | not stated             | [1]    |
| Finger Speed       | 5.687                | Oxeylyzer             | not stated             | [1]    |
| Scissors           | 0.394%               | Oxeylyzer             | not stated             | [1]    |
| Inrolls            | 21.539%              | Oxeylyzer             | not stated             | [1]    |
| Outrolls           | 22.932%              | Oxeylyzer             | not stated             | [1]    |
| Total Rolls        | 44.471%              | Oxeylyzer             | not stated             | [1]    |
| Onehands           | 1.716%               | Oxeylyzer             | not stated             | [1]    |
| Alternates         | 34.338%              | Oxeylyzer             | not stated             | [1]    |
| Total Alternates   | 42.149%              | Oxeylyzer             | not stated             | [1]    |
| Redirects          | 1.789%               | Oxeylyzer             | not stated             | [1]    |
| Bad Redirects      | 0.264%               | Oxeylyzer             | not stated             | [1]    |
| Total Redirects    | 2.983%               | Oxeylyzer             | not stated             | [1]    |
| Bad Sfbs           | 0.507%               | Oxeylyzer             | not stated             | [1]    |
| Sft                | 0.025%               | Oxeylyzer             | not stated             | [1]    |
| Score              | 0.072                | Oxeylyzer             | not stated             | [1]    |
| SFB                | 0.92%                | Amini                 | MONKEYRACER            | [1]    |
| SFS                | 4.83%                | Amini                 | MONKEYRACER            | [1]    |
| Alt                | 31.94%               | Amini                 | MONKEYRACER            | [1]    |
| Rol (In/Out)       | 43.00% (19.67/23.33) | Amini                 | MONKEYRACER            | [1]    |
| Red (Bad)          | 2.26% (0.22%)        | Amini                 | MONKEYRACER            | [1]    |
| LH/RH              | 46.56% / 53.44%      | Amini                 | MONKEYRACER            | [1]    |
| SFB                | 1.04%                | A200                  | monkeytype-quotes.json | [1]    |
| DSFB               | 3.92%                | A200                  | monkeytype-quotes.json | [1]    |
| Rolls (In/Out)     | 47.56% (21.79/25.78) | A200                  | monkeytype-quotes      | [1]    |
| Redirects          | 6.23%                | A200                  | monkeytype-quotes.json | [1]    |
| Home row           | 64.17%               | A200                  | monkeytype-quotes.json | [1]    |
| SFBs               | 0.834%               | Genkey                | not stated             | [1]    |
| DSFBs              | 5.950%               | Genkey                | not stated             | [1]    |
| LSBs               | 1.23%                | Genkey                | not stated             | [1]    |
| Alternates         | ~42.24%              | Genkey                | not stated             | [1]    |
| Redirects          | ~3.05%               | Genkey                | not stated             | [1]    |
| Score              | 32.85                | Genkey                | not stated             | [1]    |
| Rolls              | 44.4%                | genkey (final)        | genkey default         | [5]    |
| Alternates         | 42.2%                | genkey (final)        | genkey default         | [5]    |
| Redirects          | 3.1%                 | genkey (final)        | genkey default         | [5]    |
| SFB (with punct.)  | 0.958%               | Colemak-mods analyzer | default                | [5]    |
| SFB (no punct.)    | 0.913%               | Colemak-mods analyzer | Norvig                 | [5]    |
| SFS                | 5.950%               | genkey                | genkey default         | [5]    |
| Same finger        | 0.9%                 | typingcat model       | 116,654 chars          | [7]    |
| Finger travel      | 72.0 m               | typingcat model       | 116,654 chars          | [7]    |
| SFB, different key | 0.54%                | Layouts Wiki          | Monkeyracer English    | [9]    |
| SFS, different key | 3.66%                | Layouts Wiki          | Monkeyracer English    | [9]    |
| Fspeed (Oxeylyzer) | 1.38                 | Layouts Wiki          | Monkeyracer English    | [9]    |
| Roll (incl. space) | 55.43%               | Layouts Wiki          | Monkeyracer English    | [9]    |
| In / Out roll      | 23.25% / 32.18%      | Layouts Wiki          | Monkeyracer English    | [9]    |
| Alternation        | 30.76%               | Layouts Wiki          | Monkeyracer English    | [9]    |
| Redirect           | 7.38%                | Layouts Wiki          | Monkeyracer English    | [9]    |

Reproducibility notes:

- The Layouts Wiki rows [9] are a secondary, uniform computation on
  the "Monkeyracer English" corpus with the alphabet "letters,
  apostrophe, comma, and period". They are for the first variant the
  page shows (Graphite). Trigram figures there include space and use
  the "All" column, so they are not comparable with genkey or Oxeylyzer
  roll figures that exclude space.
- The Oxeylyzer figures do not say which Oxeylyzer version, weights file or
  language data were used [1]. Oxeylyzer's finger-speed scale has changed over
  time: Sturdy's 2022 page reports 13.567 on the same metric name. Do not
  compare finger-speed values across pages [1][8].
- The top Genkey SFBs are listed as `sc 0.138%`, `ue 0.129%`, `rl 0.077%`,
  `oa 0.075%`, `ph 0.070%`, `gs 0.061%`, `ws 0.042%`, `hy 0.040%` [1]. This is a
  useful regression fixture because it is per bigram.
- "MONKEYRACER" and the MonkeyType quotes file are community corpora derived
  from typing sites. The README does not link them [1]. Oxeylyzer's repository
  contains a `static/text/monkeyracer` folder [6]. Whether its contents match
  what Amini used is **unverified**.
- The README also links a keyboard-design.com analysis page
  (`graphite.en.ansi`), shown as a link only [1].

## Known weaknesses and criticisms

The README has its own "Shortcomings and Mitigations" section [1]:

- **`BR`, `PH`, `MB`.** The bigrams are linked: fixing one makes another
  worse. Suggested workarounds: a short pause in `BR`, press `M` with the left
  index in `MB`, or a `P`/`K` swap to make `PH` (and `PY`) easier. The author
  warns this swap may be worse on ortho or column-stagger boards [1].
- **`SC`, `SW`, `GS`.** SFBs on the left index, to be typed with alternate
  fingering (middle and index) [1]. `sc` is Genkey's top SFB at
  0.138 % [1].
- **`RM`.** Can be typed with `M` on the index on row stagger, but `RMS` stays
  awkward [1].
- **Scissors are poorly defined.** The author notes that Oxeylyzer's scissor
  rule misclassifies some pairs: QWERTY `EX` is uncomfortable but not counted,
  while `MP` is comfortable but counted. They ask the community for a better
  definition [1].
- **Analyzer blind spots.** These are given as the reason the punctuation is
  hand-tuned, and they also apply to every number in the table: Shift and
  punctuation layers are not modelled [1].
- **Left-to-right roll bias.** The author acknowledges it and argues that it
  does not dominate the feel [1]. No independent study of this was found.
- **Deviations from QWERTY punctuation** (`<` and `>` flipped, `_` and `-`
  moved) may surprise new users. The author calls the punctuation "a bit wacky
  at first" [1].

## Relevance to Ergopti

Graphite shows how far a generator can go and where hand work is still
needed. The letters came almost unchanged from an Oxeylyzer run, but the
punctuation had to be fixed by hand because the analyzer does not model Shift
or modifier transitions. Two examples are `."` in prose and `.` followed by
right Shift in code. For a French layout, punctuation and Shift interactions
matter even more: French puts a space before `:`, `;`, `?` and `!`, and uses
guillemets and accented capitals. A pure letter-bigram score will miss them.
Graphite's README also publishes several analyzers' outputs side by side,
including a per-bigram SFB list. This is a model for reproducible reference
data.

## Sources

1. rdavison/graphite-layout README —
   https://github.com/rdavison/graphite-layout (accessed 2026-12-21)
2. rdavison/graphite-layout commit history —
   https://github.com/rdavison/graphite-layout/commits/main
   (accessed 2026-12-21)
3. Oxey, Sturdy page —
   https://o-x-e-y.github.io/layouts/sturdy/index.html (accessed 2026-12-21)
4. Oxey's layouts, stored Graphite definition (author field
   "stronglytyped", year 2023) —
   https://oxey.dev/stored_layouts/graphite.dof (accessed 2026-12-21)
5. ec0vid, Keyboard layouts doc (2nd edition, secondary source) —
   https://docs.google.com/document/d/1_a5Nzbkwyk1o0bvTctZrtgsee9jSP-6I0q3A0_9Mzm0/edit
   (accessed 2026-12-21)
6. o-x-e-y/oxeylyzer README and static folder —
   https://github.com/o-x-e-y/oxeylyzer (accessed 2026-12-21)
7. The Typing Cat, keyboard layouts comparison (secondary source) —
   https://thetypingcat.com/keyboard-layouts (accessed 2026-12-21)
8. Oxey, Sturdy page (current site) —
   https://oxey.dev/layouts/sturdy/index.html (accessed 2026-12-21)
9. Graphite, Layouts Wiki (secondary) —
   https://layouts.wiki/layouts/english/2023/graphite/ (accessed 2026-12-21)

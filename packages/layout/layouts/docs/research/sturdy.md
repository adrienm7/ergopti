<!-- packages/layout/layouts/docs/research/sturdy.md -->

# Sturdy

## Summary

Sturdy is an English layout by Oxey, the author of the Oxeylyzer layout
analyzer and generator. It is documented on Oxey's site, which moved from
`o-x-e-y.github.io` to `oxey.dev` [1][2]. Oxey's own layout file gives the year
2022, and the AKL layouts doc added Sturdy on 14 October 2022 [3][4]. It is a
30-key letter-and-punctuation layout, and the AKL doc lists it as meant for the
Angle Mod on row-stagger boards [4]. In Oxey's words it is "by far my best
layout to date" [1]. Sturdy is also the layout that Oxeylyzer generates in its
default configuration. This made it the starting point for Graphite [5].

## Genesis

- Oxey wrote the analyzer that generated Sturdy. The author says most of the
  work "was getting my analyzer to output what I wanted" [1]. Sturdy is
  therefore as much a result of the analyzer's design (its metrics and
  weights) as of choices made by hand.
- The aim was a layout with very high rolls and few redirects. At that time,
  the AKL community had moved from distance scores to trigram metrics [1][4].
- During the search, Oxeylyzer also turned up other home rows that met the
  same goals, with `rnts` and `stnd` on the left hand. Oxey rejected `stnd`
  because it needs an `rn` middle-finger column. `rnts` was rejected because it
  puts even more use and movement on the left index than Sturdy does [1].
- Later Oxey layouts build on Sturdy. The page for Oxey's Stronk discusses
  borrowing Sturdy's `ji,` right-pinky column with `'` on the index, and
  explains why Stronk does not [2].
- Graphite's author reports that "in its default configuration, Oxeylyzer
  generates" Sturdy. They forked the analyzer to filter out some bigrams they
  disliked in Sturdy, and that fork produced Graphite [5].

## Goals and design principles

Stated by the author [1]:

- very high rolls;
- few redirects, and especially few **bad redirects**, defined as redirects
  that do not involve the index finger;
- relatively low pinky use and low pinky finger speed;
- index fingers take the extra work: the left index is "built around" `d` and
  `y`, and its SFBs (`dy`, `cy`, `dg`) are on keys close together, especially
  with the Angle Mod [1].

Oxeylyzer's README defines the metrics [6]:

- **Finger speed** is a weighted sum of SFBs, disjointed SFBs (same finger
  with one key between) and weaker skipgrams up to three characters apart. It
  is weighted by distance and finger strength.
- **Bad redirects** are one-hand direction changes that do not involve the
  index.
- **Scissors** are adjacent-finger jumps of two rows, with some exceptions
  for Angle Mod.

## Key decisions and their rationale

Base layer as shown on Oxey's Sturdy page, ortho view [1]:

```text
v m l c p  x f o u j
s t r d y  . n a e i
z k q g w  b h ' ; ,
```

Angle-modded form for row-stagger keyboards, as given in the AKL doc [4]:

```text
v m l c p  x f o u j
s t r d y  . n a e i
 k q g w z  b h ' ; ,
```

There is a discrepancy. The `.dof` file that `oxey.dev` loads for its Sturdy
page gives `v m l c p q f o u j` / `s t r d y . n a e i` /
`z k x g w b h ' ; ,`, with `Q` and `X` swapped compared with the rendered
page and the AKL doc [3][1][4]. The rendered page and the AKL doc agree, so
the layout above is used here. The `.dof` variant is **unverified** as an
official revision.

- **`s t r d` home row with `y` on the left index.** This is the home row
  Oxeylyzer settled on [1]. The left index carries a lot of work, but its SFBs
  are on adjacent keys [1].
- **An `lr` left middle column.** This is the reason the left index "picks up
  a lot of the slack" [1].
- **`.` on the right index, next to `n`.** `n.` is a fairly frequent bigram,
  but Oxey expects it to become an easy alternate-finger motion with time [1].
- **A `ji,` right pinky column with `.` on the index.** Oxey calls this an
  idea the analyzer found. It frees the right pinky, which helps with
  punctuation-heavy text, and it avoids the QWERTY `l`-to-`p` motion that
  `e.` would otherwise need. The work goes to the index, which "can deal with
  it a lot better" [1].
- **Low-movement ring fingers.** The author says the left ring finger "has
  no movement at all", and the right ring finger's only movement is `ue`,
  which is always a downward slide [1].
- **Pinkies are balanced** between the hands [1].

## Tools, corpus and metrics used to design it

- **Generator and analyzer:** Oxey's own Oxeylyzer [1][6]. The page does not
  give the Oxeylyzer version or the weights. Oxeylyzer's README lists
  configurable weights: heatmap, finger speed, lateral penalty, a `dsfb_ratio`
  that defaults to 0.11, scissors, rolls, onehands, alternates, redirects, bad
  redirects and maximum finger use [6].
- **Keyboard model:** Oxeylyzer has heatmap presets for ANSI, ISO, JIS,
  row-stagger, ISO Angle, ANSI Angle, Ortho and Colstag. The ANSI Angle preset
  strongly penalizes the bottom-left pinky key so that it can move to the
  QWERTY `b` position [6]. Which preset was used for Sturdy is not stated, so
  this is **unverified**.
- **Corpus:** not named on the Sturdy page [1]. `oxey.dev` loads its English
  statistics from `/data/english.json`, but the site does not say what text
  the file was built from [2]. Oxeylyzer's repository includes a
  `static/text/monkeyracer` text folder [6]. Whether Sturdy was generated from
  it is **unverified**.

## Published metrics claims

| Metric             | Value           | Tool                  | Corpus              | Source |
| ------------------ | --------------- | --------------------- | ------------------- | ------ |
| Sfb                | 0.870%          | Oxeylyzer             | not stated          | [1]    |
| Dsfb               | 5.996%          | Oxeylyzer             | not stated          | [1]    |
| Finger Speed       | 13.567          | Oxeylyzer             | not stated          | [1]    |
| Scissors           | 0.285%          | Oxeylyzer             | not stated          | [1]    |
| Lsbs               | 2.023%          | Oxeylyzer             | not stated          | [1]    |
| Inrolls            | 22.842%         | Oxeylyzer             | not stated          | [1]    |
| Outrolls           | 25.037%         | Oxeylyzer             | not stated          | [1]    |
| Total Rolls        | 47.879%         | Oxeylyzer             | not stated          | [1]    |
| Onehands           | 2.074%          | Oxeylyzer             | not stated          | [1]    |
| Alternates         | 29.201%         | Oxeylyzer             | not stated          | [1]    |
| Alternates (sfs)   | 6.453%          | Oxeylyzer             | not stated          | [1]    |
| Total Alternates   | 35.654%         | Oxeylyzer             | not stated          | [1]    |
| Redirects          | 2.743%          | Oxeylyzer             | not stated          | [1]    |
| Redirects Sfs      | 2.164%          | Oxeylyzer             | not stated          | [1]    |
| Bad Redirects      | 0.153%          | Oxeylyzer             | not stated          | [1]    |
| Bad Redirects Sfs  | 0.169%          | Oxeylyzer             | not stated          | [1]    |
| Total Redirects    | 5.229%          | Oxeylyzer             | not stated          | [1]    |
| Bad Sfbs           | 0.654%          | Oxeylyzer             | not stated          | [1]    |
| Sft                | 0.012%          | Oxeylyzer             | not stated          | [1]    |
| Rolls              | 48.1%           | genkey (final)        | genkey default      | [4]    |
| Alternates         | 36%             | genkey (final)        | genkey default      | [4]    |
| Onehands           | 2.1%            | genkey (final)        | genkey default      | [4]    |
| Redirects          | 5.3%            | genkey (final)        | genkey default      | [4]    |
| SFB (with punct.)  | 0.955%          | Colemak-mods analyzer | default             | [4]    |
| SFB (no punct.)    | 0.754%          | Colemak-mods analyzer | Norvig              | [4]    |
| SFS                | 5.884%          | genkey                | genkey default      | [4]    |
| LSB                | 0.91%           | not stated            | not stated          | [4]    |
| In-roll ratio      | 0.80            | genkey                | genkey default      | [4]    |
| Same finger        | 1.0%            | typingcat model       | 116,654 chars       | [7]    |
| Finger travel      | 76.1 m          | typingcat model       | 116,654 chars       | [7]    |
| SFB, different key | 0.50%           | Layouts Wiki          | Monkeyracer English | [8]    |
| SFS, different key | 3.95%           | Layouts Wiki          | Monkeyracer English | [8]    |
| Fspeed (Oxeylyzer) | 1.31            | Layouts Wiki          | Monkeyracer English | [8]    |
| Roll (incl. space) | 58.58%          | Layouts Wiki          | Monkeyracer English | [8]    |
| In / Out roll      | 25.86% / 32.72% | Layouts Wiki          | Monkeyracer English | [8]    |
| Alternation        | 25.87%          | Layouts Wiki          | Monkeyracer English | [8]    |
| Redirect           | 9.23%           | Layouts Wiki          | Monkeyracer English | [8]    |

Reproducibility notes:

- The Layouts Wiki rows [8] are a secondary, uniform computation on
  the "Monkeyracer English" corpus with the alphabet "letters,
  apostrophe, comma, and period". They are for the first variant the
  page shows: Sturdy, `vmlcp xfouj` / `strdy .naei` / `zkqgw bh';,`,
  which matches the rendered Oxey page. Trigram figures there include space
  and use the "All" column, so they are not comparable with genkey or
  Oxeylyzer roll figures that exclude space.
- The Oxeylyzer block is copied exactly from the page [1]. The page also
  gives a per-finger finger-speed list:
  `[0.856, 1.529, 0.809, 3.370, 2.646, 1.517, 1.709, 1.130]` [1]. The page
  does not label the fingers. The order is assumed here to run from left
  pinky to right pinky, but this is **unverified**: Oxeylyzer's README does not
  document the order [6].
- Oxeylyzer's finger-speed scale is version-dependent. Graphite's 2023
  Oxeylyzer output reports 5.687 for a layout with similar SFBs [5]. Compare
  only values from the same Oxeylyzer build.
- The AKL doc rows use the angle-modded layout [4]. Its corpora are built into
  the Colemak-mods web analyzer and genkey and are not published with the
  doc [4].
- The typingcat figures are secondary and use unpublished passages [7].

## Known weaknesses and criticisms

From the author [1]:

- **`sk`** is the "only annoyance" Oxey found. It is "somewhat common", goes
  against finger length and makes the left middle finger curl inward. Ideas
  floated: put `k` on the middle finger, or on QWERTY `b` with `z` moved, or
  remap a near-zero bigram such as `cp` to produce `sk` with AutoHotkey. Oxey
  chose to "tank it" [1].
- **`rl` followed by a left-hand letter,** as in `early` and `world`. This is
  not a big problem in prose, but the author warns that `rl` is overrepresented
  in MonkeyType's default word list [1].
- **Heavy left index.** The author says the left index "picks up a lot of
  the slack" and that "this is not always good" [1]. The largest value in the
  per-finger finger-speed list is 3.370, the fourth entry. That would be the
  left index if the list runs left to right [1].

From others:

- **Graphite's author** had "a few nitpicks" with Sturdy and filtered out
  "a few bigrams" they felt were problematic. The README does not name
  them [5].
- **Redirects.** Under the AKL doc's genkey measurements, Sturdy's redirects
  (5.3 %) are higher than Graphite's (3.1 %) [4].

## Relevance to Ergopti

Sturdy shows that a generator's output reflects its metric definitions.
Oxey's definition of a "bad redirect" (no index involved) directly shaped the
layout. When Ergopti builds or tunes an analyzer for French and English,
definitions such as bad redirects, scissors and finger speed should be written
down and versioned with the scores. Otherwise numbers like "finger speed
13.567" cannot be compared between versions. Sturdy's `ji,` pinky column also
shows how punctuation can lighten the pinky. This is useful for French, where
`,` and `.` are frequent and the pinkies may also have to carry accented
letters.

## Sources

1. Oxey, Sturdy (layout page) —
   https://oxey.dev/layouts/sturdy/index.html (accessed 2026-12-21);
   redirected from https://o-x-e-y.github.io/layouts/sturdy/index.html
2. Oxey's layouts site and application bundle (Stronk page text,
   `/data/english.json` loader) — https://oxey.dev/ (accessed 2026-12-21)
3. Oxey's layouts, stored Sturdy definition (year 2022) —
   https://oxey.dev/stored_layouts/sturdy.dof (accessed 2026-12-21)
4. ec0vid, Keyboard layouts doc (2nd edition, secondary source) —
   https://docs.google.com/document/d/1_a5Nzbkwyk1o0bvTctZrtgsee9jSP-6I0q3A0_9Mzm0/edit
   (accessed 2026-12-21)
5. rdavison/graphite-layout README —
   https://github.com/rdavison/graphite-layout (accessed 2026-12-21)
6. o-x-e-y/oxeylyzer README —
   https://github.com/o-x-e-y/oxeylyzer (accessed 2026-12-21)
7. The Typing Cat, keyboard layouts comparison (secondary source) —
   https://thetypingcat.com/keyboard-layouts (accessed 2026-12-21)
8. Sturdy, Layouts Wiki (secondary) —
   https://layouts.wiki/layouts/english/2021/sturdy/ (accessed 2026-12-21)

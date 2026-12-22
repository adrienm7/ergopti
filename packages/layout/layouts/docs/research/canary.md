<!-- packages/layout/layouts/docs/research/canary.md -->

# Canary

## Summary

Canary is an English layout for the 30 letter-and-punctuation keys. It was
made jointly by members of the Alternate Keyboard Layouts (AKL) Discord
community and published in the GitHub repository `Apsu/Canary` [1]. The README
credits "many of the top layout creators from the AKL" and names no single
designer [1]. The repository owner is Apsu, and the AKL layouts doc lists the
author as "AKL collab" [1][4]. The first commits and the v1.0 release are
dated 1 July 2022 [2][3]. It was released together with a typing tournament run
in partnership with MonkeyType [1]. There are two official forms: a row-stagger
version meant to be used with the Angle Mod, and an ortholinear version [1].
The repository was still being maintained in 2025 (install notes, Wayland
fixes) [2]. The layout is considered finished and has no version numbers after
v1.0 [3].

## Genesis

- By 2022 the AKL community had moved away from scoring layouts mainly on
  finger distance. It now judged them on trigram statistics (rolls, alternates,
  redirects) and on same-finger bigrams (SFBs) and same-finger skipgrams [4].
  The Canary README calls itself the merging of "a lot of different ideas and
  optimization strategies" into one layout [1].
- The main reference point is Colemak-DH. The README says Canary has many
  similarities with Colemak-DH on purpose, and then lists the Colemak-DH
  features it treats as flaws [1].
- From Semimak, a community layout, it takes the choice of putting `L` and `R`
  on the ring fingers. The README names Semimak as the precedent [1].
- The name comes from "canary in a coal mine": early adopters are the miners,
  and the mine is a layout with very high roll statistics. The layout nearly
  ended up being called `hotdog` [1].
- The v1.0 release credits OS builds to other community members: an XKB file
  "thanks to semi" and an MSKLC file "thanks to CTGAP" [3]. These are
  community handles. Their link to the genkey analyzer and the CTGAP layout
  is not stated in the release notes, so it is not claimed here.
- The AKL layouts doc (2nd edition, by ec0vid) added Canary on 14 October 2022.
  Its changelog shows that Sturdy was added on the same day [4].

## Goals and design principles

The README lists the following principles, all stated as the designers'
intent [1]:

1. **High rolls come first.** Canary aims for rolls above 55 % of trigrams
   without giving up on SFBs or redirects. The authors describe the resulting
   feel as "flowy", in contrast to layouts that rely on hand alternation [1].
2. **Inward and outward rolls are not ranked.** The authors call the common
   belief that inward rolls are faster "anecdotal at best". The home row still
   leans a little towards inward rolls [1].
3. **More load on the ring, middle and index fingers, less on the pinkies.**
   Pinky length varies a lot between people, so top and bottom pinky keys are
   kept for low-frequency letters. Pinky SFBs are kept close to 0 % [1].
4. **All primary vowels on one hand,** arranged to keep both SFBs and redirects
   low without overloading the pinky [1].
5. **Semivowels on the other hand.** `W` and `Y` go on the consonant hand and
   avoid the most frequent consonant-semivowel pairs [1].
6. **Make good use of row stagger.** On a standard keyboard, some keys near the
   index fingers are easier to reach than on ortholinear boards. Canary puts
   medium-frequency letters on them [1].
7. **Angle Mod is required.** The README says the whole optimization "depends
   on" Angle Mod fingering [1].

## Key decisions and their rationale

Base layer as published, row-stagger version for use with the Angle Mod [1]:

```text
w l y p k z x o u ; [ ] \
 c r s t b f n e i a '
  j v d g q m h / , .
```

Ortholinear version [1]:

```text
w l y p b z f o u '
c r s t g m n e i a
q j v d k x h / , .
```

- **`T` on the left index and `N` on the right index.** Both letters are very
  frequent, and both usually come after another consonant or a vowel. Putting
  them on the index fingers makes them the end of many rolls, which gives the
  home row a slight lean towards inward rolls [1].
- **Vowels `o u` / `e i a` on the right hand.** Putting every vowel on one hand
  is called the most common way to raise rolls [1]. The README also lists the
  frequent vowel pairs (`ea`, `ou`, `ai`, `oa`, `ui`, `ue`) that the vowel block
  has to handle [1].
- **An `oe` middle-finger column rather than Colemak-DH's `ue`.** The README
  says Colemak-DH uses the "worse SFB `ue`" and puts more weight on the ring
  finger. Canary moves weight to the middle finger, which it calls the
  strongest finger [1].
- **`Y` moved away from the vowel cluster.** In Colemak-DH the upper-right
  vowel cluster contains `Y`, so `you` changes rows twice
  (top, home, top) [1]. Canary puts `Y` in the left `ysv` column. The price is
  SFBs on `vy` and `sy`, which the authors call low-frequency [1].
- **`W` on the top-left pinky.** With Angle Mod fingering, that pinky has less
  other work to do [1].
- **`K` and `V` kept on the left hand.** Colemak-DH puts `K` and `V` on the
  bottom inner-index keys. Swapping them has been tried and creates the
  uncomfortable `eve` redirect. Canary moves both letters elsewhere on the left
  hand instead [1].
- **`L` and `R` on the ring fingers,** like Semimak. Each of these liquids
  combines with almost every letter but rarely with the other, so they can
  share a finger type at an accepted cost in finger balance [1].
- **`'` stays in its QWERTY position.** The apostrophe often follows `n` and
  precedes `s` and `re`, but almost never touches `A`. It can therefore stay
  next to `A` on the right pinky [1].
- **Medium-frequency `G` and `M` in the stagger "pockets".** On row stagger,
  the bottom keys next to the index home keys (`d g` and `m h`) are close to
  `T` and `N`. Canary puts `G` and `M` there, and puts `D` and `H` on the
  stronger bottom positions "like Colemak DH" [1].
- **The rarest letters on the hardest keys.** QWERTY `B` holds `Q` and QWERTY
  `Y` holds `Z`. `Q` is pressed with the left index, so `qu` crosses hands [1].
- **The ortho version rotates letters.** `G` and `M` move up to the home row,
  and the other inner-column keys rotate to keep row skips low. The authors
  advise pressing Space with the left thumb to balance the right-hand bias [1].
  The AKL doc measures this bias: about 42/58 left/right without space, and
  33/67 if space is pressed with the right thumb [4].
- **Angle Mod is built into the row-stagger version.** The bottom-left row
  `QJVD_` of the ortho version becomes `JVD_Q`, with the gap filled by `G` [1].

## Tools, corpus and metrics used to design it

- The README does not name the analyzer or the corpus behind its numbers [1].
  It defines the terms it uses: SFB, a redirect is a one-hand trigram that
  changes direction, a roll is a trigram that changes hand once, and an
  alternate is a trigram that changes hand twice. Space is excluded from these
  counts [1].
- Analyzers in common AKL use in mid-2022 included Semi's genkey, Oxeylyzer and
  the Colemak-mods analyzer [4]. Which of these the Canary group used is
  **unverified**. Searches on the repository, on the AKL doc and on the web
  found no design log.
- Oxey's layout site stores a Canary definition whose letters differ from the
  official layout. Its rows are `w l y p k z f o u '`, `c r s t b x n e i a`
  and `q j v d g m h / , .`, so `F` and `X` are swapped relative to the
  official stagger version with Angle Mod undone [5]. Anyone reproducing the
  metrics should take the layout from the README, not from that file.

## Published metrics claims

| Metric                    | Value           | Tool                  | Corpus              | Source |
| ------------------------- | --------------- | --------------------- | ------------------- | ------ |
| Total rolls (of trigrams) | "over 55%"      | not stated            | not stated          | [1]    |
| Pinky SFBs                | "almost 0%"     | not stated            | not stated          | [1]    |
| Rolls                     | 48.6%           | genkey (final)        | genkey default      | [4]    |
| Alternates                | 33.7%           | genkey (final)        | genkey default      | [4]    |
| Onehands                  | 2%              | genkey (final)        | genkey default      | [4]    |
| Redirects                 | 7.1%            | genkey (final)        | genkey default      | [4]    |
| SFB (with punct.)         | 1.027%          | Colemak-mods analyzer | default             | [4]    |
| SFB (no punct.)           | 0.870%          | Colemak-mods analyzer | Norvig              | [4]    |
| SFS                       | 7.238%          | genkey                | genkey default      | [4]    |
| LSB                       | 0.57%           | not stated            | not stated          | [4]    |
| In-roll ratio             | 0.77            | genkey                | genkey default      | [4]    |
| SFB (angle-modded)        | 0.748%          | not stated            | not stated          | [4]    |
| Same finger               | 0.9%            | typingcat model       | 20 passages         | [6]    |
| Finger travel             | 79.6 m          | typingcat model       | 116,654 chars       | [6]    |
| Home row use              | 62%             | typingcat model       | 116,654 chars       | [6]    |
| Left hand share           | 44%             | typingcat model       | 116,654 chars       | [6]    |
| SFB, different key        | 0.50%           | Layouts Wiki          | Monkeyracer English | [8]    |
| SFS, different key        | 5.33%           | Layouts Wiki          | Monkeyracer English | [8]    |
| Fspeed (Oxeylyzer)        | 1.54            | Layouts Wiki          | Monkeyracer English | [8]    |
| Roll (incl. space)        | 59.82%          | Layouts Wiki          | Monkeyracer English | [8]    |
| In / Out roll             | 25.62% / 34.20% | Layouts Wiki          | Monkeyracer English | [8]    |
| Alternation               | 24.74%          | Layouts Wiki          | Monkeyracer English | [8]    |
| Redirect                  | 9.05%           | Layouts Wiki          | Monkeyracer English | [8]    |

Notes on the table:

- The Layouts Wiki rows [8] are a secondary, uniform computation on
  the "Monkeyracer English" corpus with the alphabet "letters,
  apostrophe, comma, and period". They are for the first variant the
  page shows (Canary (Angle Mod)). Trigram figures there include space and use
  the "All" column, so they are not comparable with genkey or Oxeylyzer
  roll figures that exclude space.
- The AKL doc rows [4] were measured on the angle-modded row-stagger layout
  shown above. The doc says the heatmap and SFB figures come from the
  Colemak-mods analyzer, and rolls, alternates, onehands, redirects and SFS
  from genkey [4]. The genkey roll figures were recomputed on 13 and 14
  February 2023 using all trigrams instead of the top 500, which lowered the
  rolls [4].
- The doc's "SFB: 0.748%" line comes from its home-row comparison section and
  has no corpus attached. Do not use it as a reference value without
  recomputing it [4].
- The Colemak-mods analyzer's default corpus and its Norvig corpus are
  built into that web tool. Neither is offered as a separate download on the
  page we saw [4][7]. Genkey's default corpus is not named in the doc [4].
- The typingcat figures [6] are secondary. They come from the site's own
  simulation of 20 English passages (116,654 characters) on a 19.05 mm
  row-stagger board, with Angle Mod applied where the designer asks for it.
  The passages are not published.

## Known weaknesses and criticisms

- **Hand imbalance.** All vowels and `H`/`N` sit on the right hand. The AKL doc
  calls Canary an "extreme example" of vowel-hand load: about 33/67 with
  right-thumb space [4]. The README's own fix is left-thumb space on ortho
  boards [1].
- **Heavy index use and centre column.** The AKL doc says Canary has little
  pinky movement and less ring movement "in exchange for" more index movement
  and more centre-column use [4].
- **Redirects.** In the AKL doc's genkey measurement, Canary's redirects
  (7.1 %) are higher than Graphite's (3.1 %) or Hands Down Neu's (2.8 %). The
  same table gives Sturdy 5.3 % [4]. The README claims "minimal" redirects; the
  measured figure is a counterpoint, not a refutation, because the README
  measured only pinky redirects [1][4].
- **Known SFBs it accepts.** The designers name `vy` and `sy` themselves [1].
- **Angle Mod dependence.** Typists who keep the traditional bottom-left
  fingering lose the optimization, according to the README [1].
- **Third-party opinion (unverified).** A search-engine snippet attributed to
  the Dusk layout's site reports a user who found Canary Ortho's SFS and index
  load bothersome. The page (luminespire.github.io/dusk) returned 404, and its
  mirror at altlayouts.com returned 403, so the claim is not counted here.

## Relevance to Ergopti

Canary shows a community design process: several authors bring ideas
together, and each choice is written down in the README with the alternative
it rejected (Colemak-DH's `ue` column, `y` in the vowel cluster, the `K`/`V`
swap). It also treats row stagger as an asset and puts letters on the
stagger-favoured keys instead of designing only for ortho boards. A French and
English layout can borrow two ideas from it: write down the rejected options,
and publish a separate layout for each board type. Canary also measures the
cost of putting all vowels on one hand. French adds `é`, `è` and `à` to the
vowel hand, so hand balance and the choice of space thumb become even more
important.

## Sources

1. Apsu/Canary README — https://github.com/Apsu/Canary (accessed 2026-12-21)
2. Apsu/Canary commit history —
   https://github.com/Apsu/Canary/commits/main (accessed 2026-12-21)
3. Apsu/Canary releases, v1.0 "Initial Release" —
   https://github.com/Apsu/Canary/releases (accessed 2026-12-21)
4. ec0vid, Keyboard layouts doc (2nd edition, secondary source), plain-text
   export —
   https://docs.google.com/document/d/1_a5Nzbkwyk1o0bvTctZrtgsee9jSP-6I0q3A0_9Mzm0/edit
   (accessed 2026-12-21)
5. Oxey's layouts, stored Canary definition —
   https://oxey.dev/stored_layouts/canary.dof (accessed 2026-12-21)
6. The Typing Cat, keyboard layouts comparison (secondary source) —
   https://thetypingcat.com/keyboard-layouts (accessed 2026-12-21)
7. Colemak Mod-DH, compare layouts —
   https://colemakmods.github.io/mod-dh/compare.html (accessed 2026-12-21)
8. Canary, Layouts Wiki (secondary) —
   https://layouts.wiki/layouts/english/2022/canary/ (accessed 2026-12-21)

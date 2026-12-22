<!-- packages/layout/layouts/docs/research/semimak.md -->

# Semimak

## Summary

Semimak is an English layout for the 30 main keys, made by semilin, who signs as
"semi" [1][5]. It was released on 1 July 2021, together with a learning
tournament with an $850 prize pool, run with NotGate. More than 200 people took
part [1][2]. Semimak was generated with semilin's own analyzer and generator,
genkey, written in Go [1][5]. The author called its scoring a "weighted finger
movement speed" metric. Its main contribution was to penalize disjointed
same-finger pairs (same-finger skipgrams, "DSFB") as well as plain same-finger
bigrams [1]. About two months after release semilin published "Semimak JQ", a
three-key cycle that fixes common contractions [2]. In July 2022 semilin
reported 200 wpm on it and called the layout "a proof of concept" [3]. Genkey is
no longer developed, and semilin points users to Oxeylyzer and to their
graphical analyzer Keymui [5].

## Genesis

- semilin found the usual SFB percentage "somewhat superficial". Not all SFBs
  are equally bad: the finger used and the distance matter. They also asked why
  two same-finger keys should only count when they are typed one right after the
  other [1].
- To test these ideas semilin wrote genkey. At first it was for personal use and
  hard to use, and it became a community tool later [1][5].
- In the reflections the author places Semimak as the first layout of a new
  kind, and says it started "a new paradigm" that many later layouts followed
  [2][3]. The Layouts Wiki, a secondary source, calls Semimak the first layout
  to minimize same-finger skipgrams, with lower SFS than every layout before it
  [8].
- Later AKL layouts measure themselves against it. Recurva's author describes
  Semimak (JQ) as having held the lowest SFS of any English layout, using the
  columns `RL` and `HNB` [10].

## Goals and design principles

- **Low finger movement rate:** reduce the speed at which fingers must travel,
  on average, to type [1].
- **Punish same-finger skipgrams with geometric decay.** A gap of zero keys (a
  normal SFB) weighs 1, a gap of one key weighs half, a gap of two weighs a
  quarter, and so on. The author calls the weights arbitrary but based on their
  own experience and that of faster typists [1].
- **Distance grows exponentially,** because 2 units is much worse than 1.
  Lateral movement is treated as worse, citing the discomfort of lateral index
  moves shown by Workman and Colemak-DH [1].
- **Weight each finger by its measured dexterity.** The author timed their own
  fingers with a small script by NotGate (for example, typing `eded` on QWERTY
  and reading the keys per second). That data was used to weight fast distance
  on each finger [1].
- **Some reward for rolls and a penalty for redirects** in the score [1].
- The author later stated a general view: layouts improve comfort more than
  speed. SFBs are among the most important metrics, and "there is absolutely no
  reason" for a layout to be above 2% SFB [4].

## Key decisions and their rationale

- **Generated, then hand-edited for alternation.** The generator's best result
  had "an extremely high redirect rate". The author swapped columns at the end
  to raise alternation, while saying "I am no alternation lover" but redirects
  were too high [1].
- **Heavy use of ring and pinky fingers.** The layout was fitted to the author's
  own hands: strong rings and pinkies, slow middle fingers [3]. This led to the
  `lr'` and `oa.` ring columns that many users struggled with [2].
- **Original base layer** (genkey's bundled layout file; the Layouts Wiki
  matches it) [7][11]:

  ```text
  f l h v z  q w u o y
  s r n t k  c d e a i ;
  x ' b m j  p g , . /
  ```

- **Semimak JQ** (two swaps forming a 3-key cycle). It fixes `you're`, `you'll`
  and `I'll`, which had bad SFBs on the left ring finger [2]:

  ```text
  f l h v z  ' w u o y
  s r n t k  c d e a i
  x j b m q  p g , . /
  ```

  semilin says that, for them, it is "pretty much objectively better" than the
  original [2].

- **Column composition.** `RL` and `HNB` columns, and `IY` on the right pinky
  rather than `Y` with the index letters. Recurva's author credits these choices
  for Semimak's low SFS, at the cost of putting comma under `E` and apostrophe
  in the index column [10].

## Tools, corpus and metrics used to design it

- **Genkey**, written in Go. It analyses and generates layouts, and supports
  custom weights, heatmaps and interactive analysis [5]. The 2021 article only
  says the layout was scored "largely with the weighted finger movement speed
  metric", plus a reward for rolls and a penalty for redirects [1].
- **Genkey defaults today** (`config.toml`, last major version 1.2). They show
  how the metric works, but they are not necessarily the exact 2021 settings
  (unverified) [5][6]:
  - default corpus `shai-iweb`;
  - `Dist.Lateral = 1.4`;
  - `Fspeed` weights `SFB = 1.0`, `DSFB = 0.5`, `KeyTravel = 0.01`;
  - finger dexterity in keys per second, pinky to index: `1.5, 3.6, 4.8, 5.5`
    (mirrored);
  - score weights `Fspeed = 3`, `IndexBalance = 0.3`, `Lsb = 1`, with trigrams
    off by default;
  - skipgrams counted up to `MaxSkipgramSize = 10`;
  - generation from 1000 random layouts, with the best 100 fully improved.
- **Corpus:** not named in the 2021 article [1]. Genkey ships a `corpora`
  folder, and `shai-iweb` is the configured default in the current release [6].
  The "Shai" corpus is also the one used for the Semimak JQ figures published by
  Recurva's author [10].

## Published metrics claims

| Metric                        | Value           | Tool                      | Corpus                          | Source |
| ----------------------------- | --------------- | ------------------------- | ------------------------------- | ------ |
| Semimak JQ SFB                | 0.798%          | not stated (AKL analyzer) | Shai                            | [10]   |
| Semimak JQ SFS ("Dsfb")       | 5.688%          | not stated                | Shai                            | [10]   |
| Semimak JQ scissors           | 0.955%          | not stated                | Shai                            | [10]   |
| Semimak JQ LSBs               | 2.122%          | not stated                | Shai                            | [10]   |
| Semimak JQ inrolls / outrolls | 20.24% / 22.18% | not stated                | Shai                            | [10]   |
| Semimak JQ alternates         | 40.32%          | not stated                | Shai                            | [10]   |
| Semimak JQ redirects          | 6.461%          | not stated                | Shai                            | [10]   |
| Semimak English               | 68.85           | bclnr script              | Practical Cryptography + Norvig | [9]    |
| Semimak French                | 72.62           | bclnr script              | Practical Cryptography          | [9]    |
| Semimak SFB, different key    | 0.67%           | Layouts Wiki              | Monkeyracer English             | [8]    |
| Semimak SFS, different key    | 3.52%           | Layouts Wiki              | Monkeyracer English             | [8]    |
| Semimak Fspeed (Genkey)       | 35.04           | Layouts Wiki              | Monkeyracer English             | [8]    |
| Semimak trigram roll          | 50.98%          | Layouts Wiki              | Monkeyracer English             | [8]    |
| Semimak redirect              | 8.04%           | Layouts Wiki              | Monkeyracer English             | [8]    |
| Speed record on own layout    | 200 wpm         | typing test               | not stated                      | [3]    |

Notes:

- semilin's own posts give no SFB or SFS percentages [1][2][3]. The JQ figures
  are a third party's, from Recurva's README, with the corpus named (Shai) but
  the analyzer not named [10].
- bclnr's scores are relative to QWERTY = 100, lower is better. bclnr's
  evaluation does not reward SFS, which may explain why Semimak scores worse
  than several older layouts there [9].
- The Layouts Wiki numbers are for the original Semimak, the first variant shown
  [8].

## Known weaknesses and criticisms

From the author's own reflection after three months [2]:

- **Ring-finger load.** Many users found the `lr'` and `oa.` columns hard. The
  author called this the "biggest oversight", and said they were simply lucky to
  have stronger ring fingers than average.
- **Right index.** It has the most unweighted movement of any finger, and some
  users had trouble with it.
- **`'r` and `'ll`.** Words such as `you're`, `you'll` and `I'll` have bad SFBs
  on the left ring finger. This led to Semimak JQ.

From the final reflection [3]:

- Quality is subjective. The layout was "closely modeled" on the author's own
  finger dexterity, so it may not suit most people. The tournament may have
  given the false impression that it was the "best layout". The author warns
  that an analyzer will always favour a layout optimized for its own metrics:
  "What matters is not how well the layout fits the metrics, it's how well the
  metrics fit you."
- The reflections disagree on the tournament date. The October 2021 post ties it
  to the July 2021 release. The July 2022 post says "August of 2020" [2][3].

## Relevance to Ergopti

Semimak brought same-finger skipgrams and per-finger dexterity weights into
mainstream AKL analysis. Any French and English design should report SFS next to
SFB and weight by finger. The author's frank post-mortem is the strongest lesson
here. Dexterity weights measured on one person carry that person's hands into
the layout, and the ring-finger columns failed for many users. Calibrate finger
weights on more than one typist, and keep contractions (in French: `l'`, `d'`,
`qu'`) in the corpus, because they caused Semimak's worst SFBs.

## Sources

1. semi, "Semimak" (2021-07-01) — https://www.semilin.dev/blog/semimak
   (originally https://semilin.github.io/blog/2021/semimak.html; accessed
   2026-12-21)
2. semi, "Reflection on Semimak, 3 months later" (2021-10-14) —
   https://www.semilin.dev/blog/reflection-on-semimak (accessed 2026-12-21)
3. semi, "200 WPM - Final Reflection on Semimak" (2022-07-17) —
   https://www.semilin.dev/blog/final-reflection-on-semimak (accessed
   2026-12-21)
4. semi, "What makes a keyboard layout good?" (2023-12-11) —
   https://www.semilin.dev/blog/layout-quality (accessed 2026-12-21)
5. semilin/genkey README — https://github.com/semilin/genkey (accessed
   2026-12-21)
6. genkey config.toml —
   https://raw.githubusercontent.com/semilin/genkey/master/config.toml (accessed
   2026-12-21)
7. genkey layouts/semimak —
   https://raw.githubusercontent.com/semilin/genkey/master/layouts/semimak
   (accessed 2026-12-21)
8. Semimak, Layouts Wiki (secondary) —
   https://layouts.wiki/layouts/english/2021/semimak/ (accessed 2026-12-21)
9. bclnr/kb-layout-evaluation README —
   https://github.com/bclnr/kb-layout-evaluation (accessed 2026-12-21)
10. GalileoBlues/Recurva README — https://github.com/GalileoBlues/Recurva
    (accessed 2026-12-21)
11. Layouts Wiki generated Kanata file for Semimak —
    https://layouts.wiki/layouts/gen/kanata/semimak.0.kbd (accessed 2026-12-21)

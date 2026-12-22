---
type: post
slug: same-finger-skipgrams-after-sfb
locale: en
title: 'Same-finger skipgrams: the metric that came after SFB'
summary: Layout designers once looked only at two keys in a row on one finger. In 2021 the Semimak layout also punished the same finger used again one key later. This post explains why, how genkey and Oxeylyzer weigh longer gaps, and what our analyser measures and cannot yet measure.
description: Why Semimak added same-finger skipgrams to layout scoring, how genkey and Oxeylyzer weigh longer gaps, and what Ergopti's analyser counts.
related_terms:
  - same-finger-skipgram
  - same-finger-bigram
  - same-finger-travel
  - skipgram
  - layout-optimiser
  - corpus
related:
  - post:how-we-measure-sfb
  - post:how-ergopti-scores-a-layout
  - post:column-composition
  - post:finger-strength-weights
  - article:typing-metrics-explained
keywords:
  - same finger skipgram
  - sfs keyboard layout
  - dsfb meaning
  - semimak layout sfs
  - genkey finger speed skipgram
pages:
  - lab-compare
  - lab
history:
  - path: docs/research/layouts/blog-ideas.md
    text: 'Same-finger skipgrams: the metric that came after SFB'
  - path: docs/research/layouts/semimak.md
    text: Semimak brought same-finger skipgrams and per-finger dexterity weights into
sources:
  - title: Semimak
    url: https://www.semilin.dev/blog/semimak
    publisher: semi (semilin)
    accessed: 2026-12-22
  - title: Reflection on Semimak, 3 months later
    url: https://www.semilin.dev/blog/reflection-on-semimak
    publisher: semi (semilin)
    accessed: 2026-12-22
  - title: 200 WPM - Final Reflection on Semimak
    url: https://www.semilin.dev/blog/final-reflection-on-semimak
    publisher: semi (semilin)
    accessed: 2026-12-22
  - title: genkey default configuration (config.toml)
    url: https://raw.githubusercontent.com/semilin/genkey/master/config.toml
    publisher: semilin (genkey)
    accessed: 2026-12-22
  - title: Oxeylyzer README
    url: https://raw.githubusercontent.com/O-X-E-Y/oxeylyzer/main/README.md
    publisher: O-X-E-Y (Oxeylyzer)
    accessed: 2026-12-22
  - title: Oxeylyzer configuration (config.toml)
    url: https://raw.githubusercontent.com/O-X-E-Y/oxeylyzer/main/config.toml
    publisher: O-X-E-Y (Oxeylyzer)
    accessed: 2026-12-22
  - title: Keyboard layouts doc, 3rd edition (section 4.5, Same finger skipgrams)
    url: https://docs.google.com/document/d/1W0jhfqJI2ueJ2FNseR4YAFpNfsUM-_FlREHbpNGmC2o
    publisher: AKL community
    accessed: 2026-12-22
  - title: Recurva README
    url: https://raw.githubusercontent.com/GalileoBlues/Recurva/main/README.md
    publisher: GalileoBlues
    accessed: 2026-12-22
  - title: Glossaire (SFS, SKS)
    url: https://ergol.org/ressources/glossaire/
    publisher: Ergo-L
    accessed: 2026-12-22
  - title: Layout analysis engine (Metrics)
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/design/layout-analysis.md
    publisher: Ergopti repository
    accessed: 2026-12-21
last_reviewed: 2026-12-22
---

For years, layout designers chased one number: the share of
[same-finger bigrams](term:same-finger-bigram). But your finger also suffers
when it is needed again just one key later. In 2021 the author of the Semimak
layout made that second problem a target of its own. Today almost every
analyser reports [same-finger skipgrams](term:same-finger-skipgram) next to
SFB. Here is where the idea came from, and how far the tools disagree.

## Why Semimak's author looked past SFB

Semimak is an English layout published on 1 July 2021 by semi (semilin). In
the release post, the author calls the plain SFB percentage "somewhat
superficial", for two reasons:

1. Not all SFBs are equally bad. The finger used and the distance it travels
   change how much one hurts.
2. Why should two keys on one finger only matter when they are typed right
   after each other?

The author's example is QWERTY `may`: `m` and `y` are both on the right index
finger, with `a` in between. The finger still has to jump from the bottom row
to the top row, with only one other keystroke to get there. The Keyboard
Layouts Doc gives the same example and adds `burn`, which QWERTY types by
switching between the two index fingers, so each index makes a long skip.

To test the idea, semi wrote an analyser and generator called **genkey**. The
post says Semimak "was the pioneer of DSFB" (disjointed same-finger bigrams,
the name genkey uses) "and weighted finger dexterity". The Recurva README, by
another designer, later describes Semimak as having held the lowest SFS of
any English layout.

## How much should a gap count?

A same-finger skipgram is softer than an SFB, because the finger has a little
more time. So every tool weighs it less. They do not agree on how much less,
or on how long a gap still counts.

| Tool                 | Gaps counted                      | How a gap is weighted                                                      |
| -------------------- | --------------------------------- | -------------------------------------------------------------------------- |
| Semimak post (2021)  | any                               | gap 0 (an SFB) = 1, gap 1 = ½, gap 2 = ¼, and so on; "arbitrary" by design |
| genkey (current)     | up to `MaxSkipgramSize = 10`      | `DSFB = 0.5` beside `SFB = 1.0` in its finger speed                        |
| Oxeylyzer (README)   | up to three characters in between | a `dsfb_ratio`, 0.11 by default, against SFB                               |
| Keyboard Layouts Doc | describes skip-1, skip-2, skip-3  | suggests 1, 0.5, 0.25, 0.125 as one possible scheme                        |
| Ergo-L analyser      | one key in between                | a share of trigrams; a same-key case (SKS) is counted apart                |
| Ergopti's analyser   | one key in between                | `sfs`, a share of key trigrams without the space                           |

Two remarks on that table.

First, the Oxeylyzer README explains its small ratio: skipgrams are usually
about 6% of a normal layout's text and SFBs about 1%, so 0.11 makes skipgrams
"66% as important as sfbs" overall. A small per-event weight can still mean a
large total. The README lags behind the tool: its current configuration file
weighs `sfs` at -1 against -7 for `sfbs`, a ratio of one seventh.

Second, the weights are guesses. semi says so plainly. They were chosen from
the author's own experience and that of faster typists, not from a measured
study.

::demo{name="sfs-highlighter"}

## Distance and finger strength join in

Semimak did not just count skipgrams. Its score, which genkey calls **finger
speed**, multiplies each same-finger event by the distance travelled and by
how slow that finger is. The author timed their own fingers with a small
script, for example by typing `eded` on QWERTY again and again and reading the
keys per second. genkey's current defaults still hold four per-finger speeds,
from pinky to index.

Ergopti's analyser borrows this idea through
[same-finger travel](term:same-finger-travel): each SFB and SFS is weighted by
the distance between its keys and a finger factor. The full counting rules,
and why a gap of one is the only one we count, are in
[How we measure SFB](post:how-we-measure-sfb).

## What we can and cannot show

Our engine reads a corpus as counts of single characters, pairs and triples.
A skipgram of gap 1 is the two ends of a triple, so it comes for free. A gap
of 2 or 3 would need longer windows, which our corpus format does not store
today. So we cannot yet re-rank layouts "with and without longer gaps" from
our own data. That is a known gap of the engine, listed in the repository's
metric research, not a hidden choice.

What we can show is the gap-1 picture, on one corpus and one keyboard:

| English Wikipedia sample (our engine) | SFB                                              | SFS (gap 1)                                      |
| ------------------------------------- | ------------------------------------------------ | ------------------------------------------------ |
| QWERTY                                | {{data:analysis.qwerty.sfb.en_wikipedia_1m}}     | {{data:analysis.qwerty.sfs.en_wikipedia_1m}}     |
| Dvorak                                | {{data:analysis.dvorak.sfb.en_wikipedia_1m}}     | {{data:analysis.dvorak.sfs.en_wikipedia_1m}}     |
| Colemak                               | {{data:analysis.colemak.sfb.en_wikipedia_1m}}    | {{data:analysis.colemak.sfs.en_wikipedia_1m}}    |
| Semimak JQ                            | {{data:analysis.semimak_jq.sfb.en_wikipedia_1m}} | {{data:analysis.semimak_jq.sfs.en_wikipedia_1m}} |
| Sturdy                                | {{data:analysis.sturdy.sfb.en_wikipedia_1m}}     | {{data:analysis.sturdy.sfs.en_wikipedia_1m}}     |
| Ergopti                               | {{data:analysis.ergopti.sfb.en_wikipedia_1m}}    | {{data:analysis.ergopti.sfs.en_wikipedia_1m}}    |

Notice how much larger the SFS column is than the SFB column, for every
layout. That is the point of the metric: once SFBs are low, skipgrams become
the bigger same-finger cost. In Ergopti's global score, `sfs` weighs
{{data:analysis.weights.sfs}} points per percentage point, against
{{data:analysis.weights.sfb}} for `sfb`.

These values are ours: one tool, one corpus, one ISO board. A skipgram
percentage from genkey or Oxeylyzer counts other gaps on another text, so do
not put it in the same column. To see the pairs behind the numbers, open
[Compare layouts](page:lab-compare) and use the trace on a short sentence.

## Low SFS shapes a layout

Lowering skipgrams changes which letters can share a finger. If two letters
often appear with one letter between them, like `y` and `u` in "you", they
should not share a column, even if they rarely touch. The Keyboard Layouts Doc
points out that a `YU` pair causes no SFB but creates a skipgram in "you". So
the work moves from "which pairs touch?" to "which letters live together on a
finger?", the subject of
[Column composition](post:column-composition).

## The lesson the author drew

semi's later reflections are worth reading for their honesty. After three
months, the author called heavy ring-finger columns the layout's "biggest
oversight". The weights had been fitted to the author's own strong ring
fingers. In 2022 the final reflection warned that an analyser will always
favour a layout optimised for its own metrics: "What matters is not how well
the layout fits the metrics, it's how well the metrics fit you."

That applies to SFS too. It is a real cost, and a useful number. But the gap
weights are choices. Ask which ones a tool uses before comparing its results.
The finger weights raise the same question, covered in
[Finger strength weights](post:finger-strength-weights).

## What to keep in mind

- A same-finger skipgram is one finger used again one or more keys later.
- Semimak's author made it a scoring target in 2021, with weights that halve
  at each extra gap.
- genkey, Oxeylyzer and the AKL doc weigh gaps differently; their SFS values
  are not interchangeable.
- Ergopti's analyser counts a gap of one only, and says so.
- Once SFBs are low, skipgrams are often the larger same-finger cost.

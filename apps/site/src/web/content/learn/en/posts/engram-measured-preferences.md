---
type: post
slug: engram-measured-preferences
locale: en
title: Engram, a layout built from measured typing preferences
summary: Engram's first version in 2021 scored layouts with penalties its author chose by hand. In 2025 he rebuilt it from data, asking typists which key pairs they prefer and searching for the best trade-offs. This post compares the two methods, their critics and what they mean for other languages.
description: How Engram moved from hand-set penalties in 2021 to crowdsourced typing preferences in 2025, what critics said, and what it means for other languages.
related_terms:
  - effort-model
  - weighted-score
  - layout-optimiser
  - same-finger-bigram
  - corpus
  - bigram
related:
  - post:finger-strength-weights
  - post:sfb-versus-effort
  - post:how-ergopti-scores-a-layout
  - post:reading-a-layout-readme-critically
  - post:generated-or-hand-made-layouts
  - article:what-is-keyboard-layout-optimisation
keywords:
  - engram keyboard layout
  - engram layout review
  - keyboard layout typing preference study
  - engram 2021 vs engram-en
  - data driven keyboard layout
pages:
  - lab-compare
  - lab-optimise
history:
  - path: docs/research/layouts/blog-ideas.md
    text: 'Engram: a layout from measured preferences'
  - path: docs/research/layouts/engram.md
    text: 'Engram is one of the few layouts with an open, documented pipeline from raw'
sources:
  - title: Engram README (current family and version history)
    url: https://raw.githubusercontent.com/binarybottle/engram/main/README.md
    publisher: Arno Klein (Engram)
    accessed: 2026-12-21
  - title: Engram-en
    url: https://engram-layouts.xyz/engram-en
    publisher: Arno Klein (Engram)
    accessed: 2026-12-21
  - title: Engram 2021 README (Engram v2.0 and its scoring model)
    url: https://raw.githubusercontent.com/binarybottle/engram-2021/master/README.md
    publisher: Arno Klein (Engram)
    accessed: 2026-12-21
  - title: Bigram Typing Preference Study, analysis pipeline README
    url: https://raw.githubusercontent.com/binarybottle/typing_preference_study/main/README.md
    publisher: Arno Klein
    accessed: 2026-12-21
  - title: Multi-Objective Keyboard Layout Optimizer README
    url: https://raw.githubusercontent.com/binarybottle/optimize_layouts/main/README.md
    publisher: Arno Klein
    accessed: 2026-12-21
  - title: Keyboard layout scorers README
    url: https://raw.githubusercontent.com/binarybottle/keyboard_layout_scorers/main/README.md
    publisher: Arno Klein
    accessed: 2026-12-21
  - title: Engram layout (forum thread, March 2021)
    url: https://forum.colemak.com/topic/2724-engram-layout/
    publisher: Colemak forum
    accessed: 2026-12-21
  - title: 'Engram: optimizing keyboard layouts for comfort (archive record)'
    url: https://zenodo.org/records/22074579
    publisher: Zenodo
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Most layouts are scored with rules their designers chose: a same-finger pair
costs this much, an outward roll that much. Arno Klein, the author of Engram,
did that too in 2021. Then he changed method. The 2025 Engram layouts are built
from data: typists were asked which key pairs they prefer, and an optimiser
searched for layouts that serve those preferences best. What changes when you
do that?

## Engram 2021: eleven rules and a scoring model

Klein's 2021 README lists eleven guiding criteria. Among them: no letter needs
a sideways finger move; the most common letters go on the most comfortable
keys; inward rolls (from the little finger toward the index) beat outward
rolls; avoid using the same finger; avoid skipping over the home row; and put
the most common punctuation in the middle of the keyboard.

To rank layouts, he wrote a scoring model. Each pair of keys gets a factor
below 1 for every kind of strain. The factors are all powers of 0.9:

| Strain in the 2021 model           | Factor      |
| ---------------------------------- | ----------- |
| Outward roll                       | 0.9         |
| Same finger, different key         | 0.9⁵ ≈ 0.59 |
| Same finger, skipping the home row | 0.9⁴ ≈ 0.66 |
| Two fingers skipping the home row  | 0.9 to 0.9⁵ |
| Lateral move outside the 8 columns | 0.9         |

A finger strength matrix completed it, with a minimum of 0.9 for the little
finger. The pair scores were weighted by letter and bigram frequencies from
Peter Norvig's analysis of Google Books data. Klein then built the layout in
stages: vowels on one hand, the most frequent consonants on the other, then
every arrangement of the remaining letters tried in turn.

The README's own table shows a striking detail. On Norvig's Google bigrams,
the model scores Engram v2.0 at 62.48 and QWERTY at 62.19 (scores × 100,
Engram scoring model, 2021 README). That gap of 0.29 points is all that
separates the "winner" from the layout it was meant to replace. These are
that model's numbers only, and they cannot be compared with any other tool's
([why tools disagree](post:how-we-measure-sfb)).

## What the critics said

Klein introduced Engram on the Colemak forum in March 2021, and the thread is
worth reading because the critics were themselves layout authors.

- **Shai Coleman**, Colemak's author, pointed to same-finger pairs on weak
  fingers. He noted that `GH` alone, on the little finger, is twice as common
  as the `LS`/`SL` pair on Dvorak that "was one of the reasons" he created
  Colemak.
- **stevep99**, author of Colemak Mod-DH, called that `GH` pair a significant
  flaw and said the `L` position would be a dealbreaker for him. He added that
  Engram reminded him of Halmak, which Klein's scoring system ranked next
  best, and concluded that "personal preferences in the model parameters
  influence what makes a good layout".

Klein's replies are instructive too. He explained that spreading the effort
across all fingers lowers same-finger pairs but uses the little finger more,
and that when he weighted fingers by strength, he got more same-finger pairs.
That is a real trade-off, not a mistake
([whose hands are in the model?](post:finger-strength-weights)).

The deeper point of the thread: a scoring model with hand-set factors encodes
its author's beliefs. Change the beliefs, and the ranking changes.

## Engram 2025: preferences instead of penalties

The 2025 generation answers that criticism with data. Klein's pipeline has
three published parts:

1. **A typing preference study.** Participants typed letter pairs, and the
   study recorded their keystroke timings and their preference ratings. An
   analysis pipeline filters participants and relates speed, preference and
   frequency.
2. **Comfort scores.** The preferences become a comfort score for each key
   pair. The scorer package offers an "Engram" composite score, a "Comfort"
   score built from the preference data, and a "Dvorak-7" score that
   implements Dvorak's seven typing principles.
3. **A multi-objective optimiser.** Instead of one total, it scores each
   layout on several objectives (keys, rows, columns and order) and keeps the
   Pareto-optimal ones: the layouts that no other layout beats on every
   objective at once.

Two choices stand out. First, the scorer package marks distance and speed
metrics as "experimental" and turns them off by default. Distance, it says,
oversimplifies biomechanics, ignoring the difference between stretching and
curling a finger. Speed data contain a QWERTY practice bias: years of QWERTY
make QWERTY-friendly pairs fast. Second, the method is described in a
peer-reviewed article in the International Journal of Human-Computer
Interaction, "the Engram Study".

The resulting Engram-en, version 2025.10.31, keeps the eight letter columns
and the punctuation in the middle. Its home row changed from `CIEA HTSN` in
v2.0 to `HIAE TRSC`.

## One preference set, many languages

The README describes the method as using "language-dependent n-gram frequencies
and language-independent typing preferences". In plain words: how comfortable
a key pair feels does not depend on your language, but how often you type
each letter pair does. So the same comfort data can be combined with a
different [corpus](term:corpus) to build a layout for another language.

Engram-es shows this. Its 2025 version uses the "same new approach, Spanish
n-grams". The README credits Ian Douglas for cleaning a Spanish corpus and
computing its letter and bigram frequencies.

For a French designer, this is an interesting idea. In principle, the
preference data could be combined with French n-grams. We have not tried it,
and the claim that preferences are language-independent comes from the
study's author; we could not open the article itself to check how it was
tested.

## How it compares with Ergopti's approach

Ergopti's analyser is closer to the 2021 Engram than to the 2025 one. Its
[global score](post:how-ergopti-scores-a-layout) is a weighted sum of
metrics, with weights the maintainer set and documented. That is honest
about being a choice, and it is easy to read: you can see what each metric
contributes. The Engram 2025 approach replaces some of those choices with
data, at the price of a heavier pipeline and data that only its authors have
collected so far.

On our English Wikipedia corpus, Engram v2.0 measures
{{data:analysis.engram.sfb.en_wikipedia_1m}} % same-finger bigrams, against
{{data:analysis.qwerty.sfb.en_wikipedia_1m}} % for QWERTY, and its overall
mark is {{data:analysis.engram.mark.en_wikipedia_1m}} (QWERTY = 100). Our
library holds Engram v2.0, not Engram-en. You can compare it with other
layouts in the [Lab](page:lab-compare).

## What to take away

- Engram 2021 used hand-set penalty factors, and its own model barely
  separated it from QWERTY.
- Layout authors criticised its same-finger pairs on weak fingers, and
  pointed out that a model's parameters are someone's preferences.
- Engram 2025 replaces those factors with comfort scores fitted to typists'
  stated preferences, and searches for Pareto-optimal trade-offs.
- Its author treats the preferences as language-independent, which opens
  the door to layouts for other languages from the same data.

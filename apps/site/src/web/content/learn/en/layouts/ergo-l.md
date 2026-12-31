---
type: layout
slug: ergo-l
locale: en
title: 'Ergo-L: origin, idea, strengths and weaknesses'
layout: Ergo-L
made_for: [fr, en]
summary: Ergo-L is a free keyboard layout for French, English and programming, released as version 1.0.0 in 2024. No finger moves more than one key from its resting place, and one special key gives all the French accents.
description: Where the Ergo-L layout comes from, why it types every French accent with one special key, what it does well, what it costs, and its published figures.
related_terms: [ergo-l, dead-key, same-finger-bigram, compact-keyboard]
related:
  [
    article:dead-keys-1dfh-and-direct-accents,
    article:how-to-type-french-on-a-keyboard,
    article:symbol-layers-for-programmers
  ]
sources:
  - title: Présentation
    url: https://ergol.org/presentation/
    publisher: ergol.org
    accessed: 2026-12-21
  - title: Ergo-L
    url: https://ergol.org/
    publisher: ergol.org
    accessed: 2026-12-21
  - title: Ergo-L 1.0.0
    url: https://ergol.org/articles/ergol_1_0_0/
    publisher: ergol.org
    accessed: 2026-12-21
  - title: Lafayette
    url: https://ergol.org/lafayette/
    publisher: ergol.org
    accessed: 2026-12-21
  - title: Analyse et optimisation
    url: https://ergol.org/articles/analyse_et_optimisation/
    publisher: ergol.org
    accessed: 2026-12-21
  - title: Nuclear-Squid/ergol
    url: https://github.com/Nuclear-Squid/ergol
    publisher: GitHub
    accessed: 2026-12-21
measured: ergol
last_reviewed: 2026-12-23
---

## Where it comes from

Ergo-L grew out of Qwerty-Lafayette, a layout Fabien Cazenave made in 2010. That
one adapted QWERTY to French with a single accent key, but did not optimize the
letters.

Members of the Qwerty-Lafayette and [Bépo](term:bepo) projects then joined
forces to fix the flaws of both. Léo Cazenave led the work, with Fabien Cazenave
and a community. Version 1.0.0 came out on May 23, 2024, after more than four
years of work.

## The idea

Its authors put comfort before speed. Their main rule is that no finger moves
more than one key away from its resting place. Letters and programming symbols
then fit in three rows of ten keys, even on a
[small keyboard](term:compact-keyboard).

This leaves no room for a key per accented letter. One
[dead key](term:dead-key), `★`, does the work: it types nothing alone, then adds
an accent to the next letter. The authors kept no single score. They looked for
the worst letter pairs, changed the layout, and tested it by hand.

## What it does well

- Two different letters in a row rarely use the same finger. The authors'
  analyzer gives 1.22% in French, against 7.97% on AZERTY.
- English was a goal too: the same tool gives 1.20%, against 5.76% on QWERTY.
- The eight most frequent French letters, `E`, `S`, `A`, `N`, `I`, `T`, `R` and
  `U`, are on the [home row](term:home-row).
- Ctrl+Z, X, C and V stay under the left hand, and digits need no Shift.

## What it costs

- Accents take an extra keystroke. The authors count 2.5% to 4.0% more
  keystrokes for a French text.
- Serving two languages means compromises. The authors say that layouts made
  only for English do better in English.
- On some Linux systems, the accent key misbehaves in some applications until a
  setting is changed.

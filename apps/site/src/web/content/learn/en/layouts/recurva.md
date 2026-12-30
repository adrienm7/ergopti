---
type: layout
slug: recurva
locale: en
title: 'Recurva: origin, idea, strengths and weaknesses'
layout: Recurva
made_for: [en]
summary: 'Recurva is an English keyboard layout made by GalileoBlues in 2023. It has a narrow goal: the same finger should rarely type twice in a row, or twice with one letter between.'
description: Where the Recurva layout comes from, how GalileoBlues chose the letters that share a finger, what it does well, and what it costs.
related_terms: [same-finger-bigram, same-finger-skipgram, hand-balance, roll]
related:
  [
    article:column-composition,
    article:same-finger-skipgrams-after-sfb,
    article:reading-a-layout-readme-critically
  ]
sources:
  - title: Recurva
    url: https://github.com/GalileoBlues/Recurva
    publisher: GalileoBlues, GitHub
    accessed: 2026-12-21
  - title: Recurva
    url: https://layouts.wiki/layouts/english/2023/recurva/
    publisher: Layouts Wiki
    accessed: 2026-12-21
  - title: Gallium
    url: https://layouts.wiki/layouts/english/2023/gallium/
    publisher: Layouts Wiki
    accessed: 2026-12-21
measured: recurva
last_reviewed: 2026-12-23
---

## Where it comes from

GalileoBlues finished an English layout called Gallium in January 2023, then
went on experimenting. One attempt, Ruthenium, was made with rdavison,
the author of the Graphite layout. Other drafts followed, some with figures
close to those of a layout named Semimak.

Recurva itself appeared by accident. GalileoBlues was swapping letters on a
website that shows statistics as the keys move. The Layouts Wiki dates the
result to 2023. The name comes from _Eucalyptus recurva_, a critically
endangered Australian plant.

## The idea

The goal is narrow. The same finger should rarely type
[two letters in a row](term:same-finger-bigram), or
[two letters with another between them](term:same-finger-skipgram). The layout
must stay usable, with roughly equal work for both hands.

GalileoBlues therefore asks which letters should share a finger. Two earlier
layouts, Whorf and Semimak, put `R` with `L`. Recurva puts `R` with `N`, and
groups `L`, `H` and `M`.

These groups are weaker when judged alone. But they let `H` move to the hand
that types the vowels, and the whole keyboard gains. GalileoBlues calls this
"the main innovation".

## What it does well

- GalileoBlues reports 0.767% of same-finger pairs, and 5.624% of same-finger
  repeats with one letter between. Both were counted on a text collection named
  Shai.
- By the same count, about 48% of three-letter sequences are [rolls](term:roll),
  where fingers of one hand follow each other.
- The reasoning is public. The project page gives figures for letter pairs and
  for the drafts that were dropped.

## What it costs

- The weaker fingers work more than on Semimak, as GalileoBlues says openly.
- Some same-finger pairs remain, mostly `UE`, `OA` and `RN`.
- The figures rest mainly on one text collection. The project page says rankings
  change with other texts, and that their real-world relevance "is up for
  debate".
- The hand stretches sideways a little more than on Gallium, according to the
  Layouts Wiki. It counts letters separated by one other: 5.07% against 4.35%.

---
type: layout
slug: semimak
locale: en
title: 'Semimak: origin, idea, strengths and weaknesses'
layout: Semimak
made_for: [en]
summary: Semimak is an English keyboard layout released by semilin in 2021. A program placed its letters so that fingers travel slowly, even when the same finger comes back after another letter.
description: Where the Semimak layout comes from, what semilin asked a program to reduce, what the layout does well, and the limits its author described.
related_terms: [same-finger-skipgram, same-finger-bigram, layout-analyzer, redirect]
related:
  [
    article:same-finger-skipgrams-after-sfb,
    article:finger-strength-weights,
    article:typing-metrics-explained
  ]
sources:
  - title: Semimak
    url: https://www.semilin.dev/blog/semimak
    publisher: semilin
    accessed: 2026-12-21
  - title: Reflection on Semimak, 3 months later
    url: https://www.semilin.dev/blog/reflection-on-semimak
    publisher: semilin
    accessed: 2026-12-21
  - title: 200 WPM - Final Reflection on Semimak
    url: https://www.semilin.dev/blog/final-reflection-on-semimak
    publisher: semilin
    accessed: 2026-12-21
  - title: genkey
    url: https://github.com/semilin/genkey
    publisher: semilin, GitHub
    accessed: 2026-12-21
  - title: Recurva
    url: https://github.com/GalileoBlues/Recurva
    publisher: GalileoBlues, GitHub
    accessed: 2026-12-21
measured: semimak
last_reviewed: 2026-12-23
---

## Where it comes from

Semimak was released on July 1, 2021 by semilin, who also signs as semi. A
learning tournament came with it, and more than 200 people took part.

semilin found the usual way of judging layouts "somewhat superficial". It counts
how often one finger types [two letters in a row](term:same-finger-bigram), but
treats all those cases alike. To test other ideas, semilin wrote a program named
genkey, which then generated Semimak. A revised version, Semimak JQ, came out
about two months after the first.

## The idea

The goal is to lower the average speed at which fingers must move. Three choices
follow from it:

- The program also counts a finger that comes back
  [after another letter](term:same-finger-skipgram). One letter between halves
  the weight, two letters quarter it.
- Long moves cost much more than short ones, and sideways moves cost extra.
- Each finger has its own weight, taken from speed tests of semilin's own
  fingers.

The program's result often made the hand [change direction](term:redirect) in
the middle of a sequence. By hand, semilin then swapped columns, so that the two
hands would take turns more often.

## What it does well

- GalileoBlues, author of another layout, reports 0.798% of same-finger pairs
  for Semimak JQ, on a text collection named Shai.
- Semimak JQ moves three keys to make contractions such as `you're` and `I'll`
  easier.
- semilin reported reaching 200 words per minute on it in 2022.

## What it costs

- The ring fingers work hard: `L` and `R` share the left one, `O` and `A` the
  right one. Many users struggled, and semilin called this the "biggest
  oversight".
- The right index finger moves more than any other, and some users had trouble
  with it.
- The layout is modeled on semilin's own hands, with strong ring and little
  fingers. semilin warns that it may not suit most people.
- A good score proves little here. semilin notes that a program always favors a
  layout made for its own measures.

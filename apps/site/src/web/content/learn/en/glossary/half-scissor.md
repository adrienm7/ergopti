---
type: term
slug: half-scissor
locale: en
title: 'Half scissor'
term: 'Half scissor'
aliases: ['HSB', 'half scissor bigram', 'half-scissor bigram']
category: metrics
demo: scissor-visualiser
summary: 'A half scissor is a same-hand bigram like a scissor but with the two keys only one row apart. For example, the longer finger presses the home row while the shorter one reaches the top row.'
description: 'What a half scissor is, how it differs from a full scissor, and how Ergopti counts it.'
related_terms: [scissor, row-jump, pinky-ring-bigram, lateral-stretch-bigram]
sources:
  - title: 'Chapter 6: Scissors'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%206%3A%20Scissors%20(9%20min).md
    publisher: 'Keyboard Layouts Doc (Markdown port of Ec0vid’s document)'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

A half scissor has the same awkward finger order as a full
[scissor](term:scissor), but the vertical gap is only one row. The Keyboard
Layouts Doc says this makes it much less of a problem, though still not ideal.

Example on QWERTY or AZERTY with standard fingering: `dr` in "drive". D is on
the home row under the middle finger and R on the top row under the index, so
the longer middle finger is the lower one.

The Keyboard Layouts Doc defines a half scissor bigram (HSB) as keys one row
apart where "the finger that prefers being higher is not". It also describes
half scissor skipgrams, where a third finger presses a key in between. Some
people count a few other one-row moves too, such as the pinky lower than the
ring finger, which the doc discusses for full scissors.

In Ergopti's analyzer, `half_scissors` counts bigrams on one hand by adjacent
fingers where the longer finger is exactly one row below the shorter one. It
has its own weight, and each one is also a [row jump](term:row-jump). A half scissor between the pinky and ring
finger is counted as a [pinky–ring bigram](term:pinky-ring-bigram) too.

::demo{name="scissor-visualiser"}

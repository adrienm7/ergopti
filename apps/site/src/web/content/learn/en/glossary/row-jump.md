---
type: term
slug: row-jump
locale: en
title: 'Row jump'
term: 'Row jump'
aliases: ['row skip', 'row change', 'skipgram (Ergopti maintainer’s term)']
category: metrics
demo: scissor-visualiser
summary: 'A row jump is a pair of consecutive keys typed by two different fingers of the same hand on different rows.'
description: 'What a row jump is, how Ergopti grades it by fingers and rows, and how the Keyboard Layouts Doc uses the term.'
related_terms: [scissor, half-scissor, same-finger-bigram, lateral-stretch-bigram, skipgram]
sources:
  - title: 'Chapter 6: Scissors'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%206%3A%20Scissors%20(9%20min).md
    publisher: 'Keyboard Layouts Doc (Markdown port of Ec0vid’s document)'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Moving between rows with one hand is extra work, even when two fingers share
it. A row jump does not have to be a [scissor](term:scissor): the finger order
can be the comfortable one.

Example on QWERTY with standard fingering: `mi` in "minimum" is a row jump on
the right hand, M on the bottom row by the index and I on the top row by the
middle finger. It is not a scissor, since the longer middle finger is the
higher one. `fe` (index on the home row, middle on the top row) is a one-row
jump.

The Keyboard Layouts Doc uses "row skip or row jump" for a narrower case: one
finger reaches the top row while another finger of the same hand presses the
bottom row. It notes that avoiding all such moves limits layout design, which
is why scissors became the more common metric.

In Ergopti's analyzer, `row_jump` is the maintainer's own definition, called
« skipgram » in the maintainer's notes: two different fingers of one hand on different logical
rows. It is graded on two axes, the fingers (adjacent, one finger between, or
index and pinky) and the rows (one, or two or more). One finger's move is an
[SFB](term:same-finger-bigram) instead, so nothing is counted twice.

::demo{name="scissor-visualiser"}

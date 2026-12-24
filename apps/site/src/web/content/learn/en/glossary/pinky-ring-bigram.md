---
type: term
slug: pinky-ring-bigram
locale: en
title: 'Pinky–ring bigram'
term: 'Pinky–ring bigram'
aliases: ['pinky-ring pair', 'pinky/ring scissor', 'ring-pinky bigram']
category: metrics
demo: finger-load-heatmap
summary: 'A pinky–ring bigram is a pair of consecutive keys typed by the pinky and the ring finger of the same hand, in either order.'
description: 'What a pinky–ring bigram is, why the two weakest fingers matter together, and how tools count it.'
related_terms: [pinky-load, scissor, half-scissor, bad-redirect, finger-load]
sources:
  - title: 'Chapter 6: Scissors'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%206%3A%20Scissors%20(9%20min).md
    publisher: 'Keyboard Layouts Doc (Markdown port of Ec0vid’s document)'
    accessed: 2026-12-21
  - title: 'Chapter 8: Trigram stats'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%208%3A%20Trigram%20Stats%20(14%20min).md
    publisher: 'Keyboard Layouts Doc (Markdown port of Ec0vid’s document)'
    accessed: 2026-12-21
  - title: 'Keyboard layout playground'
    url: https://cyanophage.github.io/playground.html
    publisher: 'Cyanophage'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

The pinky and the ring finger are usually the two weakest fingers, so using
one right after the other can feel stiff. A pair on the
same row can still be fine for many typists; pairs across rows tend to be
harder.

Examples on QWERTY with standard fingering: `as` in "was" (A pinky, S ring, the
same row) and `pl` in "apply" (P on the top row by the right pinky, L on the
home row by the right ring finger).

The Keyboard Layouts Doc lists pinky–ring among the adjacent finger pairs and
notes that most people find the ring finger lower than the pinky more
uncomfortable than the reverse. Cyanophage's playground shows "Pinky/Ring
Scissors", the pairs of those two fingers on different rows.

In Ergopti's analyzer, `pinky_ring` counts every bigram on one hand between the
pinky and the ring finger, on any rows, the same row included. A
[half scissor](term:half-scissor) between them is counted in both metrics.
Together with [pinky load](term:pinky-load), it helps keep the weakest fingers
from doing awkward work.

::demo{name="finger-load-heatmap"}

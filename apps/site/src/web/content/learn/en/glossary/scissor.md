---
type: term
slug: scissor
locale: en
title: 'Scissor'
term: 'Scissor'
aliases: ['full scissor', 'FSB', 'full scissor bigram', 'ciseau']
category: metrics
demo: scissor-visualiser
summary: 'A scissor is a same-hand bigram on two fingers where the keys sit two rows apart in an awkward way. Usually the longer finger reaches lower than the shorter one.'
description: 'What a scissor is in keyboard layout analysis, why tools define it differently, and how Ergopti counts it.'
related_terms: [half-scissor, row-jump, lateral-stretch-bigram, pinky-ring-bigram]
sources:
  - title: 'Chapter 6: Scissors'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%206%3A%20Scissors%20(9%20min).md
    publisher: 'Keyboard Layouts Doc (Markdown port of Ec0vid’s document)'
    accessed: 2026-12-21
  - title: 'Oxeylyzer README'
    url: https://raw.githubusercontent.com/O-X-E-Y/oxeylyzer/main/README.md
    publisher: 'Oxeylyzer'
    accessed: 2026-12-21
  - title: 'Glossaire'
    url: https://ergol.org/ressources/glossaire/
    publisher: 'Ergo-L'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Fingers have different lengths: the middle finger is the longest and the pinky
the shortest. A scissor makes them work against that shape, a bit like
scissor blades crossing.

Example on QWERTY or AZERTY with standard fingering: `cr` in "across". C is on
the bottom row under the middle finger and R on the top row under the index,
so the longer finger must curl down while the shorter one reaches up.

The Keyboard Layouts Doc calls the definition "intrinsically subjective". Tools
differ:

- The Keyboard Layouts Doc: keys two rows apart where "the finger that prefers
  being higher is not", for adjacent and non-adjacent fingers.
- Oxeylyzer: adjacent keys jumping two rows, such as `ex` and `u,`, with a few
  pairs excluded or added. So QWERTY `ex` counts there even though the longer
  middle finger is the higher one.
- The Ergo-L glossary: a bigram needing an uncomfortable row change.

Ergopti's `scissors` counts bigrams on one hand by adjacent fingers where the
longer finger is two or more rows below the shorter (middle, then ring, index,
pinky). A one-row case is a [half scissor](term:half-scissor), and every
scissor is also a [row jump](term:row-jump).

Other tools count other moves under this name: [Scissors: one word, four
definitions](article:scissors-four-definitions) puts them side by side.

::demo{name="scissor-visualiser"}
